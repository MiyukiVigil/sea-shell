#!/bin/sh
# sea-shell — keep the bar alive.
#
# Quickshell exits (rc 255) on "The Wayland connection experienced a fatal error:
# Invalid argument". Observed repeatedly around fullscreen clients tearing down their
# surfaces — a game or emulator being closed takes the bar with it. Nothing in the QML
# can catch that: by the time the connection dies the process is already gone, so the
# only real fix is to bring it back. Hyprland used to `exec` the bar exactly once, which
# meant one such error left you barless until you hit SUPER+SHIFT+B.
#
# Usage:  sea-bar-supervisor.sh             start supervising (from hyprland.lua)
#         sea-bar-supervisor.sh --restart   stop the old supervisor+bar, start fresh
#         sea-bar-supervisor.sh --stop      stop the running supervisor+bar and helpers
#
# The bar is killed via the child PID we own, never `pkill` — a pattern like
# 'qs -c sea-shell' also matches the very sh -c that runs it, which has bitten this
# repo before (it self-kills), and `pkill -x qs` would take out the `qs -p` panels too.

PIDFILE="${XDG_RUNTIME_DIR:-/tmp}/sea-shell-supervisor.pid"
# The display identifies the connection we actually draw on. Editors may retain
# a previous Hyprland signature after a compositor restart; using that signature
# lets two supervisors draw bars on the same current Wayland display.
LOCK="${XDG_RUNTIME_DIR:-/tmp}/sea-shell-supervisor-${WAYLAND_DISPLAY:-default}.lock"
LOG="${XDG_RUNTIME_DIR:-/tmp}/sea-shell-supervisor.log"

# ---- stop / restart: stop the running supervisor+bar cleanly ----------------
if [ "$1" = "--stop" ] || [ "$1" = "--restart" ]; then
    if [ -f "$PIDFILE" ]; then
        old=$(cat "$PIDFILE" 2>/dev/null)
        # TERM makes the old supervisor kill its bar and stand down (trap below)
        [ -n "$old" ] && kill "$old" 2>/dev/null
        i=0
        while [ -n "$old" ] && kill -0 "$old" 2>/dev/null && [ "$i" -lt 30 ]; do
            i=$((i + 1)); sleep 0.1
        done
    fi
    [ "$1" = "--stop" ] && exit 0
    # When restarting from an interactive shell or tool, spawn under KillMode=process so systemd
    # never cgroup-kills user apps launched from the Launcher/Dock when the bar restarts later.
    if [ "${SEA_SUPERVISOR_UNIT:-0}" != "1" ] && command -v systemd-run >/dev/null 2>&1; then
        exec systemd-run --user --quiet \
            --unit="sea-bar-$(date +%s)" \
            --property=KillMode=process \
            --setenv=SEA_SUPERVISOR_UNIT=1 \
            sh "$0"
    fi
    # through sh: the script is installed without the execute bit, and a failed exec here
    # would leave the old bar stopped with nothing taking its place
    exec sh "$0"
fi

# ---- single instance, keyed to THIS Hyprland session ------------------------
# Session-keyed so a supervisor stranded by a previous session can never block this
# one (the wallpaper autopause hit exactly that bug with a session-agnostic lock).
exec 9>"$LOCK"
flock -n 9 || exit 0

echo $$ > "$PIDFILE"

child=""
# Helpers the bar spawns and that outlive it (they are not in its process group),
# so a restart used to leave a gamepad/panel/appmenu behind and start another.
reap_helpers() {
    pkill -x sea-gamepad 2>/dev/null || true
    pkill -x sea-panel 2>/dev/null || true
    pkill -x sea-appmenu 2>/dev/null || true
    pkill -f 'sea-kdeconnect\.py' 2>/dev/null || true
    # only the wallpaper player this bar started (pidfile or our cached wallvideo), not a user's own mpvpaper
    pidf="${XDG_RUNTIME_DIR:-/tmp}/sea-wallpaper-play.pid"
    if [ -f "$pidf" ]; then
        kill "$(cat "$pidf" 2>/dev/null)" 2>/dev/null || true
        rm -f "$pidf"
    fi
    pkill -f 'mpvpaper.*sea-shell/wallvideo' 2>/dev/null || true
    pkill -KILL -f 'mpvpaper.*sea-shell/wallvideo' 2>/dev/null || true
}
cleanup() {
    if [ -n "$child" ]; then
        kill "$child" 2>/dev/null
        wait "$child" 2>/dev/null
    fi
    reap_helpers
    [ "$(cat "$PIDFILE" 2>/dev/null)" = "$$" ] && rm -f "$PIDFILE"
    exit 0
}
trap cleanup TERM INT HUP

# ---- do not hand the desktop a developer's environment ---------------------
# Everything the launcher starts is a CHILD OF THE BAR and inherits this process's
# environment. Restart the bar from inside an editor's integrated terminal — which is
# exactly what you do while working on it — and the whole desktop inherits that editor's
# variables. ELECTRON_RUN_AS_NODE=1 is the one that bites: every Electron app launched
# from the launcher then starts as plain node and dies, while the same app started from a
# terminal works, because the terminal was started by Hyprland and is clean. Cider and
# Obsidian were unlaunchable this way and it looked like the launcher was broken.
#
# These are all injected by editors/toolchains and none of them mean anything to a bar.
unset ELECTRON_RUN_AS_NODE ELECTRON_NO_ATTACH_CONSOLE ELECTRON_IS_DEV \
      ELECTRON_FORCE_IS_PACKAGED ELECTRON_DISABLE_SECURITY_WARNINGS \
      NODE_OPTIONS CHROME_DESKTOP
for v in $(env | sed -n 's/^\(VSCODE_[A-Z_]*\)=.*/\1/p'); do unset "$v"; done
# LD_LIBRARY_PATH pointed at an editor's bundled electron would break any app that loads
# a different one; the bar itself has never needed it.
case "$LD_LIBRARY_PATH" in *code*|*electron*) unset LD_LIBRARY_PATH ;; esac
# Packaged editors (Cursor's AppImage layout) set XDG_DATA_DIRS to their own share dir
# alone, which hides /usr/share: the launcher then finds no icon theme and no system
# .desktop files, and every app falls back to a letter. Drop editor entries from it and
# from PATH, and keep the spec default dirs in.
unset APPDIR APPIMAGE ARGV0 OWD
strip_editor_dirs() {
    printf '%s' "$1" | tr ':' '\n' | grep -vE '^$|/opt/cursor|/\.mount_|/(code|cursor|electron)[^/]*/' | paste -sd: -
}
data_dirs=$(strip_editor_dirs "$XDG_DATA_DIRS")
for d in /usr/local/share /usr/share; do
    case ":$data_dirs:" in *":$d:"*) ;; *) data_dirs="${data_dirs:+$data_dirs:}$d" ;; esac
done
XDG_DATA_DIRS="$data_dirs"
PATH=$(strip_editor_dirs "$PATH")
export XDG_DATA_DIRS PATH

# A long-lived editor or supervisor can retain a retired compositor signature.
# Fast path: if the current signature already has a live Hyprland socket, skip spawning
# hyprctl + python3 (~30-60 ms saved on every boot/restart).
refresh_session() {
    if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] &&
       [ -S "${XDG_RUNTIME_DIR:-/tmp}/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock" ]; then
        return 0
    fi
    live_signature=$(hyprctl instances -j 2>/dev/null | python3 -c '
import json, os, sys
try:
    matches = [i for i in json.load(sys.stdin) if i.get("wl_socket") == os.environ.get("WAYLAND_DISPLAY")]
    if matches: print(max(matches, key=lambda i: i.get("time", 0))["instance"])
except (ValueError, KeyError): pass
')
    if [ -n "$live_signature" ]; then
        HYPRLAND_INSTANCE_SIGNATURE="$live_signature"
        export HYPRLAND_INSTANCE_SIGNATURE
    fi
}

# GLVND loads every vendor's EGL into every process, so on a hybrid laptop the bar carried
# NVIDIA's libraries (about 30 MB) while drawing on the integrated GPU. Only when there is a
# Mesa GPU to draw on: on an NVIDIA-only machine this would leave no driver at all.
mesa_egl=/usr/share/glvnd/egl_vendor.d/50_mesa.json
if [ -z "$__EGL_VENDOR_LIBRARY_FILENAMES" ] && [ -f "$mesa_egl" ] &&
    readlink /sys/class/drm/renderD*/device/driver 2>/dev/null | grep -qE '/(i915|xe|amdgpu)$'; then
    export __EGL_VENDOR_LIBRARY_FILENAMES="$mesa_egl"
fi

# Quickshell links libjemalloc.so.2. On high-core-count CPUs jemalloc defaults to 4*ncpus
# arenas (64+ arenas) with 10s lazy decay and no background thread, stranding freed panel
# heap in idle arenas. Keep arena count at 1 with a small tcache and prompt dirty decay.
if [ -z "${MALLOC_CONF:-}" ]; then
    export MALLOC_CONF="narenas:1,dirty_decay_ms:500,muzzy_decay_ms:0,tcache_max:4096,background_thread:true"
fi
# The bar runs event-driven bindings, not tight JS loops; disabling V4 JIT avoids ~4-8 MB
# of executable JITCode memfds and compiler scratch heap with no noticeable latency impact.
if [ -z "${QV4_FORCE_INTERPRETER:-}" ]; then
    export QV4_FORCE_INTERPRETER=1
fi

# QT_QPA_PLATFORMTHEME=gtk3 pulls libgtk-3/gdk/cairo/pango/gio (~15-20 MB RSS) into the bar
# even though sea-shell draws its own QML UI and never opens native GTK dialogs. The only
# thing it provided was the icon theme name; read it directly into QS_ICON_THEME instead.
if [ -z "${QS_ICON_THEME:-}" ]; then
    _icon_theme=""
    for _ini in "${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/settings.ini" \
                "${XDG_CONFIG_HOME:-$HOME/.config}/gtk-4.0/settings.ini"; do
        [ -f "$_ini" ] || continue
        _icon_theme=$(sed -n 's/^[[:space:]]*gtk-icon-theme-name[[:space:]]*=[[:space:]]*//p' "$_ini" | head -n1 | tr -d '\r')
        [ -n "$_icon_theme" ] && break
    done
    [ -n "$_icon_theme" ] && export QS_ICON_THEME="$_icon_theme"
fi
export QT_QPA_PLATFORMTHEME=""

# Run quickshell through a symlink named `seashell` so the kernel sets /proc/<pid>/comm
# (shown by ps, btop, htop, and the Dashboard) to `seashell` instead of `qs`.
# Quickshell IPC (`qs -c sea-shell ipc ...`) keys on the config path, not argv[0].
SEA_BIN="${XDG_RUNTIME_DIR:-/tmp}/seashell"
qs_target=$(command -v quickshell || command -v qs || true)
if [ -n "$qs_target" ]; then
    ln -sfn "$qs_target" "$SEA_BIN" 2>/dev/null || SEA_BIN="$qs_target"
else
    SEA_BIN="qs"
fi

fails=0
reap_helpers
while :; do
    refresh_session
    start=$(date +%s)
    # 9<&- : do NOT leak the lock fd into the bar. Everything the bar spawns
    # (sea-kdeconnect.py, the cliphist wl-paste watchers) inherits it otherwise and
    # keeps the lock held long after the bar is gone, so every later supervisor sees
    # a taken lock and exits silently — leaving no bar at all.
    # The gaming session (hypr/gaming.lua) runs big picture on its own instead of the bar.
    if [ "$SEA_SESSION" = gaming ]; then
        "$SEA_BIN" -n -p "$HOME/.config/quickshell/sea-shell/gaming.qml" 9<&- &
    else
        "$SEA_BIN" -n -c sea-shell 9<&- &
    fi
    child=$!
    wait "$child"
    rc=$?
    child=""
    reap_helpers
    run=$(( $(date +%s) - start ))

    # 143 = SIGTERM: something killed the bar deliberately. Respawn it anyway —
    # that is what an old-style `pkill -xf 'qs -c sea-shell'` expects to be able
    # to do. Deliberately stopping the SUPERVISOR is what --restart / TERM is for.
    echo "$(date '+%F %T') bar exited rc=$rc after ${run}s" >> "$LOG"

    # --no-duplicate exits successfully when a user has already started a bar.
    # Wait for that instance rather than spawning alongside it or counting a crash.
    if [ "$rc" -eq 0 ]; then
        fails=0
        sleep 2
        continue
    fi

    if [ "$run" -lt 5 ]; then
        fails=$((fails + 1))
        if [ "$fails" -ge 5 ]; then
            notify-send -u critical 'sea-shell' \
                'Bar keeps failing at startup — supervisor stopped. See sea-shell-supervisor.log' 2>/dev/null
            rm -f "$PIDFILE"
            exit 1
        fi
        sleep 2
    else
        fails=0
        sleep 1
    fi
done
