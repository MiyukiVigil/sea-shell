#!/usr/bin/env python3
"""sea-shell 9.0 — Named Coves (Workspace Names, Icons & Privacy Veil config).

Stores workspace metadata in ~/.config/sea-shell/coves.json:
  { "1": {"name": "Code", "icon": "terminal", "private": false}, ... }

Usage:
    sea-coves.py list
    sea-coves.py set <ws_id> <name> [icon] [private:0|1]
    sea-coves.py remove <ws_id>
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

CFG = Path.home() / ".config/sea-shell/coves.json"


def load() -> dict:
    try:
        j = json.loads(CFG.read_text(encoding="utf-8"))
        return j if isinstance(j, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def save(data: dict) -> None:
    CFG.parent.mkdir(parents=True, exist_ok=True)
    tmp = CFG.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    tmp.replace(CFG)


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps({"ok": True, "coves": load()}))
        return 0
    if args[0] == "set" and len(args) >= 3:
        ws = str(args[1]).strip()
        name = str(args[2]).strip()[:24]
        icon = args[3].strip() if len(args) > 3 else "layers"
        priv = (args[4].strip() in ("1", "true", "yes")) if len(args) > 4 else False
        data = load()
        data[ws] = {"name": name, "icon": icon, "private": priv}
        save(data)
        print(json.dumps({"ok": True, "ws": ws, "cove": data[ws]}))
        return 0
    if args[0] == "remove" and len(args) >= 2:
        data = load()
        data.pop(str(args[1]), None)
        save(data)
        print(json.dumps({"ok": True}))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-coves.py list | set <ws> <name> [icon] [0|1] | remove <ws>"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
