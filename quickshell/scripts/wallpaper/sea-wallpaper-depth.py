#!/usr/bin/env python3
"""sea-shell 9.0 — Opt-in Wallpaper Depth Cutout helper (Zero Mandatory ML Bloat).

Checks for a cached foreground alpha cutout (<name>.mask.png beside the wallpaper or in
$XDG_CACHE_HOME/sea-shell/depth/). If `rembg` is installed and the user explicitly triggers
`generate`, creates the cached cutout once offline so LockSurface can layer the clock
behind the wallpaper subject at zero runtime CPU cost.

Usage:
    sea-wallpaper-depth.py status <wallpaper_path>
    sea-wallpaper-depth.py generate <wallpaper_path>
"""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))) / "sea-shell" / "depth"


def mask_path_for(wall: Path) -> Path:
    sidecar = wall.with_suffix(".mask.png")
    if sidecar.is_file():
        return sidecar
    h = hashlib.sha256(str(wall.resolve()).encode("utf-8")).hexdigest()[:16]
    return CACHE_DIR / f"{wall.stem}-{h}.mask.png"


def status(wall: Path) -> dict:
    mp = mask_path_for(wall)
    return {
        "ok": True,
        "wallpaper": str(wall),
        "has_mask": mp.is_file(),
        "mask_path": str(mp) if mp.is_file() else "",
        "generator": shutil.which("rembg") or "",
    }


def generate(wall: Path) -> dict:
    if not wall.is_file():
        return {"ok": False, "error": f"Wallpaper not found: {wall}"}
    gen = shutil.which("rembg")
    if not gen:
        return {"ok": False, "error": "Optional tool `rembg` not installed — or place a <name>.mask.png beside the wallpaper"}
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    out = mask_path_for(wall)
    try:
        r = subprocess.run([gen, "i", str(wall), str(out)], capture_output=True, text=True, timeout=60)
        if r.returncode != 0 or not out.is_file():
            return {"ok": False, "error": (r.stderr or "rembg failed")[-200:]}
        return {"ok": True, "mask_path": str(out)}
    except Exception as e:
        return {"ok": False, "error": str(e)}


def main() -> int:
    args = sys.argv[1:]
    if len(args) >= 2 and args[0] == "status":
        print(json.dumps(status(Path(args[1]))))
        return 0
    if len(args) >= 2 and args[0] == "generate":
        print(json.dumps(generate(Path(args[1]))))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-wallpaper-depth.py status|generate <wallpaper>"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
