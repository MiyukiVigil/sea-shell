#!/bin/sh
# sea-phone.sh — wrapper for sea-phone-ctl / sea-phone-view / sea-phoned
# Finds built Rust binaries in ~/.local/bin, ~/.config/quickshell/sea-shell, or the repo target dir.
set -u

find_bin() {
    name="$1"
    for cand in \
        "$HOME/.local/bin/$name" \
        "$HOME/.config/quickshell/sea-shell/$name" \
        "$HOME/Documents/sea-shell/native/sea-phone/target/release/$name" \
        "$HOME/Documents/sea-shell/native/sea-phone/target/debug/$name"; do
        if [ -x "$cand" ]; then
            printf '%s\n' "$cand"
            return 0
        fi
    done
    command -v "$name" 2>/dev/null || return 1
}

CTL="$(find_bin sea-phone-ctl || true)"
VIEW="$(find_bin sea-phone-view || true)"
DAEMON="$(find_bin sea-phoned || true)"

if [ -z "$CTL" ]; then
    if [ "${1:-}" = "--watch" ]; then
        printf '{"daemon":"missing","devices":[],"notifications":[],"recent_sms":[],"transfers":[]}\n'
        sleep 30
    else
        printf '{"ok":false,"error":"sea-phone-ctl binary not built yet"}\n'
    fi
    exit 1
fi

# Ensure daemon is alive if binary exists
if [ -n "$DAEMON" ] && ! pgrep -x sea-phoned >/dev/null 2>&1; then
    nohup "$DAEMON" >/dev/null 2>&1 &
    sleep 0.25
fi

case "${1:-}" in
    --mirror)
        shift
        DEV="${1:-}"
        CFG="$HOME/.config/sea-shell/phone/view.json"
        MAX_DIM=1280; FPS=60; BITRATE=8000; AUDIO_FLAG=""
        if [ -f "$CFG" ]; then
            eval "$(python3 -c '
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    print(f"MAX_DIM={int(d.get(\"max_dim\", 1280))}")
    print(f"FPS={int(d.get(\"fps\", 60))}")
    print(f"BITRATE={int(d.get(\"bitrate\", 8000))}")
    print("AUDIO_FLAG=--audio" if d.get("audio", False) else "AUDIO_FLAG=")
except Exception:
    pass
' "$CFG" 2>/dev/null || true)"
        fi
        if [ -n "$VIEW" ]; then
            # shellcheck disable=SC2086
            exec "$VIEW" --device "$DEV" --max-dim "$MAX_DIM" --fps "$FPS" --bitrate "$BITRATE" $AUDIO_FLAG
        fi
        exit 1
        ;;
    --open-files)
        DIR="$HOME/Downloads/sea-phone"
        mkdir -p "$DIR"
        for fm in "$HOME/.local/bin/sea-files" "$HOME/.config/quickshell/sea-shell/sea-files" "$HOME/Documents/sea-shell/native/sea-files/target/release/sea-files"; do
            if [ -x "$fm" ]; then
                exec "$fm" "$DIR"
            fi
        done
        exec xdg-open "$DIR"
        ;;
    --pair-qr-png)
        QR_OUT="${XDG_RUNTIME_DIR:-/tmp}/sea-phone-pair.png"
        exec "$CTL" --pair-qr --qr-out "$QR_OUT"
        ;;
    --send-file-pick)
        DEV="${2:-}"
        PICK=""
        if command -v zenity >/dev/null 2>&1; then
            PICK="$(zenity --file-selection --title="Send file to phone" 2>/dev/null || true)"
        elif command -v kdialog >/dev/null 2>&1; then
            PICK="$(kdialog --getopenfilename "$HOME" --title "Send file to phone" 2>/dev/null || true)"
        fi
        if [ -n "$PICK" ] && [ -f "$PICK" ]; then
            exec "$CTL" --device "$DEV" --send-file "$PICK"
        fi
        exit 0
        ;;
    *)
        exec "$CTL" "$@"
        ;;
esac
