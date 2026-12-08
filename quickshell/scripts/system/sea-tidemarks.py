#!/usr/bin/env python3
"""sea-shell 9.0 — Tide Marks: Zero-Pixel Local Activity Breadcrumb Timeline.

Records tiny structured JSONL breadcrumbs (workspace switches, focused app spans,
saved notes, screenshots, git commits) into ~/.local/share/sea-shell/tidemarks.jsonl.
Zero screenshots, zero keylogging, bounded to the last 7 days (~a few KB).

Usage:
    sea-tidemarks.py record <kind> <app> <title> [workspace] [address]
    sea-tidemarks.py snapshot-active      (reads Hyprland activewindow & records if changed)
    sea-tidemarks.py timeline [--hours N] -> JSON { ok, spans: [...], events: [...] }
    sea-tidemarks.py clear
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

DATA_DIR = Path(os.environ.get("XDG_DATA_HOME", str(Path.home() / ".local/share"))) / "sea-shell"
LOG_FILE = DATA_DIR / "tidemarks.jsonl"
MAX_AGE_SECS = 7 * 86400


def _append(entry: dict) -> None:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    with LOG_FILE.open("a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")


def _read_all() -> list[dict]:
    if not LOG_FILE.exists():
        return []
    out: list[dict] = []
    cutoff = time.time() - MAX_AGE_SECS
    try:
        for line in LOG_FILE.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            try:
                j = json.loads(line)
                if float(j.get("ts", 0)) >= cutoff:
                    out.append(j)
            except json.JSONDecodeError:
                continue
    except OSError:
        return []
    return out


def record(kind: str, app: str, title: str, workspace: str = "", address: str = "") -> dict:
    existing = _read_all()
    now = int(time.time())
    # Deduplicate consecutive identical focus ticks within 5 minutes
    if existing:
        last = existing[-1]
        if (
            last.get("kind") == kind
            and last.get("app") == app
            and last.get("title") == title
            and (now - int(last.get("ts", 0))) < 300
        ):
            return {"ok": True, "deduped": True}
    entry = {
        "ts": now,
        "kind": kind,
        "app": (app or "")[:64],
        "title": (title or "")[:120],
        "ws": str(workspace or ""),
        "addr": str(address or ""),
    }
    _append(entry)
    return {"ok": True, "entry": entry}


def snapshot_active() -> dict:
    try:
        r = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=1.0)
        if r.returncode != 0 or not r.stdout.strip():
            return {"ok": False}
        j = json.loads(r.stdout)
        cls = j.get("class") or j.get("initialClass") or ""
        title = j.get("title") or ""
        ws = (j.get("workspace") or {}).get("name", "")
        addr = j.get("address") or ""
        if not cls and not title:
            return {"ok": False}
        return record("focus", cls, title, str(ws), str(addr))
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return {"ok": False}


def timeline(hours: int = 12) -> dict:
    now = time.time()
    cutoff = now - max(1, hours) * 3600
    items = [e for e in _read_all() if float(e.get("ts", 0)) >= cutoff]
    items.sort(key=lambda e: e.get("ts", 0), reverse=True)

    # Group by hour bucket for compact scrubbing
    buckets: dict[str, list[dict]] = {}
    for e in items[:160]:
        t = time.localtime(e["ts"])
        hk = time.strftime("%H:00", t)
        e_copy = dict(e)
        e_copy["clock"] = time.strftime("%H:%M", t)
        buckets.setdefault(hk, []).append(e_copy)

    groups = [{"hour": h, "items": lst} for h, lst in buckets.items()]
    return {"ok": True, "count": len(items), "groups": groups, "recent": items[:40]}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "timeline":
        hours = 12
        if "--hours" in args:
            try:
                hours = int(args[args.index("--hours") + 1])
            except (ValueError, IndexError):
                pass
        print(json.dumps(timeline(hours), ensure_ascii=False))
        return 0
    if args[0] == "snapshot-active":
        print(json.dumps(snapshot_active(), ensure_ascii=False))
        return 0
    if args[0] == "record" and len(args) >= 4:
        ws = args[4] if len(args) > 4 else ""
        addr = args[5] if len(args) > 5 else ""
        print(json.dumps(record(args[1], args[2], args[3], ws, addr), ensure_ascii=False))
        return 0
    if args[0] == "clear":
        try:
            LOG_FILE.unlink(missing_ok=True)
        except OSError:
            pass
        print(json.dumps({"ok": True}))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-tidemarks.py timeline|snapshot-active|record|clear"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
