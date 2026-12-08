#!/usr/bin/env python3
"""sea-snippets — Quick text snippets & smart inline conversions for Launcher.

Storage: ~/.config/sea-shell/snippets.json
Dynamic tokens: {date}, {time}, {iso}, {clip}, {user}, {host}

Usage:
  sea-snippets.py list
  sea-snippets.py expand <id_or_trigger>
  sea-snippets.py add <trigger> <label> <body...>
  sea-snippets.py remove <trigger>
  sea-snippets.py convert <expression>
"""
from __future__ import annotations

import datetime
import getpass
import json
import os
import re
import socket
import subprocess
import sys
from pathlib import Path

CFG = Path(os.environ.get("HOME", str(Path.home()))) / ".config" / "sea-shell" / "snippets.json"

DEFAULT_SNIPPETS = [
    {"trigger": "date",   "label": "Today's date (YYYY-MM-DD)", "body": "{date}"},
    {"trigger": "iso",    "label": "ISO-8601 timestamp",        "body": "{iso}"},
    {"trigger": "shrug",  "label": "Shrug kaomoji",             "body": "¯\\_(ツ)_/¯"},
    {"trigger": "check",  "label": "Checkmark",                 "body": "✓"},
    {"trigger": "arrow",  "label": "Right arrow",               "body": "→"},
    {"trigger": "quote",  "label": "Markdown code fence clip",  "body": "```\n{clip}\n```"},
]

# Approximate offline FX rates relative to USD (fast zero-network conversion)
USD_RATES = {
    "usd": 1.0, "myr": 4.45, "rm": 4.45, "sgd": 1.34, "eur": 0.92, "gbp": 0.79,
    "jpy": 154.0, "cny": 7.24, "rmb": 7.24, "aud": 1.53, "cad": 1.40,
    "krw": 1395.0, "twd": 32.5, "hkd": 7.78, "thb": 34.6, "idr": 15850.0, "inr": 84.4,
}

# Unit factors to base unit (length->m, mass->g, data->bytes, speed->m/s)
UNIT_GROUPS = {
    "length": {
        "mm": 0.001, "cm": 0.01, "m": 1.0, "km": 1000.0,
        "in": 0.0254, "inch": 0.0254, "inches": 0.0254,
        "ft": 0.3048, "feet": 0.3048, "yd": 0.9144, "mi": 1609.344, "mile": 1609.344, "miles": 1609.344,
    },
    "mass": {
        "mg": 0.001, "g": 1.0, "kg": 1000.0, "oz": 28.3495, "lb": 453.592, "lbs": 453.592,
    },
    "data": {
        "b": 1.0, "kb": 1024.0, "mb": 1024.0**2, "gb": 1024.0**3, "tb": 1024.0**4,
    },
}

TZ_OFFSETS = {
    "utc": 0, "gmt": 0, "est": -5, "edt": -4, "cst": -6, "cdt": -5,
    "mst": -7, "pst": -8, "pdt": -7, "cet": 1, "cest": 2, "ist": 5.5,
    "jst": 9, "kst": 9, "sgt": 8, "myt": 8, "hkt": 8, "aest": 10,
}

CONV_RE = re.compile(r"^\s*(-?\d+(?:\.\d+)?)\s*([a-zA-Z°]+)\s+(?:to|in)\s+([a-zA-Z°]+)\s*$", re.I)
TIME_RE = re.compile(r"^\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s+([a-zA-Z]{3,4})(?:\s+(?:to|in)\s+([a-zA-Z]{3,5}))?\s*$", re.I)


def load_snippets() -> list[dict]:
    if CFG.is_file():
        try:
            data = json.loads(CFG.read_text(encoding="utf-8"))
            if isinstance(data, list):
                return data
        except Exception:
            pass
    return list(DEFAULT_SNIPPETS)


def save_snippets(items: list[dict]) -> None:
    CFG.parent.mkdir(parents=True, exist_ok=True)
    CFG.write_text(json.dumps(items, indent=2) + "\n", encoding="utf-8")


def _clip() -> str:
    try:
        r = subprocess.run(["wl-paste", "-n"], capture_output=True, text=True, timeout=1)
        if r.returncode == 0:
            return r.stdout
    except Exception:
        pass
    return ""


def expand_body(body: str) -> str:
    now = datetime.datetime.now().astimezone()
    out = body
    out = out.replace("{date}", now.strftime("%Y-%m-%d"))
    out = out.replace("{time}", now.strftime("%H:%M"))
    out = out.replace("{iso}", now.isoformat(timespec="seconds"))
    out = out.replace("{user}", getpass.getuser())
    out = out.replace("{host}", socket.gethostname())
    if "{clip}" in out:
        out = out.replace("{clip}", _clip())
    return out


def convert_expr(expr: str) -> dict | None:
    m = CONV_RE.match(expr)
    if m:
        val = float(m.group(1))
        u1 = m.group(2).lower().lstrip("°")
        u2 = m.group(3).lower().lstrip("°")
        # Temperature
        if u1 in ("c", "f", "k") and u2 in ("c", "f", "k"):
            c = val if u1 == "c" else ((val - 32.0) * 5.0 / 9.0 if u1 == "f" else val - 273.15)
            res = c if u2 == "c" else (c * 9.0 / 5.0 + 32.0 if u2 == "f" else c + 273.15)
            return {"ok": True, "result": f"{res:.2f}".rstrip("0").rstrip(".") + f" °{u2.upper()}", "detail": f"{val:g} °{u1.upper()} → °{u2.upper()}"}
        # Currency
        if u1 in USD_RATES and u2 in USD_RATES:
            usd = val / USD_RATES[u1]
            res = usd * USD_RATES[u2]
            c2 = "MYR" if u2 == "rm" else u2.upper()
            c1 = "MYR" if u1 == "rm" else u1.upper()
            return {"ok": True, "result": f"{res:,.2f} {c2}", "detail": f"{val:g} {c1} → {c2} (approx offline rate)"}
        # Physical units
        for grp, table in UNIT_GROUPS.items():
            if u1 in table and u2 in table:
                res = val * table[u1] / table[u2]
                fmt = f"{res:,.4f}".rstrip("0").rstrip(".")
                return {"ok": True, "result": f"{fmt} {u2}", "detail": f"{val:g} {u1} → {u2} ({grp})"}

    tm = TIME_RE.match(expr)
    if tm:
        hh = int(tm.group(1))
        mm = int(tm.group(2) or 0)
        ampm = (tm.group(3) or "").lower()
        tz1 = tm.group(4).lower()
        tz2 = (tm.group(5) or "local").lower()
        if tz1 in TZ_OFFSETS and 0 <= hh <= 24 and 0 <= mm < 60:
            if ampm == "pm" and hh < 12:
                hh += 12
            elif ampm == "am" and hh == 12:
                hh = 0
            now_local = datetime.datetime.now().astimezone()
            local_off = (now_local.utcoffset() or datetime.timedelta()).total_seconds() / 3600.0
            target_off = local_off if tz2 in ("local", "here") else TZ_OFFSETS.get(tz2)
            if target_off is not None:
                total_min = int(round((hh + mm / 60.0 - TZ_OFFSETS[tz1] + target_off) * 60))
                day_shift = total_min // 1440
                rem = total_min % 1440
                out_h, out_m = rem // 60, rem % 60
                suffix = " (+1d)" if day_shift > 0 else (" (-1d)" if day_shift < 0 else "")
                tz_lbl = now_local.tzname() if tz2 in ("local", "here") else tz2.upper()
                return {"ok": True, "result": f"{out_h:02d}:{out_m:02d} {tz_lbl}{suffix}", "detail": f"{hh:02d}:{mm:02d} {tz1.upper()} → {tz_lbl}"}
    return None


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps({"ok": True, "snippets": load_snippets()}))
        return 0
    if args[0] == "expand" and len(args) >= 2:
        key = args[1].lstrip(",")
        for s in load_snippets():
            if s.get("trigger") == key:
                print(expand_body(s.get("body", "")), end="")
                return 0
        return 1
    if args[0] == "add" and len(args) >= 4:
        items = [s for s in load_snippets() if s.get("trigger") != args[1]]
        items.append({"trigger": args[1], "label": args[2], "body": " ".join(args[3:])})
        save_snippets(items)
        print(json.dumps({"ok": True}))
        return 0
    if args[0] == "remove" and len(args) >= 2:
        items = [s for s in load_snippets() if s.get("trigger") != args[1]]
        save_snippets(items)
        print(json.dumps({"ok": True}))
        return 0
    if args[0] == "convert" and len(args) >= 2:
        res = convert_expr(" ".join(args[1:]))
        print(json.dumps(res or {"ok": False}))
        return 0 if res else 1
    return 2


if __name__ == "__main__":
    sys.exit(main())
