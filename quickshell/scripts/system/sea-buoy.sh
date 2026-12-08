#!/bin/sh
# sea-shell 9.0 — Buoys: Live Activity Bar Pill CLI & Shell Hook Generator
#
# Usage:
#   sea-buoy.sh start <id> <label> [source_addr]
#   sea-buoy.sh update <id> <label> <percent>
#   sea-buoy.sh done <id> <label> [ok|fail]
#   sea-buoy.sh clear
#   sea-buoy.sh hook-zsh | hook-bash | hook-fish
set -eu

cmd="${1:-}"
shift || true

case "$cmd" in
    start)
        id="${1:-job-$$}"
        label="${2:-Running task}"
        src="${3:-}"
        if [ -z "$src" ] && command -v hyprctl >/dev/null 2>&1; then
            src=$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null || true)
        fi
        exec qs -c sea-shell ipc call buoy start "$id" "$label" "$src" >/dev/null 2>&1 || true
        ;;
    update)
        id="${1:-job-$$}"
        label="${2:-Running task}"
        pct="${3:-0}"
        exec qs -c sea-shell ipc call buoy update "$id" "$label" "$pct" >/dev/null 2>&1 || true
        ;;
    done)
        id="${1:-job-$$}"
        label="${2:-Task finished}"
        status="${3:-ok}"
        exec qs -c sea-shell ipc call buoy done "$id" "$label" "$status" >/dev/null 2>&1 || true
        ;;
    clear)
        exec qs -c sea-shell ipc call buoy clear >/dev/null 2>&1 || true
        ;;
    hook-zsh)
        cat <<'EOF'
# sea-shell Buoys — auto-raise a bar Buoy for terminal commands running >15s
_sea_buoy_preexec() {
    _SEA_BUOY_CMD="$1"
    _SEA_BUOY_T0=$EPOCHSECONDS
    _SEA_BUOY_ID="term-$$-$_SEA_BUOY_T0"
    _SEA_BUOY_ADDR="$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null)"
    ( sleep 15 && [ -f "/tmp/sea-buoy-live-$_SEA_BUOY_ID" ] && qs -c sea-shell ipc call buoy start "$_SEA_BUOY_ID" "${_SEA_BUOY_CMD:0:42}" "$_SEA_BUOY_ADDR" >/dev/null 2>&1 ) &!
    : > "/tmp/sea-buoy-live-$_SEA_BUOY_ID"
}
_sea_buoy_precmd() {
    local ec=$?
    if [ -n "${_SEA_BUOY_ID:-}" ]; then
        rm -f "/tmp/sea-buoy-live-$_SEA_BUOY_ID"
        local dt=$(( EPOCHSECONDS - ${_SEA_BUOY_T0:-$EPOCHSECONDS} ))
        if [ "$dt" -ge 15 ]; then
            local st="ok"; [ "$ec" -ne 0 ] && st="fail"
            qs -c sea-shell ipc call buoy done "$_SEA_BUOY_ID" "${_SEA_BUOY_CMD:0:42}" "$st" >/dev/null 2>&1 &!
        fi
        unset _SEA_BUOY_ID _SEA_BUOY_CMD _SEA_BUOY_T0 _SEA_BUOY_ADDR
    fi
}
autoload -Uz add-zsh-hook
add-zsh-hook preexec _sea_buoy_preexec
add-zsh-hook precmd _sea_buoy_precmd
EOF
        ;;
    hook-bash)
        cat <<'EOF'
# sea-shell Buoys — wrap any long command: `buoy cargo build --release`
buoy() {
    local id="term-$$-$(date +%s)"
    local label="$*"
    local addr=""
    command -v hyprctl >/dev/null 2>&1 && addr="$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty' 2>/dev/null)"
    qs -c sea-shell ipc call buoy start "$id" "${label:0:42}" "$addr" >/dev/null 2>&1 &
    "$@"
    local ec=$?
    local st="ok"; [ "$ec" -ne 0 ] && st="fail"
    qs -c sea-shell ipc call buoy done "$id" "${label:0:42}" "$st" >/dev/null 2>&1 &
    return $ec
}
EOF
        ;;
    hook-fish)
        cat <<'EOF'
# sea-shell Buoys — auto-notify commands lasting >=15s
function _sea_buoy_postexec --on-event fish_postexec
    set -l ec $status
    if test "$CMD_DURATION" -ge 15000
        set -l st "ok"
        if test "$ec" -ne 0; set st "fail"; end
        qs -c sea-shell ipc call buoy done "fish-$fish_pid" (string sub -l 42 -- "$argv[1]") "$st" >/dev/null 2>&1 &
    end
end
EOF
        ;;
    *)
        echo "Usage: sea-buoy.sh {start|update|done|clear|hook-zsh|hook-bash|hook-fish}" >&2
        exit 1
        ;;
esac
