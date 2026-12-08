#!/bin/sh
# sea-shell — Instant Replay (ShadowPlay-style rolling clip buffer)
#
# Records rolling 10-second MPEG-TS segments via wf-recorder (hardware h264_nvenc when
# available, else ultrafast libx264) into /tmp/sea-replay/ and keeps only the most recent
# window (30s or 60s). `save` concatenates the ring buffer losslessly (<0.2s via ffmpeg
# -c copy) directly into ~/Videos/Recordings/Replay-YYYYMMDD-HHMMSS.mp4.
#
# Usage:
#   sea-replay.sh start [30|60]
#   sea-replay.sh stop
#   sea-replay.sh toggle [30|60]
#   sea-replay.sh save
#   sea-replay.sh status        -> "active|<secs>" or "inactive"

DIR="/tmp/sea-replay"
PIDFILE="/tmp/sea-replay.pid"
OUT_DIR="$HOME/Videos/Recordings"
SEG_SEC=10

is_alive() {
    [ -f "$PIDFILE" ] || return 1
    p=$(awk 'NR==1' "$PIDFILE" 2>/dev/null)
    [ -n "$p" ] && kill -0 "$p" 2>/dev/null
}

focused_output() {
    hyprctl monitors -j 2>/dev/null | jq -r 'first(.[] | select(.focused) | .name) // empty' 2>/dev/null
}

def_monitor() {
    s=$(pactl get-default-sink 2>/dev/null)
    [ -n "$s" ] && printf '%s.monitor' "$s"
}

pick_codec() {
    if ffmpeg -hide_banner -encoders 2>/dev/null | grep -q 'h264_nvenc'; then
        printf 'h264_nvenc'
    else
        printf 'libx264'
    fi
}

stop_replay() {
    if [ -f "$PIDFILE" ]; then
        lp=$(awk 'NR==1' "$PIDFILE" 2>/dev/null)
        wp=$(awk 'NR==3' "$PIDFILE" 2>/dev/null)
        [ -n "$wp" ] && kill -INT "$wp" 2>/dev/null || true
        [ -n "$lp" ] && kill "$lp" 2>/dev/null || true
        sleep 0.2
        [ -n "$wp" ] && kill -KILL "$wp" 2>/dev/null || true
        rm -f "$PIDFILE"
    fi
    rm -rf "$DIR"
    echo "inactive"
}

start_replay() {
    secs="${1:-30}"
    case "$secs" in
        15|30|60|90|120) ;;
        *) secs=30 ;;
    esac
    if is_alive; then
        echo "active|$secs"
        return 0
    fi
    command -v wf-recorder >/dev/null 2>&1 || { echo "missing wf-recorder" >&2; exit 1; }
    command -v ffmpeg >/dev/null 2>&1 || { echo "missing ffmpeg" >&2; exit 1; }

    rm -rf "$DIR"
    mkdir -p "$DIR" "$OUT_DIR"
    keep=$(( (secs / SEG_SEC) + 2 ))
    out=$(focused_output)
    mon=$(def_monitor)
    codec=$(pick_codec)

    # Background ring-buffer worker loop
    (
        idx=0
        trap 'kill "$wfp" 2>/dev/null; exit 0' TERM INT HUP
        while :; do
            seg=$(printf '%s/seg-%06d.ts' "$DIR" "$idx")
            idx=$((idx + 1))
            if [ "$codec" = "h264_nvenc" ]; then
                set -- wf-recorder -c h264_nvenc -p preset=p1 -p tune=ull -p rc=cbr -p b=10M -x yuv420p -F fps=60 -m mpegts -f "$seg"
            else
                set -- wf-recorder -c libx264 -p preset=ultrafast -p crf=24 -x yuv420p -F fps=60 -m mpegts -f "$seg"
            fi
            [ -n "$out" ] && set -- "$@" -o "$out"
            [ -n "$mon" ] && set -- "$@" "--audio=$mon"
            "$@" >/dev/null 2>&1 &
            wfp=$!
            printf '%s\n%s\n%s\n' "$$" "$secs" "$wfp" > "$PIDFILE"
            sleep "$SEG_SEC"
            kill -INT "$wfp" 2>/dev/null || true
            wait "$wfp" 2>/dev/null || true
            # Prune segments older than the rolling window
            ls -1t "$DIR"/seg-*.ts 2>/dev/null | tail -n +"$((keep + 1))" | xargs -r rm -f
        done
    ) </dev/null >/dev/null 2>&1 &
    printf '%s\n%s\n\n' "$!" "$secs" > "$PIDFILE"
    notify-send -i media-record "sea-shell" "Instant Replay ON (last ${secs}s · ${codec})" 2>/dev/null || true
    echo "active|$secs"
}

save_replay() {
    if ! is_alive; then
        notify-send -i dialog-warning "sea-shell" "Instant Replay is not running" 2>/dev/null || true
        echo "inactive"
        return 1
    fi
    secs=$(awk 'NR==2' "$PIDFILE" 2>/dev/null)
    [ -z "$secs" ] && secs=30
    wp=$(awk 'NR==3' "$PIDFILE" 2>/dev/null)
    # Flush current live segment so the very latest moment is included
    [ -n "$wp" ] && kill -INT "$wp" 2>/dev/null || true
    sleep 0.35

    need=$(( (secs / SEG_SEC) + 1 ))
    files=$(ls -1t "$DIR"/seg-*.ts 2>/dev/null | head -n "$need" | tac)
    if [ -z "$files" ]; then
        notify-send -i dialog-warning "sea-shell" "Replay buffer is still warming up" 2>/dev/null || true
        echo "empty"
        return 1
    fi
    list="$DIR/concat.txt"
    : > "$list"
    for f in $files; do
        [ -s "$f" ] && printf "file '%s'\n" "$f" >> "$list"
    done
    mkdir -p "$OUT_DIR"
    dest="$OUT_DIR/Replay-$(date +%Y%m%d-%H%M%S).mp4"
    if ffmpeg -y -loglevel error -f concat -safe 0 -i "$list" -c copy -movflags +faststart "$dest" 2>/dev/null; then
        notify-send -i video-x-generic "sea-shell" "Saved ${secs}s replay ($(basename "$dest"))" 2>/dev/null || true
        echo "$dest"
        return 0
    else
        notify-send -u critical -i dialog-error "sea-shell" "Failed to save replay clip" 2>/dev/null || true
        return 1
    fi
}

case "${1:-status}" in
    start)  start_replay "${2:-30}" ;;
    stop)   stop_replay ;;
    toggle) if is_alive; then stop_replay; else start_replay "${2:-30}"; fi ;;
    save)   save_replay ;;
    status)
        if is_alive; then
            secs=$(awk 'NR==2' "$PIDFILE" 2>/dev/null)
            echo "active|${secs:-30}"
        else
            echo "inactive"
        fi
        ;;
    *) echo "usage: $0 start [30|60]|stop|toggle [30|60]|save|status" >&2; exit 2 ;;
esac
