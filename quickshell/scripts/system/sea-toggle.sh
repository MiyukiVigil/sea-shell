#!/bin/sh
# sea-shell — toggle a Quickshell overlay (settings/power/wallpaper) without stacking dupes.
# Usage: sea-toggle.sh <name>   →   toggles ~/.config/quickshell/sea-shell/<name>.qml
# Press once to open, again to close. Stale pidfiles (overlay closed via Esc) are handled.
name="$1"
file="$HOME/.config/quickshell/sea-shell/${name}.qml"
pidf="/tmp/sea-${name}.pid"

# the power menu is kept in the running shell; this process route is only the fallback
if [ "$name" = power ] && qs -c sea-shell ipc call power toggle >/dev/null 2>&1; then
    exit 0
fi
# so is the dashboard: opening the resident copy is instant, a new process is not
if [ "$name" = Dashboard ] && qs -c sea-shell ipc call dashboard toggle >/dev/null 2>&1; then
    exit 0
fi
# and the screenshot picker
if [ "$name" = screenshot ] && qs -c sea-shell ipc call screenshot toggle >/dev/null 2>&1; then
    exit 0
fi

if [ -f "$pidf" ] && kill -0 "$(cat "$pidf" 2>/dev/null)" 2>/dev/null; then
    kill "$(cat "$pidf")" 2>/dev/null
    rm -f "$pidf"
else
    # Keep standalone overlays light on hybrid GPUs (avoid loading ~40 MB of NVIDIA EGL
    # onto the Mesa iGPU) and cap jemalloc arenas so freed heap returns promptly.
    mesa_egl=/usr/share/glvnd/egl_vendor.d/50_mesa.json
    if [ -z "${__EGL_VENDOR_LIBRARY_FILENAMES:-}" ] && [ -f "$mesa_egl" ] &&
        readlink /sys/class/drm/renderD*/device/driver 2>/dev/null | grep -qE '/(i915|xe|amdgpu)$'; then
        export __EGL_VENDOR_LIBRARY_FILENAMES="$mesa_egl"
    fi
    if [ -z "${MALLOC_CONF:-}" ]; then
        export MALLOC_CONF="narenas:2,dirty_decay_ms:1000,muzzy_decay_ms:0,background_thread:true"
    fi
    # Pure QML overlays don't need QtWidgets/GTK3 platform theme plugins (~15 MB saved).
    if [ "$name" = wallpaper ]; then
        export QT_QPA_PLATFORMTHEME=""
        export QSG_RHI_PREFER_SOFTWARE_RENDERER=0
    fi
    qs -p "$file" &
    echo $! > "$pidf"
fi
