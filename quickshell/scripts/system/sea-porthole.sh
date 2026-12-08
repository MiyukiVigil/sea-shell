#!/bin/sh
# sea-shell 9.0 — Launch a Porthole (live ScreencopyView floating window peek)
# Uses the currently focused Hyprland window (or an explicit window address as $1).
set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UI_DIR="$HOME/.config/quickshell/sea-shell"
[ -f "$UI_DIR/Porthole.qml" ] || UI_DIR="$SCRIPT_DIR/../../ui"

ADDR="${1:-}"
if [ -z "$ADDR" ] && command -v hyprctl >/dev/null 2>&1; then
    ADDR=$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null || true)
fi

SEA_PORTHOLE_ADDR="$ADDR" exec qs -p "$UI_DIR/Porthole.qml"
