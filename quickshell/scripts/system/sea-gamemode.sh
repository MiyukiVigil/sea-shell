#!/bin/sh
# sea-shell — Game Mode v2.
#
#   sea-gamemode.sh on [standard|ultra] | off | toggle | status | tier <standard|ultra> | auto-on | auto-off
#
# Strips the desktop back to what a game actually needs, applies display/audio/process
# optimizations from ~/.config/sea-shell/gamemode.json, and restores EVERYTHING back to its
# exact prior value on exit.
#
# State lives in XDG_RUNTIME_DIR — does not survive reboot, DOES survive bar restarts.

STATE="${XDG_RUNTIME_DIR:-/tmp}/sea-gamemode.json"
GMCFG="$HOME/.config/sea-shell/gamemode.json"
WPFILE="$HOME/.config/sea-shell/wallpaper"
FANPREF="$HOME/.config/sea-shell/gaming-fans"
FANHELPER=/usr/local/bin/sea-fancurve
HOLD="${XDG_RUNTIME_DIR:-/tmp}/sea-gamemode-feral.pid"
SKIP="${XDG_RUNTIME_DIR:-/tmp}/sea-gamemode-skip"
HERE="$HOME/.config/quickshell/sea-shell"

if ! hyprctl version >/dev/null 2>&1; then
    sig=$(ls -t "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr" 2>/dev/null | head -1)
    [ -n "$sig" ] && export HYPRLAND_INSTANCE_SIGNATURE="$sig"
fi

hypr() { hyprctl eval "$1" >/dev/null 2>&1; }
hypr_exec() { hyprctl dispatch "hl.dsp.exec_cmd('$1')" >/dev/null 2>&1; }

getopt_val() {
    hyprctl getoption "$1" 2>/dev/null | head -1 | awk '{print $NF}'
}

getopt_gap() {
    hyprctl getoption "$1" 2>/dev/null | head -1 | sed -n 's/^css gap data:[[:space:]]*//p'
}

gap_lua() {
    set -- $1
    case "$1:$2:$3:$4" in
        [0-9]*:[0-9]*:[0-9]*:[0-9]*)
            printf '{ top = %s, right = %s, bottom = %s, left = %s }' "$1" "$2" "$3" "$4"
            ;;
    esac
}

hypr_toast() {
    hyprctl notify -1 3500 "rgb(63c7dd)" "$1" >/dev/null 2>&1 || true
}

is_on() { [ -f "$STATE" ] && grep -q '"on"[[:space:]]*:[[:space:]]*true' "$STATE" 2>/dev/null; }
is_auto() { grep -q '"auto"[[:space:]]*:[[:space:]]*true' "$STATE" 2>/dev/null; }
is_suspended() { grep -q '"shell_suspended"[[:space:]]*:[[:space:]]*true' "$STATE" 2>/dev/null; }

state_get() {
    python3 - "$STATE" "$1" <<'PY' 2>/dev/null
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    v = d.get(sys.argv[2], "")
    if isinstance(v, bool):
        print("true" if v else "false")
    elif isinstance(v, list):
        print(" ".join(str(x) for x in v))
    elif v is None:
        print("")
    else:
        print(v)
except Exception:
    print("")
PY
}

cfg_get() {
    python3 - "$GMCFG" "$1" "$2" <<'PY' 2>/dev/null
import json, os, sys
p, key, default = sys.argv[1], sys.argv[2], sys.argv[3]
d = {}
try:
    d = json.load(open(p))
except Exception:
    pass
if key == "tier" and "tier" not in d:
    try:
        ap = json.load(open(os.path.expanduser("~/.config/sea-shell/appearance.json")))
        if ap.get("suspendShellGaming"):
            print("ultra"); sys.exit(0)
    except Exception:
        pass
v = d.get(key, default)
if isinstance(v, bool):
    print("true" if v else "false")
elif isinstance(v, list):
    print(" ".join(str(x) for x in v))
else:
    print(v if v is not None else default)
PY
}

fans() { [ -x "$FANHELPER" ] && sudo -n "$FANHELPER" "$1" >/dev/null 2>&1; }
fan_now() { sh "$HERE/sea-perf.sh" status 2>/dev/null; }

feral_release() {
    pid=$(cat "$HOLD" 2>/dev/null)
    [ -n "$pid" ] && [ "$(cat "/proc/$pid/comm" 2>/dev/null)" = gamemoded ] && kill "$pid" 2>/dev/null
    rm -f "$HOLD"
}

feral_hold() {
    feral_release
    command -v gamemoded >/dev/null 2>&1 || return 0
    setsid gamemoded -r >/dev/null 2>&1 &
    echo $! > "$HOLD"
}

restore_profile() {
    powerprofilesctl set "$1" 2>/dev/null && return
    (
        i=0
        while [ "$i" -lt 60 ]; do
            sleep 0.5
            powerprofilesctl set "$1" 2>/dev/null && exit 0
            i=$((i + 1))
        done
    ) >/dev/null 2>&1 &
}

# Boost focused/internal monitor to max available refresh rate at current resolution; print "name|old_mode|new_mode".
boost_refresh_apply() {
    python3 - <<'PY' 2>/dev/null
import json, subprocess, sys
try:
    mons = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"], text=True))
except Exception:
    sys.exit(0)
mon = next((m for m in mons if m.get("focused")), mons[0] if mons else None)
if not mon:
    sys.exit(0)
name = mon.get("name", "")
w, h = int(mon.get("width", 0)), int(mon.get("height", 0))
cur_hz = float(mon.get("refreshRate", 0))
scale = mon.get("scale", 1)
mx, my = int(mon.get("x", 0)), int(mon.get("y", 0))
best_hz = cur_hz
for mode in mon.get("availableModes", []):
    if "@" not in mode or "x" not in mode:
        continue
    res, hz_s = mode.split("@", 1)
    try:
        mw, mh = [int(x) for x in res.split("x", 1)]
        hz = float(hz_s.replace("Hz", ""))
    except ValueError:
        continue
    if mw == w and mh == h and hz > best_hz + 1.0:
        best_hz = hz
if best_hz > cur_hz + 1.0 and name:
    old_spec = f"{name},{w}x{h}@{cur_hz:.2f},{mx}x{my},{scale}"
    new_spec = f"{name},{w}x{h}@{best_hz:.2f},{mx}x{my},{scale}"
    subprocess.run(["hyprctl", "keyword", "monitor", new_spec], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(old_spec)
PY
}

# Freeze matching background heavy apps with SIGSTOP, printing space-separated frozen PIDs.
freeze_heavy_apps() {
    list="$1"
    [ -z "$list" ] && return
    python3 - "$list" <<'PY' 2>/dev/null
import os, signal, sys
targets = {w.strip().lower() for w in sys.argv[1].split() if w.strip()}
me = os.getpid()
frozen = []
for entry in os.listdir("/proc"):
    if not entry.isdigit():
        continue
    pid = int(entry)
    if pid == me:
        continue
    try:
        comm = open(f"/proc/{pid}/comm").read().strip().lower()
    except OSError:
        continue
    if any(t in comm for t in targets):
        try:
            os.kill(pid, signal.SIGSTOP)
            frozen.append(str(pid))
        except OSError:
            pass
print(" ".join(frozen))
PY
}

gm_on() {
    auto=${1:-false}
    req_tier=${2:-}
    [ -z "$req_tier" ] && req_tier=$(cfg_get tier standard)
    [ "${SEA_SESSION:-}" = gaming ] && req_tier=standard

    if is_on; then
        cur_tier=$(state_get tier)
        if [ -n "$req_tier" ] && [ "$req_tier" != "$cur_tier" ]; then
            gm_off >/dev/null 2>&1
        else
            echo "already on"; return 0
        fi
    fi

    # ---- read gamemode.json options ----
    want_vrr=$(cfg_get vrr true)
    want_tear=$(cfg_get tearing false)
    want_night=$(cfg_get disable_night_light true)
    want_hz=$(cfg_get boost_refresh true)
    want_sink=$(cfg_get audio_sink "")
    want_freeze=$(cfg_get freeze_apps false)
    freeze_list=$(cfg_get freeze_list "chromium brave firefox zen-bin discord vesktop")
    want_scx=$(cfg_get scx_sched "keep")

    # ---- capture current desktop state BEFORE changing anything ----
    prof=$(powerprofilesctl get 2>/dev/null || echo balanced)
    scx_prev=""
    scx_prev_mode=""
    scx_do_switch=false
    # Never trigger an interactive Polkit password popup from Game Mode (e.g. inside BPM/games).
    # pkcheck without --allow-user-interaction succeeds ONLY when passwordless Polkit permission exists.
    if [ -n "$want_scx" ] && [ "$want_scx" != "keep" ] \
        && command -v scxctl >/dev/null 2>&1 \
        && command -v pkcheck >/dev/null 2>&1 \
        && pkcheck --action-id org.scx.loader.manage-schedulers --process "$$" >/dev/null 2>&1; then
        scx_line=$(scxctl get 2>/dev/null || true)
        case "$scx_line" in
            running\ *)
                scx_prev=$(printf '%s' "$scx_line" | awk '{print tolower($2)}')
                scx_prev_mode=$(printf '%s' "$scx_line" | awk '{print tolower($4)}')
                ;;
            *)
                scx_prev="none"
                ;;
        esac
        if [ "$scx_prev" = "$want_scx" ] && [ "$scx_prev_mode" = "gaming" ]; then
            # Already running the requested scheduler in gaming mode — nothing to switch or restore.
            scx_prev=""
            scx_prev_mode=""
        else
            scx_do_switch=true
        fi
    fi
    blur=$(getopt_val decoration:blur:enabled)
    shadow=$(getopt_val decoration:shadow:enabled)
    anim=$(getopt_val animations:enabled)
    rounding=$(getopt_val decoration:rounding)
    gaps_in=$(getopt_gap general:gaps_in)
    gaps_out=$(getopt_gap general:gaps_out)
    border_size=$(getopt_val general:border_size)
    inact_op=$(getopt_val decoration:inactive_opacity)
    vrr_prev=$(getopt_val misc:vrr)
    tear_prev=$(getopt_val general:allow_tearing)
    wp=$(cat "$WPFILE" 2>/dev/null | tr -d '\n\r')
    idle=0; pgrep -x hypridle >/dev/null 2>&1 && idle=1
    fan=$(fan_now)
    want=$(cat "$FANPREF" 2>/dev/null | tr -d '\n\r')

    night_cmd=""
    if [ "$want_night" = true ]; then
        npid=$(pgrep -x hyprsunset 2>/dev/null | head -1)
        if [ -n "$npid" ] && [ -r "/proc/$npid/cmdline" ]; then
            night_cmd=$(tr '\0' ' ' < "/proc/$npid/cmdline" | sed 's/[[:space:]]*$//')
        fi
    fi

    prev_sink=""
    if [ -n "$want_sink" ] && command -v pactl >/dev/null 2>&1; then
        cur_sink=$(pactl get-default-sink 2>/dev/null || true)
        if [ -n "$cur_sink" ] && [ "$cur_sink" != "$want_sink" ]; then
            if pactl list short sinks 2>/dev/null | awk '{print $2}' | grep -qx "$want_sink"; then
                prev_sink="$cur_sink"
                pactl set-default-sink "$want_sink" >/dev/null 2>&1 || prev_sink=""
            fi
        fi
    fi

    prev_mon=""
    if [ "$want_hz" = true ]; then
        prev_mon=$(boost_refresh_apply)
    fi

    frozen_pids=""
    if [ "$want_freeze" = true ] || [ "$req_tier" = ultra ]; then
        frozen_pids=$(freeze_heavy_apps "$freeze_list")
    fi

    # Ultra tier strips heavy wallpaper daemons, clipboard watchers, and freezes background
    # apps for maximum FPS — WITHOUT killing quickshell, Big Picture Mode, or controller daemons
    # so you can always control Quick Access, BPM, and turn Game Mode back off.
    suspend_shell=false
    ultra_daemons=false
    awww_was=0
    rotate_was=0
    if [ "$req_tier" = ultra ]; then
        ultra_daemons=true
        (pgrep -x awww-daemon >/dev/null 2>&1 || pgrep -x swww-daemon >/dev/null 2>&1) && awww_was=1
        pgrep -f 'sea-wallpaper-rotate\.sh' >/dev/null 2>&1 && rotate_was=1
    fi

    mkdir -p "$(dirname "$STATE")"
    python3 - "$STATE" <<PY
import json, time, sys
state = {
    "on": True,
    "auto": $([ "$auto" = true ] && echo True || echo False),
    "tier": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$req_tier"),
    "started_at": int(time.time()),
    "profile": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$prof"),
    "blur": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$blur"),
    "shadow": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$shadow"),
    "anim": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$anim"),
    "rounding": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$rounding"),
    "gaps_in": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$gaps_in"),
    "gaps_out": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$gaps_out"),
    "border_size": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$border_size"),
    "inactive_opacity": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$inact_op"),
    "vrr_prev": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$vrr_prev"),
    "vrr_changed": $([ "$want_vrr" = true ] && echo True || echo False),
    "tear_prev": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$tear_prev"),
    "tear_changed": $([ "$want_tear" = true ] && echo True || echo False),
    "night_cmd": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$night_cmd"),
    "prev_sink": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$prev_sink"),
    "prev_mon": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$prev_mon"),
    "frozen_pids": [int(x) for x in $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$frozen_pids").split() if x.isdigit()],
    "hypridle": $idle,
    "fans": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$fan"),
    "wallpaper": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$wp"),
    "shell_suspended": $([ "$suspend_shell" = true ] && echo True || echo False),
    "awww_was": $awww_was,
    "rotate_was": $rotate_was,
    "scx_prev": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$scx_prev"),
    "scx_prev_mode": $(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$scx_prev_mode"),
}
with open(sys.argv[1], "w") as f:
    json.dump(state, f)
    f.write("\n")
PY

    [ "$auto" = true ] || feral_hold

    # ---- strip compositor & boost hardware ----
    [ "$idle" = 1 ] && pkill -x hypridle 2>/dev/null
    [ -n "$night_cmd" ] && pkill -x hyprsunset 2>/dev/null
    hypr 'hl.config({ general = { gaps_in = 0, gaps_out = 0, border_size = 0 }, decoration = { rounding = 0, inactive_opacity = 1.0, blur = { enabled = false }, shadow = { enabled = false } }, animations = { enabled = false } })'
    [ "$want_vrr" = true ] && hypr 'hl.config({ misc = { vrr = 2 } })'
    [ "$want_tear" = true ] && hypr 'hl.config({ general = { allow_tearing = true } })'
    case "$want" in auto|quiet|max) [ "$want" != "$fan" ] && fans "$want" ;; esac
    powerprofilesctl set performance 2>/dev/null
    if [ "$scx_do_switch" = true ]; then
        scxctl switch --sched "$want_scx" --mode gaming >/dev/null 2>&1 || scxctl start --sched "$want_scx" --mode gaming >/dev/null 2>&1 || true
    fi

    if [ "$ultra_daemons" = true ]; then
        sh "$HERE/sea-wallpaper-rotate.sh" --stop >/dev/null 2>&1 || true
        pkill -f 'mpvpaper.*sea-shell/wallvideo' 2>/dev/null || true
        pkill -KILL -f 'mpvpaper.*sea-shell/wallvideo' 2>/dev/null || true
        pkill -x awww-daemon 2>/dev/null || true
        pkill -x swww-daemon 2>/dev/null || true
        pkill -f 'wl-paste --type text --watch cliphist store'  2>/dev/null || true
        pkill -f 'wl-paste --type image --watch cliphist store' 2>/dev/null || true
        msg='Ultra game mode on — wallpaper & heavy apps paused (BPM & shell active)'
        [ "$auto" = true ] && msg='Ultra game mode on — restores automatically when game exits'
        notify-send -i input-gaming 'sea-shell' "$msg" 2>/dev/null || hypr_toast "sea-shell: $msg"
    else
        msg='Game mode on — effects off, performance profile'
        [ "$auto" = true ] && msg='Game started — effects off, performance profile'
        [ "$want_vrr" = true ] && msg="$msg, VRR"
        [ -n "$night_cmd" ] && msg="$msg, night light paused"
        case "$want" in auto|quiet|max) msg="$msg, fans $want" ;; esac
        notify-send -i input-gaming 'sea-shell' "$msg" 2>/dev/null
    fi
    echo "on"
}

gm_off() {
    is_on || { echo "already off"; return 0; }

    feral_release

    prof=$(state_get profile); [ -z "$prof" ] && prof=balanced
    blur=$(state_get blur)
    shadow=$(state_get shadow)
    anim=$(state_get anim)
    rounding=$(state_get rounding)
    gaps_in=$(state_get gaps_in)
    gaps_out=$(state_get gaps_out)
    border_size=$(state_get border_size)
    inact_op=$(state_get inactive_opacity)
    vrr_prev=$(state_get vrr_prev)
    vrr_changed=$(state_get vrr_changed)
    tear_prev=$(state_get tear_prev)
    tear_changed=$(state_get tear_changed)
    night_cmd=$(state_get night_cmd)
    prev_sink=$(state_get prev_sink)
    prev_mon=$(state_get prev_mon)
    frozen_pids=$(state_get frozen_pids)
    fan=$(state_get fans)
    idle=$(state_get hypridle)
    was_suspended=0; is_suspended && was_suspended=1
    awww_was=$(state_get awww_was)
    rotate_was=$(state_get rotate_was)
    scx_prev=$(state_get scx_prev)
    scx_prev_mode=$(state_get scx_prev_mode)

    # Restore frozen background apps first
    if [ -n "$frozen_pids" ]; then
        for pid in $frozen_pids; do
            kill -CONT "$pid" 2>/dev/null || true
        done
    fi

    [ "$blur"   = true ] && hypr 'hl.config({ decoration = { blur = { enabled = true } } })'
    [ "$shadow" = true ] && hypr 'hl.config({ decoration = { shadow = { enabled = true } } })'
    [ "$anim"   = true ] && hypr 'hl.config({ animations = { enabled = true } })'
    case "$rounding" in [0-9]*) hypr "hl.config({ decoration = { rounding = $rounding } })" ;; esac
    case "$border_size" in [0-9]*) hypr "hl.config({ general = { border_size = $border_size } })" ;; esac
    case "$inact_op" in [0-9]*) hypr "hl.config({ decoration = { inactive_opacity = $inact_op } })" ;; esac
    gin_tbl=$(gap_lua "$gaps_in")
    [ -n "$gin_tbl" ] && hypr "hl.config({ general = { gaps_in = $gin_tbl } })"
    gout_tbl=$(gap_lua "$gaps_out")
    [ -n "$gout_tbl" ] && hypr "hl.config({ general = { gaps_out = $gout_tbl } })"

    if [ "$vrr_changed" = true ]; then
        case "$vrr_prev" in [0-9]*) hypr "hl.config({ misc = { vrr = $vrr_prev } })" ;; esac
    fi
    if [ "$tear_changed" = true ]; then
        case "$tear_prev" in true|false) hypr "hl.config({ general = { allow_tearing = $tear_prev } })" ;; esac
    fi
    if [ -n "$prev_mon" ]; then
        hyprctl keyword monitor "$prev_mon" >/dev/null 2>&1 || true
    fi
    if [ -n "$prev_sink" ] && command -v pactl >/dev/null 2>&1; then
        pactl set-default-sink "$prev_sink" >/dev/null 2>&1 || true
    fi
    if [ -n "$night_cmd" ] && ! pgrep -x hyprsunset >/dev/null 2>&1; then
        hypr_exec "$night_cmd"
    fi

    case "$fan" in auto|quiet|max) [ "$fan" != "$(fan_now)" ] && fans "$fan" ;; esac
    restore_profile "$prof"
    if [ -n "$scx_prev" ] && command -v scxctl >/dev/null 2>&1 \
        && command -v pkcheck >/dev/null 2>&1 \
        && pkcheck --action-id org.scx.loader.manage-schedulers --process "$$" >/dev/null 2>&1; then
        if [ "$scx_prev" = "none" ]; then
            scxctl stop >/dev/null 2>&1 || true
        elif [ -n "$scx_prev_mode" ]; then
            scxctl switch --sched "$scx_prev" --mode "$scx_prev_mode" >/dev/null 2>&1 || scxctl restore >/dev/null 2>&1 || true
        else
            scxctl restore >/dev/null 2>&1 || true
        fi
    fi

    printf '{"on":false,"tier":"off"}\n' > "$STATE"

    if [ "$idle" = 1 ] && [ "$(cat "$HOME/.config/sea-shell/caffeine" 2>/dev/null)" != 1 ] \
        && ! pgrep -x hypridle >/dev/null; then
        hypr_exec hypridle
    fi

    if [ "$awww_was" = 1 ] || [ "$rotate_was" = 1 ]; then
        hypr_exec "sh $HERE/sea-wallpaper-restore.sh"
    fi

    if [ "$was_suspended" = 1 ]; then
        hypr_toast 'sea-shell: Game mode off — restoring desktop...'
        hypr_exec "sh $HERE/sea-bar-supervisor.sh"
    else
        notify-send -i input-gaming 'sea-shell' 'Game mode off — desktop restored' 2>/dev/null
    fi
    echo "off"
}

case "${1:-toggle}" in
    on)       gm_on false "${2:-}" ;;
    off)      gm_off ;;
    tier)
        case "${2:-}" in
            off)            gm_off ;;
            standard|ultra) gm_on false "$2" ;;
            *)              echo "usage: $0 tier off|standard|ultra" >&2; exit 2 ;;
        esac
        ;;
    auto-on)  [ -f "$SKIP" ] || gm_on true "${2:-}" ;;
    auto-off)
        (
            sleep 8
            gamemoded -s 2>/dev/null | grep -q 'is active' && exit 0
            rm -f "$SKIP"
            if is_on && is_auto; then gm_off; fi
        ) >/dev/null 2>&1 &
        ;;
    status)   is_on && echo on || echo off ;;
    toggle)   if is_on; then gm_off; else gm_on false "${2:-}"; fi ;;
    *)        echo "usage: $0 on [standard|ultra]|off|toggle|tier <off|standard|ultra>|status|auto-on|auto-off" >&2; exit 2 ;;
esac
