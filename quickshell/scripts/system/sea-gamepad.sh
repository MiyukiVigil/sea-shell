#!/bin/sh
# Prefer sea-gamepad.py when libSDL3 is present (needed for Switch 2 Pro 057e:2069 HIDAPI
# support in both Big Picture 'grab' mode and Settings '--inspect' mode); otherwise use the
# native Rust sea-gamepad binary. SEA_GAMEPAD_RS=1 forces Rust; SEA_GAMEPAD_PY=1 forces Python.
DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
if [ -n "${SEA_GAMEPAD_PY:-}" ]; then
  exec python3 "$DIR/sea-gamepad.py" "$@"
fi
for arg in "$@"; do
  if [ "$arg" = "--inspect" ]; then
    exec python3 "$DIR/sea-gamepad.py" "$@"
  fi
done
if [ -z "${SEA_GAMEPAD_RS:-}" ] && { [ -e /usr/lib/libSDL3.so.0 ] || [ -e /usr/lib64/libSDL3.so.0 ]; }; then
  exec python3 "$DIR/sea-gamepad.py" "$@"
fi
if [ -x "$DIR/sea-gamepad" ]; then
  exec "$DIR/sea-gamepad" "$@"
fi
exec python3 "$DIR/sea-gamepad.py" "$@"
