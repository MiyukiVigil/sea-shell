#!/usr/bin/env python3
"""sea-shell 9.0 — Currents: Signal-Driven Auto-Shifting Desktop Modes.

Evaluates user-defined `when -> then` rules stored in ~/.config/sea-shell/currents.json
against signals the shell already observes (Wi-Fi SSID, Bluetooth device, AC/Battery,
active window class, or hour window) and triggers existing sea-shell subsystems
(Focus profile, Privacy Guard, Audio Scene, Soundscape, Fan mode, Theme Profile).

Usage:
    sea-currents.py list
    sea-currents.py save '<json_rules>'
    sea-currents.py evaluate '{"ssid":"eduroam","ac":false,"bt":"WH-1000XM5","app":"zoom","hour":21}'
    sea-currents.py apply-live
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

CFG_DIR = Path.home() / ".config/sea-shell"
RULES_FILE = CFG_DIR / "currents.json"
STATE_FILE = Path("/tmp/sea-currents-active.json")

DEFAULT_RULES = [
    {
        "id": "campus_privacy",
        "name": "Campus / Office Cloak",
        "enabled": False,
        "when": {"ssid_contains": "eduroam"},
        "then": {"privacy_guard": True, "fan": "quiet", "focus": "coding"},
    },
    {
        "id": "night_battery",
        "name": "Night Tide (Battery)",
        "enabled": False,
        "when": {"ac": False, "hour_after": 20},
        "then": {"night_light": True, "fan": "quiet"},
    },
    {
        "id": "meeting_shield",
        "name": "Meeting Auto-Shield",
        "enabled": True,
        "when": {"app_in": ["zoom", "teams", "obs", "discord"]},
        "then": {"privacy_guard": True, "soundscape_stop": True},
    },
]


def load_rules() -> list[dict]:
    try:
        j = json.loads(RULES_FILE.read_text(encoding="utf-8"))
        if isinstance(j, list):
            return j
    except (OSError, json.JSONDecodeError):
        pass
    return list(DEFAULT_RULES)


def save_rules(rules: list[dict]) -> dict:
    CFG_DIR.mkdir(parents=True, exist_ok=True)
    tmp = RULES_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(rules, indent=2), encoding="utf-8")
    tmp.replace(RULES_FILE)
    return {"ok": True, "count": len(rules)}


def rule_matches(rule: dict, signals: dict) -> bool:
    if not rule.get("enabled", True):
        return False
    w = rule.get("when") or {}
    if not w:
        return False
    ssid = str(signals.get("ssid") or "").lower()
    bt = str(signals.get("bt") or "").lower()
    app = str(signals.get("app") or "").lower()
    ac = signals.get("ac")
    hour = int(signals.get("hour", time.localtime().tm_hour))

    if "ssid_contains" in w and w["ssid_contains"].lower() not in ssid:
        return False
    if "bt_contains" in w and w["bt_contains"].lower() not in bt:
        return False
    if "ac" in w and ac is not None and bool(ac) != bool(w["ac"]):
        return False
    if "hour_after" in w and hour < int(w["hour_after"]):
        return False
    if "hour_before" in w and hour >= int(w["hour_before"]):
        return False
    if "app_in" in w:
        apps = [a.lower() for a in (w["app_in"] or [])]
        if not any(a in app for a in apps):
            return False
    return True


def evaluate(signals: dict, rules: list[dict] | None = None) -> dict:
    rules = rules if rules is not None else load_rules()
    matched = [r for r in rules if rule_matches(r, signals)]
    merged_actions: dict = {}
    for r in matched:
        merged_actions.update(r.get("then") or {})
    return {
        "ok": True,
        "active": [r.get("name") or r.get("id") for r in matched],
        "ids": [r.get("id") for r in matched],
        "actions": merged_actions,
    }


def apply_actions(actions: dict) -> list[str]:
    applied: list[str] = []
    qs_dir = Path.home() / ".config/quickshell/sea-shell"
    if actions.get("privacy_guard") is True:
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "privacy", "on"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        applied.append("privacy_guard")
    if actions.get("soundscape_stop") is True:
        subprocess.Popen(["python3", str(qs_dir / "sea-soundscape.py"), "stop"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        applied.append("soundscape_stop")
    if actions.get("audio_scene"):
        subprocess.Popen(["python3", str(qs_dir / "sea-audio-scenes.py"), "apply-scene", str(actions["audio_scene"])], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        applied.append(f"audio_scene:{actions['audio_scene']}")
    if actions.get("fan"):
        subprocess.Popen(["sh", str(qs_dir / "sea-fancurve.sh"), str(actions["fan"])], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        applied.append(f"fan:{actions['fan']}")
    if actions.get("focus"):
        subprocess.Popen(["python3", str(qs_dir / "sea-focus.py"), "apply", str(actions["focus"])], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        applied.append(f"focus:{actions['focus']}")
    return applied


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps({"ok": True, "rules": load_rules()}))
        return 0
    if args[0] == "save" and len(args) >= 2:
        rules = json.loads(args[1])
        print(json.dumps(save_rules(rules)))
        return 0
    if args[0] == "evaluate":
        sigs = json.loads(args[1]) if len(args) > 1 else {}
        res = evaluate(sigs)
        if "--apply" in args:
            res["applied"] = apply_actions(res["actions"])
            STATE_FILE.write_text(json.dumps(res), encoding="utf-8")
        print(json.dumps(res))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-currents.py list | save <json> | evaluate <signals_json> [--apply]"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
