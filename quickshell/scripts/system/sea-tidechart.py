#!/usr/bin/env python3
"""sea-shell 9.0 — Tide Chart: 24-Hour Predictive Day Wave Engine.

Combines today's calendar events (~/.config/sea-shell/events.json or ICS cache) with
daylight curve and current time into a smooth 24-point tidal wave (0.15 = open deep-work
low tide, 0.85 = busy scheduled high tide) for MaterialWidget and LockSurface.

Usage:
    sea-tidechart.py snapshot
"""
from __future__ import annotations

import datetime as dt
import json
import math
import sys
from pathlib import Path

EVENTS_FILE = Path.home() / ".config/sea-shell/events.json"


def _load_today_hours() -> set[int]:
    busy: set[int] = set()
    today = dt.date.today().isoformat()
    try:
        raw = json.loads(EVENTS_FILE.read_text(encoding="utf-8"))
        items = raw if isinstance(raw, list) else raw.get("events", [])
        for ev in items:
            if str(ev.get("date") or "").startswith(today):
                t = str(ev.get("time") or "")
                if ":" in t:
                    try:
                        h = int(t.split(":")[0])
                        if 0 <= h <= 23:
                            busy.add(h)
                    except ValueError:
                        pass
    except Exception:
        pass
    return busy


def build_chart(busy_hours: set[int] | None = None, now_hour: float | None = None) -> dict:
    busy = busy_hours if busy_hours is not None else _load_today_hours()
    now = dt.datetime.now()
    cur = now_hour if now_hour is not None else (now.hour + now.minute / 60.0)
    points: list[float] = []
    for h in range(24):
        # Gentle baseline coastal swell peaking midday + strong swell on scheduled busy hours
        base = 0.22 + 0.14 * math.sin(max(0.0, (h - 6) / 14.0 * math.pi)) if 6 <= h <= 20 else 0.16
        if h in busy:
            base = 0.86
        elif (h - 1) in busy or (h + 1) in busy:
            base = max(base, 0.48)
        points.append(round(min(0.95, max(0.12, base)), 3))
    free_slots = [h for h in range(max(8, int(cur)), 22) if h not in busy]
    next_window = f"{free_slots[0]:02d}:00" if free_slots else "Clear"
    return {
        "ok": True,
        "now_hour": round(cur, 2),
        "busy_count": len(busy),
        "next_calm": next_window,
        "sunset_hour": 19.0,
        "points": points,
    }


def main() -> int:
    print(json.dumps(build_chart()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
