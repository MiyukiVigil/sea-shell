#!/usr/bin/env python3
"""sea-focus-reef — Deep Work / Pomodoro Reef helper.

Persists session state at ~/.config/sea-shell/focus-reef.json, raises a live Buoy pill,
toggles DND / optional Soundscape, and checks if the active window matches a distraction list.

Usage:
  sea-focus-reef.py status
  sea-focus-reef.py start <minutes> [label] [soundscape]
  sea-focus-reef.py stop
  sea-focus-reef.py check-distraction
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

CFG_DIR = Path(os.environ.get("HOME", str(Path.home()))) / ".config" / "sea-shell"
STATE = CFG_DIR / "focus-reef.json"
SCRIPTS = Path(os.environ.get("HOME", str(Path.home()))) / ".config" / "quickshell" / "sea-shell"
DEFAULT_DISTRACTIONS = ["youtube", "reddit", "twitter", "x.com", "tiktok", "instagram", "twitch", "netflix"]


def _load() -> dict:
    if STATE.is_file():
        try:
            d = json.loads(STATE.read_text(encoding="utf-8"))
            if isinstance(d, dict):
                return d
        except Exception:
            pass
    return {"active": False, "label": "Deep Work", "started": 0, "ends": 0, "minutes": 25, "distractions": DEFAULT_DISTRACTIONS}


def _save(d: dict) -> None:
    CFG_DIR.mkdir(parents=True, exist_ok=True)
    STATE.write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")


def _buoy(args: list[str]) -> None:
    sh = SCRIPTS / "sea-buoy.sh"
    if sh.is_file():
        try:
            subprocess.Popen(["sh", str(sh)] + args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass


def _soundscape(mode: str) -> None:
    py = SCRIPTS / "sea-soundscape.py"
    if py.is_file():
        try:
            subprocess.Popen(["python3", str(py), mode], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass


def _set_dnd(on: bool) -> None:
    try:
        (CFG_DIR / "dnd").write_text("1" if on else "0", encoding="utf-8")
    except Exception:
        pass


def status() -> dict:
    d = _load()
    now = time.time()
    if d.get("active") and now >= float(d.get("ends", 0)):
        d["active"] = False
        _save(d)
        _buoy(["done", "focus-reef", f"{d.get('label', 'Focus')} complete"])
        _set_dnd(False)
    rem = max(0, int(round(float(d.get("ends", 0)) - now))) if d.get("active") else 0
    total = max(1, int(d.get("minutes", 25)) * 60)
    pct = int(round(100 * (1.0 - rem / total))) if d.get("active") else 0
    return {
        "ok": True,
        "active": bool(d.get("active")),
        "label": d.get("label", "Deep Work"),
        "remaining": rem,
        "minutes": int(d.get("minutes", 25)),
        "progress": max(0, min(100, pct)),
        "sound": d.get("sound", ""),
    }


def start(minutes: int, label: str = "Deep Work", sound: str = "") -> dict:
    now = time.time()
    d = _load()
    d.update({
        "active": True,
        "label": label or "Deep Work",
        "minutes": max(1, min(180, minutes)),
        "started": now,
        "ends": now + max(1, min(180, minutes)) * 60,
        "sound": sound,
    })
    _save(d)
    _set_dnd(True)
    _buoy(["start", "focus-reef", f"{d['label']} ({d['minutes']}m)", "0"])
    if sound and sound != "off":
        _soundscape(sound)
    return status()


def stop() -> dict:
    d = _load()
    d["active"] = False
    _save(d)
    _set_dnd(False)
    _buoy(["done", "focus-reef", "Focus session ended"])
    if d.get("sound"):
        _soundscape("stop")
    return status()


def check_distraction() -> dict:
    st = status()
    if not st["active"]:
        return {"ok": True, "distracted": False}
    d = _load()
    pats = [p.lower() for p in d.get("distractions", DEFAULT_DISTRACTIONS) if p]
    try:
        r = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=1.5)
        if r.returncode == 0 and r.stdout.strip():
            w = json.loads(r.stdout)
            hay = f"{w.get('class', '')} {w.get('title', '')}".lower()
            for p in pats:
                if p in hay:
                    return {"ok": True, "distracted": True, "match": p, "title": w.get("title", "")}
    except Exception:
        pass
    return {"ok": True, "distracted": False}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "status":
        print(json.dumps(status()))
        return 0
    if args[0] == "start" and len(args) >= 2:
        mins = int(args[1]) if args[1].isdigit() else 25
        lbl = args[2] if len(args) >= 3 else "Deep Work"
        snd = args[3] if len(args) >= 4 else ""
        print(json.dumps(start(mins, lbl, snd)))
        return 0
    if args[0] == "stop":
        print(json.dumps(stop()))
        return 0
    if args[0] == "check-distraction":
        print(json.dumps(check_distraction()))
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main())
