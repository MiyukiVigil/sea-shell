#!/bin/sh
# sea-shell — reboot once into the CachyOS Easy Anti-Cheat kernel via eac-setup boot.
# Waits briefly so PowerMenu releases Exclusive Wayland focus before PolkitDialog opens,
# invokes pkexec with --disable-internal-agent (avoids silent TTY-agent failure when
# launched detached from systemd user services), falls back to a floating terminal
# sudo prompt if no polkit agent answers (exit 127), and surfaces any error via notify-send.

sleep 0.18

if [ ! -x /usr/bin/eac-setup ]; then
    notify-send -a sea-shell -u critical -i dialog-error \
        "EAC Reboot Unavailable" "/usr/bin/eac-setup is not installed."
    exit 1
fi

err=$(pkexec --disable-internal-agent /usr/bin/eac-setup boot 2>&1)
rc=$?

# 0 = rebooting now; 126 = user cancelled the Polkit password prompt
if [ "$rc" -eq 0 ] || [ "$rc" -eq 126 ]; then
    exit "$rc"
fi

# 127 = Polkit auth agent refused/not reachable from detached user unit -> floating sudo fallback
if [ "$rc" -eq 127 ] && command -v kitty >/dev/null 2>&1; then
    exec kitty --class sea-wifi --title "Reboot to Easy Anti-Cheat" \
        sh -c 'echo "Authenticating to reboot once into Easy Anti-Cheat kernel..."; echo; sudo /usr/bin/eac-setup boot || { echo; read -n 1 -s -r -p "Press any key to close..."; }'
fi

msg=$(printf '%s' "$err" | tail -n 3)
[ -z "$msg" ] && msg="eac-setup boot exited with status $rc."
notify-send -a sea-shell -u critical -i dialog-error "EAC Reboot Failed" "$msg"
exit "$rc"
