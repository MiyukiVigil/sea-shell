#!/usr/bin/env python3
"""sea-shell 9.0 — DevHub Local Git Project Launchpad & LAN Port Preview helper.

Discovers local git repositories (fast depth-2 scan of ~/Documents, ~/Projects, ~/Code, ~/dev, ~/src
plus ~/.config/sea-shell/projects.json), reports branch + dirty count, peeks `git diff --stat`,
and resolves local LAN IP so any listening dev port can open on `sea-phone` in 1 click.

Usage:
    sea-projects.py list
    sea-projects.py diff <repo_path>
    sea-projects.py lan-url <port>
"""
from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
from pathlib import Path

CFG_FILE = Path.home() / ".config/sea-shell/projects.json"
DEFAULT_ROOTS = ["Documents", "Projects", "Code", "dev", "src", "repos"]


def lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(0.3)
        s.connect(("1.1.1.1", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except OSError:
        return "127.0.0.1"


def _probe_repo(path: Path) -> dict | None:
    if not (path / ".git").exists():
        return None
    try:
        r = subprocess.run(
            ["git", "-C", str(path), "status", "--porcelain=v1", "-b"],
            capture_output=True, text=True, timeout=1.2,
        )
        if r.returncode != 0:
            return None
        lines = r.stdout.splitlines()
        branch = "HEAD"
        if lines and lines[0].startswith("## "):
            b = lines[0][3:].removeprefix("No commits yet on ")
            branch = b.split("...")[0].split(" [")[0].strip() or "HEAD"
        dirty = max(0, len(lines) - 1)
        mtime = int(path.stat().st_mtime)
        return {
            "name": path.name,
            "path": str(path),
            "branch": branch,
            "dirty": dirty,
            "mtime": mtime,
        }
    except Exception:
        return None


def discover_repos(limit: int = 10) -> list[dict]:
    home = Path.home()
    candidates: list[Path] = []
    seen: set[Path] = set()

    if CFG_FILE.is_file():
        try:
            pinned = json.loads(CFG_FILE.read_text(encoding="utf-8"))
            if isinstance(pinned, list):
                for p in pinned:
                    rp = Path(os.path.expanduser(str(p)))
                    if (rp / ".git").exists() and rp not in seen:
                        seen.add(rp)
                        candidates.append(rp)
        except Exception:
            pass

    for root_name in DEFAULT_ROOTS:
        root = home / root_name
        if not root.is_dir():
            continue
        if (root / ".git").exists() and root not in seen:
            seen.add(root)
            candidates.append(root)
        try:
            for child in root.iterdir():
                if child.name.startswith(".") or not child.is_dir():
                    continue
                if (child / ".git").exists() and child not in seen:
                    seen.add(child)
                    candidates.append(child)
        except OSError:
            continue

    repos = [info for p in candidates[:24] if (info := _probe_repo(p)) is not None]
    repos.sort(key=lambda r: (r["dirty"] > 0, r["mtime"]), reverse=True)
    return repos[:limit]


def diff_stat(repo: Path) -> dict:
    if not (repo / ".git").exists():
        return {"ok": False, "error": "Not a git repository"}
    try:
        r = subprocess.run(
            ["git", "-C", str(repo), "status", "-sb"],
            capture_output=True, text=True, timeout=1.5,
        )
        d = subprocess.run(
            ["git", "-C", str(repo), "diff", "--stat"],
            capture_output=True, text=True, timeout=1.5,
        )
        txt = (r.stdout + "\n" + d.stdout).strip()
        return {"ok": True, "path": str(repo), "text": txt or "Working tree clean"}
    except Exception as e:
        return {"ok": False, "error": str(e)}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps({"ok": True, "lan_ip": lan_ip(), "projects": discover_repos()}, ensure_ascii=False))
        return 0
    if args[0] == "diff" and len(args) >= 2:
        print(json.dumps(diff_stat(Path(args[1])), ensure_ascii=False))
        return 0
    if args[0] == "lan-url" and len(args) >= 2:
        port = int(args[1])
        print(json.dumps({"ok": True, "url": f"http://{lan_ip()}:{port}"}))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-projects.py list | diff <path> | lan-url <port>"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
