#!/usr/bin/env bash
# sea-shell Totem helper: status / list / code / open / config / set-relay / unpair / reset
set -euo pipefail

find_totem() {
  if [[ -n "${TOTEM_BIN:-}" && -x "$TOTEM_BIN" ]]; then
    printf '%s\n' "$TOTEM_BIN"; return 0
  fi
  if command -v totem >/dev/null 2>&1; then command -v totem; return 0; fi
  local candidates=(
    "$HOME/Documents/Personal/MultiPlatformAuthenticator/target/release/totem"
    "$HOME/Documents/Personal/MultiPlatformAuthenticator/target/debug/totem"
    "$HOME/.local/bin/totem" /usr/local/bin/totem /usr/bin/totem
  )
  local p
  for p in "${candidates[@]}"; do
    [[ -x "$p" ]] && { printf '%s\n' "$p"; return 0; }
  done
  return 1
}

find_desktop() {
  if [[ -n "${TOTEM_DESKTOP:-}" && -x "$TOTEM_DESKTOP" ]]; then
    printf '%s\n' "$TOTEM_DESKTOP"; return 0
  fi
  if command -v totem-desktop >/dev/null 2>&1; then command -v totem-desktop; return 0; fi
  local candidates=(
    "$HOME/Documents/Personal/MultiPlatformAuthenticator/target/release/totem-desktop"
    "$HOME/Documents/Personal/MultiPlatformAuthenticator/desktop/src-tauri/target/release/totem-desktop"
    "$HOME/.local/bin/totem-desktop" /usr/bin/totem-desktop
  )
  local p
  for p in "${candidates[@]}"; do
    [[ -x "$p" ]] && { printf '%s\n' "$p"; return 0; }
  done
  return 1
}

json_escape() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }

dump_config() {
  local missing=0
  find_totem >/dev/null 2>&1 || missing=1
  CLI_MISSING="$missing" python3 - <<'PY'
import json, os
from pathlib import Path
p = Path(os.environ.get("TOTEM_CONFIG_DIR") or (Path.home() / ".config" / "Totem")) / "config.json"
out = {
    "ok": True, "paired": False, "phones": [], "relay": None, "accounts": 0,
    "settings": str(p), "missing": os.environ.get("CLI_MISSING") == "1",
}
if p.is_file():
    try:
        d = json.loads(p.read_text())
        phones = [
            {"name": ph.get("name") or "", "id": ph.get("id") or "", "paired_at": ph.get("paired_at")}
            for ph in (d.get("phones") or [])
        ]
        out.update({
            "paired": len(phones) > 0,
            "phones": phones,
            "relay": d.get("relay_url"),
            "accounts": len(d.get("account_cache") or []),
        })
    except Exception as e:
        out = {"ok": False, "error": f"config damaged: {e}", "settings": str(p), "missing": out["missing"]}
print(json.dumps(out))
PY
}

set_relay() {
  RELAY_URL="$1" python3 - <<'PY'
import json, os
from pathlib import Path
url = (os.environ.get("RELAY_URL") or "").strip()
if not url:
    print(json.dumps({"ok": False, "error": "empty relay URL"})); raise SystemExit(0)
if not (url.startswith("ws://") or url.startswith("wss://")):
    print(json.dumps({"ok": False, "error": "relay must start with ws:// or wss://"})); raise SystemExit(0)
p = Path(os.environ.get("TOTEM_CONFIG_DIR") or (Path.home() / ".config" / "Totem")) / "config.json"
p.parent.mkdir(parents=True, exist_ok=True)
d = {}
if p.is_file():
    try: d = json.loads(p.read_text())
    except Exception as e:
        print(json.dumps({"ok": False, "error": f"config damaged: {e}"})); raise SystemExit(0)
d["relay_url"] = url
tmp = p.with_suffix(".tmp")
tmp.write_text(json.dumps(d, indent=2) + "\n")
tmp.replace(p)
print(json.dumps({"ok": True, "message": "Relay saved.", "relay": url}))
PY
}

unpair_py() {
  UNPAIR_NAME="$1" python3 - <<'PY'
import json, os
from pathlib import Path
name = (os.environ.get("UNPAIR_NAME") or "").strip()
p = Path(os.environ.get("TOTEM_CONFIG_DIR") or (Path.home() / ".config" / "Totem")) / "config.json"
if not p.is_file():
    print(json.dumps({"ok": False, "error": "no Totem config yet"})); raise SystemExit(0)
d = json.loads(p.read_text())
before = list(d.get("phones") or [])
after = [ph for ph in before if (ph.get("name") or "") != name and (ph.get("id") or "") != name]
if len(after) == len(before):
    print(json.dumps({"ok": False, "error": f'no paired phone called "{name}"'})); raise SystemExit(0)
d["phones"] = after
tmp = p.with_suffix(".tmp")
tmp.write_text(json.dumps(d, indent=2) + "\n")
tmp.replace(p)
print(json.dumps({"ok": True, "message": f"Forgot {name}. Also remove this PC on the phone under Paired PCs."}))
PY
}

reset_py() {
  python3 - <<'PY'
import json, os
from pathlib import Path
p = Path(os.environ.get("TOTEM_CONFIG_DIR") or (Path.home() / ".config" / "Totem")) / "config.json"
if not p.is_file():
    print(json.dumps({"ok": True, "message": "Nothing to clear."})); raise SystemExit(0)
d = json.loads(p.read_text())
d["phones"] = []
d["account_cache"] = []
tmp = p.with_suffix(".tmp")
tmp.write_text(json.dumps(d, indent=2) + "\n")
tmp.replace(p)
print(json.dumps({"ok": True, "message": "Cleared phones on this PC. Re-pair from the Totem app, and remove this PC on the phone."}))
PY
}

cmd="${1:-status}"
shift || true

case "$cmd" in
  open)
    if desk=$(find_desktop); then exec "$desk" "$@"; fi
    printf '{"ok":false,"error":"Totem desktop app not found"}\n'; exit 1
    ;;
  config) dump_config ;;
  set-relay)
    [[ -n "${1:-}" ]] || { printf '{"ok":false,"error":"missing relay URL"}\n'; exit 1; }
    set_relay "$1"
    ;;
  unpair)
    [[ -n "${1:-}" ]] || { printf '{"ok":false,"error":"missing phone name"}\n'; exit 1; }
    if bin=$(find_totem); then
      if out=$("$bin" unpair "$1" 2>&1); then
        printf '{"ok":true,"message":%s}\n' "$(json_escape "$out")"
        exit 0
      fi
    fi
    unpair_py "$1"
    ;;
  reset)
    if bin=$(find_totem); then
      if st=$("$bin" status --json 2>/dev/null); then
        name=$(printf '%s' "$st" | python3 -c 'import json,sys
try:
 j=json.load(sys.stdin); ph=j.get("phone")
 print((ph or {}).get("name") or "")
except Exception: print("")')
        if [[ -n "$name" ]] && out=$("$bin" unpair "$name" 2>&1); then
          reset_py >/dev/null
          printf '{"ok":true,"message":%s}\n' "$(json_escape "$out")"
          exit 0
        fi
      fi
    fi
    reset_py
    ;;
  status|list|code)
    if ! bin=$(find_totem); then
      printf '{"ok":false,"error":"totem CLI not found — build with: cargo build -p totem-cli --release","missing":true}\n'
      exit 0
    fi
    if [[ "$cmd" == "status" ]]; then
      exec "$bin" status --json
    elif [[ "$cmd" == "list" ]]; then
      enrich=""
      for cand in \
        "$HOME/.config/quickshell/sea-shell/sea-totem-enrich.py" \
        "$HOME/Documents/sea-shell/quickshell/scripts/system/sea-totem-enrich.py"
      do
        [[ -f "$cand" ]] && { enrich="$cand"; break; }
      done
      if [[ -n "$enrich" ]]; then "$bin" list --json | python3 "$enrich"
      else exec "$bin" list --json
      fi
    else
      q="${1:-}"
      [[ -n "$q" ]] || { printf '{"ok":false,"error":"missing account query"}\n'; exit 1; }
      exec "$bin" code "$q" --no-copy --json
    fi
    ;;
  *)
    printf '{"ok":false,"error":"unknown command"}\n'; exit 1
    ;;
esac
