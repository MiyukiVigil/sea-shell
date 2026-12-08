#!/usr/bin/env python3
"""sea-shell — lightweight control helper for Wallpaper Studio.

Subcommands:
    state                                  Single-call JSON snapshot for picker startup
    fav-toggle <path>                      Toggle favourite and print updated favs JSON
    apply-target <target> <path> [--match|--no-match]
                                           Apply to both | desktop | lock | day | night | monitor:<name>
    rotate <mins>                          Set auto-rotate cadence (0 = off, else minutes)
    trash <path>                           Safely move wallpaper to user Trash via gio
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
CFG = HOME / ".config" / "sea-shell"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or str(HOME / ".cache")) / "sea-shell"
APP_CFG = CFG / "appearance.json"
FAVS_FILE = CFG / "wallfavs.json"
HIST_FILE = CACHE / "wallhistory"
WALL_FILE = CFG / "wallpaper"
HERE = Path(__file__).resolve().parent


def sibling(name: str) -> str:
    for d in (HERE, HERE.parent / "lock", HERE.parent / "theme", HERE.parent / "system"):
        cand = d / name
        if cand.is_file():
            return str(cand)
    return ""


def read_json(path: Path, default):
    try:
        with path.open(encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
    os.replace(tmp, path)


def read_favs() -> list[str]:
    raw = read_json(FAVS_FILE, [])
    if not isinstance(raw, list):
        return []
    return [str(x) for x in raw if isinstance(x, str) and x]


def list_monitors() -> list[dict]:
    try:
        out = subprocess.run(
            ["hyprctl", "monitors", "-j"],
            capture_output=True, text=True, timeout=3,
        ).stdout
        mons = json.loads(out or "[]")
        return [
            {
                "name": str(m.get("name") or ""),
                "w": int(m.get("width") or 1920),
                "h": int(m.get("height") or 1080),
                "focused": bool(m.get("focused")),
            }
            for m in mons if m.get("name")
        ]
    except Exception:
        return []


def cmd_state() -> int:
    ap = read_json(APP_CFG, {})
    if not isinstance(ap, dict):
        ap = {}
    recents: list[str] = []
    try:
        for line in HIST_FILE.read_text(encoding="utf-8").splitlines():
            t = line.strip()
            if t and t not in recents:
                recents.append(t)
    except OSError:
        pass
    active = ""
    try:
        active = WALL_FILE.read_text(encoding="utf-8").strip()
    except OSError:
        pass
    try:
        rot_mins = int(round(float(ap.get("wpRotateMins", 30))))
    except Exception:
        rot_mins = 30
    state = {
        "matchColors": bool(ap.get("matugen", True)),
        "wpDur": max(0.1, float(ap.get("wpTransitionDur", 1.0) or 1.0)),
        "wpDir": str(ap.get("wpDir") or "~/Pictures/wallpapers"),
        "rotateOn": bool(ap.get("wpRotate", False)),
        "rotateMins": rot_mins,
        "wpDay": str(ap.get("wpDay") or ""),
        "wpNight": str(ap.get("wpNight") or ""),
        "wpDayNight": bool(ap.get("wpDayNight", False)),
        "wpLockOwn": bool(ap.get("wpLockOwn", False)),
        "wpLock": str(ap.get("wpLock") or ""),
        "active": active,
        "recents": recents,
        "favs": read_favs(),
        "monitors": list_monitors(),
        "hasRembg": bool(shutil.which("rembg")),
    }
    print(json.dumps(state))
    return 0


def cmd_fav_toggle(path: str) -> int:
    favs = read_favs()
    if path in favs:
        favs = [x for x in favs if x != path]
    else:
        favs.insert(0, path)
    write_json(FAVS_FILE, favs)
    print(json.dumps({"ok": True, "favs": favs, "starred": path in favs}))
    return 0


def cmd_rotate(mins_str: str) -> int:
    try:
        mins = int(round(float(mins_str)))
    except ValueError:
        mins = 0
    ap = read_json(APP_CFG, {})
    if not isinstance(ap, dict):
        ap = {}
    if mins <= 0:
        ap["wpRotate"] = False
    else:
        ap["wpRotate"] = True
        ap["wpRotateMins"] = mins
    write_json(APP_CFG, ap)
    rot = sibling("sea-wallpaper-rotate.sh")
    if rot:
        flag = "--restart" if mins > 0 else "--stop"
        subprocess.Popen(["sh", rot, flag], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(json.dumps({"ok": True, "rotateOn": mins > 0, "rotateMins": mins if mins > 0 else ap.get("wpRotateMins", 30)}))
    return 0


def cmd_apply_target(target: str, path: str, match_flag: str) -> int:
    if not path or not os.path.isfile(path):
        print(json.dumps({"ok": False, "error": "file not found"}))
        return 1
    ap = read_json(APP_CFG, {})
    if not isinstance(ap, dict):
        ap = {}

    if target == "both":
        s = sibling("sea-wallpaper-set.sh")
        cmd = ["sh", s, path, "--quiet"]
        if match_flag in ("--match", "--no-match"):
            cmd.append(match_flag)
        subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "note": "Applied to desktop & lock screen"}))
        return 0

    if target == "desktop":
        CFG.mkdir(parents=True, exist_ok=True)
        WALL_FILE.write_text(path, encoding="utf-8")
        app_sh = sibling("sea-wallpaper-apply.sh")
        if app_sh:
            subprocess.Popen(["sh", app_sh, path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        want_match = (match_flag == "--match") or (not match_flag and bool(ap.get("matugen", True)))
        if want_match:
            mat = sibling("matugen-accent.sh")
            if mat:
                subprocess.Popen(["sh", mat, path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "note": "Applied to desktop"}))
        return 0

    if target == "lock":
        ap["wpLockOwn"] = True
        ap["wpLock"] = path
        write_json(APP_CFG, ap)
        lock_sh = sibling("sea-lockwall.sh")
        if lock_sh:
            subprocess.Popen(["sh", lock_sh, path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "note": "Pinned as lock screen wallpaper"}))
        return 0

    if target == "day":
        ap["wpDay"] = path
        if ap.get("wpNight"):
            ap["wpDayNight"] = True
        write_json(APP_CFG, ap)
        rot = sibling("sea-wallpaper-rotate.sh")
        if rot and ap.get("wpDayNight"):
            subprocess.Popen(["sh", rot, "--restart"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "note": "Set as Day wallpaper"}))
        return 0

    if target == "night":
        ap["wpNight"] = path
        if ap.get("wpDay"):
            ap["wpDayNight"] = True
        write_json(APP_CFG, ap)
        rot = sibling("sea-wallpaper-rotate.sh")
        if rot and ap.get("wpDayNight"):
            subprocess.Popen(["sh", rot, "--restart"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        print(json.dumps({"ok": True, "note": "Set as Night wallpaper"}))
        return 0

    if target.startswith("monitor:"):
        mon = target.split(":", 1)[1].strip()
        if not mon:
            print(json.dumps({"ok": False, "error": "missing monitor"}))
            return 1
        sw = shutil.which("swww") or shutil.which("awww")
        img = path
        if os.path.splitext(path)[1].lower() in (".mp4", ".webm", ".gif", ".mkv", ".mov"):
            idx = sibling("sea-wallpaper-index.py")
            if idx:
                p = subprocess.run(
                    ["python3", idx, "--fullposter", path],
                    capture_output=True, text=True, timeout=15,
                ).stdout.strip()
                if p and os.path.isfile(p):
                    img = p
        if sw:
            tr = str(ap.get("wpTransition") or "grow")
            dur = str(ap.get("wpTransitionDur") or 1)
            fps = str(ap.get("wpTransitionFps") or 60)
            subprocess.Popen(
                [sw, "img", "-o", mon, img,
                 "--transition-type", tr, "--transition-fps", fps, "--transition-duration", dur],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            print(json.dumps({"ok": True, "note": f"Applied to {mon}"}))
            return 0
        print(json.dumps({"ok": False, "error": "awww/swww not installed"}))
        return 1

    print(json.dumps({"ok": False, "error": f"unknown target: {target}"}))
    return 1


def cmd_trash(path: str) -> int:
    if not path or not os.path.isfile(path):
        print(json.dumps({"ok": False, "error": "file not found"}))
        return 1
    ap = read_json(APP_CFG, {})
    wp_dir = Path(os.path.expanduser(str((ap or {}).get("wpDir") or "~/Pictures/wallpapers"))).resolve()
    target = Path(path).resolve()
    try:
        target.relative_to(wp_dir)
    except ValueError:
        print(json.dumps({"ok": False, "error": "refused: file outside wallpaper folder"}))
        return 1
    gio = shutil.which("gio")
    if gio:
        r = subprocess.run([gio, "trash", str(target)], capture_output=True, text=True)
        if r.returncode != 0:
            print(json.dumps({"ok": False, "error": (r.stderr or "gio trash failed").strip()}))
            return 1
    else:
        trash_put = shutil.which("trash-put")
        if trash_put:
            r = subprocess.run([trash_put, str(target)], capture_output=True, text=True)
            if r.returncode != 0:
                print(json.dumps({"ok": False, "error": "trash-put failed"}))
                return 1
        else:
            print(json.dumps({"ok": False, "error": "no gio/trash-put available"}))
            return 1
    favs = [x for x in read_favs() if x != path]
    write_json(FAVS_FILE, favs)
    print(json.dumps({"ok": True, "note": f"Moved {target.name} to Trash", "favs": favs}))
    return 0


def main() -> int:
    args = sys.argv[1:]
    if not args:
        return 1
    cmd = args[0]
    if cmd == "state":
        return cmd_state()
    if cmd == "fav-toggle" and len(args) >= 2:
        return cmd_fav_toggle(args[1])
    if cmd == "rotate" and len(args) >= 2:
        return cmd_rotate(args[1])
    if cmd == "apply-target" and len(args) >= 3:
        m = args[3] if len(args) >= 4 else ""
        return cmd_apply_target(args[1], args[2], m)
    if cmd == "trash" and len(args) >= 2:
        return cmd_trash(args[1])
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
