#!/usr/bin/env python3
"""sea-snap — Hyprland Interactive Snap Zones helper.

Computes exact monitor-aware pixel geometry (respecting reserved bar/dock insets and gaps)
and snaps the currently active window into any named zone.

Usage:
  sea-snap.py zones
  sea-snap.py apply <zone_id>
"""
from __future__ import annotations

import json
import subprocess
import sys

# (id, label, icon, group, x_frac, y_frac, w_frac, h_frac)
ZONES = [
    ("left",       "Left Half",       "align_horizontal_left",   "Halves",    0.0,   0.0,   0.5,   1.0),
    ("right",      "Right Half",      "align_horizontal_right",  "Halves",    0.5,   0.0,   0.5,   1.0),
    ("top",        "Top Half",        "align_vertical_top",      "Halves",    0.0,   0.0,   1.0,   0.5),
    ("bottom",     "Bottom Half",     "align_vertical_bottom",   "Halves",    0.0,   0.5,   1.0,   0.5),
    ("left3",      "Left Third",      "view_column",             "Thirds",    0.0,   0.0,   0.333, 1.0),
    ("center3",    "Center Third",    "view_column",             "Thirds",    0.333, 0.0,   0.334, 1.0),
    ("right3",     "Right Third",     "view_column",             "Thirds",    0.667, 0.0,   0.333, 1.0),
    ("left23",     "Left Two-Thirds", "view_sidebar",            "Thirds",    0.0,   0.0,   0.667, 1.0),
    ("right23",    "Right Two-Thirds","view_sidebar",            "Thirds",    0.333, 0.0,   0.667, 1.0),
    ("tl",         "Top-Left",        "north_west",              "Quadrants", 0.0,   0.0,   0.5,   0.5),
    ("tr",         "Top-Right",       "north_east",              "Quadrants", 0.5,   0.0,   0.5,   0.5),
    ("bl",         "Bottom-Left",     "south_west",              "Quadrants", 0.0,   0.5,   0.5,   0.5),
    ("br",         "Bottom-Right",    "south_east",              "Quadrants", 0.5,   0.5,   0.5,   0.5),
    ("focus",      "Center Focus",    "center_focus_strong",     "Focus",     0.12,  0.07,  0.76,  0.86),
    ("maximize",   "Full Area",       "open_in_full",            "Focus",     0.0,   0.0,   1.0,   1.0),
]

ZONE_MAP = {z[0]: z for z in ZONES}


def _hypr_json(cmd: str):
    try:
        r = subprocess.run(["hyprctl", cmd, "-j"], capture_output=True, text=True, timeout=2)
        if r.returncode == 0 and r.stdout.strip():
            return json.loads(r.stdout)
    except Exception:
        pass
    return None


def compute_rect(zone_id: str, mon_w: int, mon_h: int, mon_x: int = 0, mon_y: int = 0,
                 reserved: list[int] | None = None, gap: int = 10) -> tuple[int, int, int, int] | None:
    z = ZONE_MAP.get(zone_id)
    if not z:
        return None
    res = reserved if reserved and len(reserved) >= 4 else [0, 0, 0, 0]
    # Hyprland reserved = [left, top, right, bottom]
    ux = mon_x + int(res[0]) + gap
    uy = mon_y + int(res[1]) + gap
    uw = max(320, mon_w - int(res[0]) - int(res[2]) - gap * 2)
    uh = max(240, mon_h - int(res[1]) - int(res[3]) - gap * 2)
    _, _, _, _, xf, yf, wf, hf = z
    x = int(round(ux + uw * xf))
    y = int(round(uy + uh * yf))
    w = int(round(uw * wf))
    h = int(round(uh * hf))
    # Inner seam gap when split
    if xf > 0.01:
        x += gap // 2
        w -= gap // 2
    if xf + wf < 0.99:
        w -= gap // 2
    if yf > 0.01:
        y += gap // 2
        h -= gap // 2
    if yf + hf < 0.99:
        h -= gap // 2
    return (x, y, max(200, w), max(160, h))


def apply_zone(zone_id: str) -> dict:
    if zone_id not in ZONE_MAP:
        return {"ok": False, "error": f"unknown zone {zone_id}"}
    mons = _hypr_json("monitors") or []
    win = _hypr_json("activewindow") or {}
    mon = None
    win_mon = win.get("monitor")
    for m in mons:
        if m.get("id") == win_mon or m.get("focused"):
            mon = m
            if m.get("id") == win_mon:
                break
    if not mon and mons:
        mon = mons[0]
    if not mon:
        return {"ok": False, "error": "no monitor"}
    scale = float(mon.get("scale") or 1.0)
    mw = int(round(int(mon.get("width", 1920)) / scale))
    mh = int(round(int(mon.get("height", 1080)) / scale))
    mx = int(mon.get("x", 0))
    my = int(mon.get("y", 0))
    rect = compute_rect(zone_id, mw, mh, mx, my, mon.get("reserved"))
    if not rect:
        return {"ok": False, "error": "bad rect"}
    x, y, w, h = rect
    is_floating = bool(win.get("floating", False))
    cmds = []
    if not is_floating:
        cmds.append("dispatch setfloating active")
    cmds.append(f"dispatch resizeactive exact {w} {h}")
    cmds.append(f"dispatch moveactive exact {x} {y}")
    try:
        subprocess.run(["hyprctl", "--batch", "; ".join(cmds)], capture_output=True, timeout=2)
    except Exception as e:
        return {"ok": False, "error": str(e)}
    return {"ok": True, "zone": zone_id, "rect": [x, y, w, h]}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "zones":
        out = [
            {"id": z[0], "label": z[1], "icon": z[2], "group": z[3], "x": z[4], "y": z[5], "w": z[6], "h": z[7]}
            for z in ZONES
        ]
        print(json.dumps({"ok": True, "zones": out}))
        return 0
    if args[0] == "apply" and len(args) >= 2:
        res = apply_zone(args[1])
        print(json.dumps(res))
        return 0 if res.get("ok") else 1
    print(json.dumps({"ok": False, "error": "usage: sea-snap.py [zones|apply <id>]"}))
    return 2


if __name__ == "__main__":
    sys.exit(main())
