#!/usr/bin/env python3
"""sea-game-profiles — Per-game auto profiles (Game Mode tier, fan curve, FPS cap, VRR).

Storage: ~/.config/sea-shell/game-profiles.json
Usage:
  sea-game-profiles.py list
  sea-game-profiles.py get <game_id>
  sea-game-profiles.py set <game_id> <tier> <fan> <fps_cap> [vrr]
  sea-game-profiles.py remove <game_id>
  sea-game-profiles.py apply <game_id>
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

CFG = Path(os.environ.get("HOME", str(Path.home()))) / ".config" / "sea-shell" / "game-profiles.json"
SCRIPTS = Path(os.environ.get("HOME", str(Path.home()))) / ".config" / "quickshell" / "sea-shell"


def load() -> dict:
    if CFG.is_file():
        try:
            d = json.loads(CFG.read_text(encoding="utf-8"))
            if isinstance(d, dict):
                return d
        except Exception:
            pass
    return {}


def save(data: dict) -> None:
    CFG.parent.mkdir(parents=True, exist_ok=True)
    CFG.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def apply_profile(game_id: str) -> dict:
    data = load()
    prof = data.get(game_id)
    if not prof:
        return {"ok": False, "error": "no profile"}
    tier = prof.get("tier", "standard")
    fan = prof.get("fan", "auto")
    gm_sh = SCRIPTS / "sea-gamemode.sh"
    fan_sh = SCRIPTS / "sea-fancurve.sh"
    if gm_sh.is_file() and tier in ("off", "standard", "ultra"):
        try:
            subprocess.Popen(["sh", str(gm_sh), tier], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
    if fan_sh.is_file() and fan in ("quiet", "auto", "max", "custom"):
        try:
            subprocess.Popen(["sh", str(fan_sh), fan], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
    return {"ok": True, "game_id": game_id, "profile": prof}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps({"ok": True, "profiles": load()}))
        return 0
    if args[0] == "get" and len(args) >= 2:
        p = load().get(args[1])
        print(json.dumps({"ok": True, "profile": p or {"tier": "standard", "fan": "auto", "fps_cap": 0, "vrr": True}}))
        return 0
    if args[0] == "set" and len(args) >= 5:
        gid, tier, fan = args[1], args[2], args[3]
        try:
            fps_cap = max(0, int(args[4]))
        except ValueError:
            fps_cap = 0
        vrr = (args[5].lower() in ("1", "true", "yes")) if len(args) >= 6 else True
        data = load()
        data[gid] = {"tier": tier, "fan": fan, "fps_cap": fps_cap, "vrr": vrr}
        save(data)
        print(json.dumps({"ok": True, "profile": data[gid]}))
        return 0
    if args[0] == "remove" and len(args) >= 2:
        data = load()
        data.pop(args[1], None)
        save(data)
        print(json.dumps({"ok": True}))
        return 0
    if args[0] == "apply" and len(args) >= 2:
        res = apply_profile(args[1])
        print(json.dumps(res))
        return 0 if res.get("ok") else 1
    return 2


if __name__ == "__main__":
    sys.exit(main())
