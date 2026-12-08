#!/usr/bin/env python3
"""sea-shell 9.0 — `sea-ext` Lightweight Declarative Extension SDK.

Discovers, validates, enables/disables, scaffolds, and runs user extensions stored under
~/.config/sea-shell/extensions/<id>/manifest.json.

Manifest schema:
  {
    "id": "my-pill",
    "name": "My Bar Pill",
    "version": "1.0.0",
    "kind": "bar-pill" | "launcher" | "lens",
    "description": "Short summary",
    "icon": "extension",
    "command": ["sh", "run.sh"],
    "interval": 30,
    "enabled": true
  }

Usage:
    sea-ext.py list
    sea-ext.py enable <id> | disable <id>
    sea-ext.py run <id> [arg]
    sea-ext.py scaffold <id> [bar-pill|launcher|lens]
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

EXT_ROOT = Path(os.environ.get("SEA_EXT_DIR", str(Path.home() / ".config/sea-shell/extensions")))
VALID_KINDS = {"bar-pill", "launcher", "lens"}


def _validate_manifest(data: dict, folder_id: str) -> tuple[bool, str]:
    if not isinstance(data, dict):
        return False, "manifest is not a JSON object"
    kind = str(data.get("kind") or "")
    if kind not in VALID_KINDS:
        return False, f"invalid kind '{kind}' (expected one of {sorted(VALID_KINDS)})"
    cmd = data.get("command")
    if not isinstance(cmd, list) or not cmd or not all(isinstance(x, str) and x for x in cmd):
        return False, "command must be a non-empty list of strings"
    return True, ""


def list_extensions() -> list[dict]:
    if not EXT_ROOT.is_dir():
        return []
    out: list[dict] = []
    for child in sorted(EXT_ROOT.iterdir()):
        if not child.is_dir():
            continue
        mf = child / "manifest.json"
        if not mf.is_file():
            continue
        try:
            raw = json.loads(mf.read_text(encoding="utf-8"))
        except Exception as e:
            out.append({"id": child.name, "name": child.name, "valid": False, "error": str(e), "enabled": False})
            continue
        ok, err = _validate_manifest(raw, child.name)
        out.append({
            "id": str(raw.get("id") or child.name),
            "dir": str(child),
            "name": str(raw.get("name") or child.name),
            "version": str(raw.get("version") or "0.1.0"),
            "kind": str(raw.get("kind") or ""),
            "description": str(raw.get("description") or ""),
            "icon": str(raw.get("icon") or "extension"),
            "interval": int(raw.get("interval") or 30),
            "enabled": bool(raw.get("enabled", True)) and ok,
            "valid": ok,
            "error": err,
        })
    return out


def set_enabled(ext_id: str, enabled: bool) -> dict:
    mf = EXT_ROOT / ext_id / "manifest.json"
    if not mf.is_file():
        return {"ok": False, "error": f"extension not found: {ext_id}"}
    data = json.loads(mf.read_text(encoding="utf-8"))
    data["enabled"] = bool(enabled)
    tmp = mf.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    tmp.replace(mf)
    return {"ok": True, "id": ext_id, "enabled": bool(enabled)}


def run_extension(ext_id: str, extra_arg: str = "") -> dict:
    ext_dir = EXT_ROOT / ext_id
    mf = ext_dir / "manifest.json"
    if not mf.is_file():
        return {"ok": False, "error": f"extension not found: {ext_id}"}
    data = json.loads(mf.read_text(encoding="utf-8"))
    ok, err = _validate_manifest(data, ext_id)
    if not ok:
        return {"ok": False, "error": err}
    if not data.get("enabled", True):
        return {"ok": False, "error": "extension is disabled"}
    cmd = list(data["command"])
    if extra_arg:
        cmd.append(extra_arg)
    try:
        r = subprocess.run(cmd, cwd=str(ext_dir), capture_output=True, text=True, timeout=5.0)
        stdout = (r.stdout or "").strip()
        try:
            parsed = json.loads(stdout)
        except json.JSONDecodeError:
            parsed = {"text": stdout}
        return {"ok": r.returncode == 0, "id": ext_id, "output": parsed, "stderr": (r.stderr or "").strip()[:200]}
    except Exception as e:
        return {"ok": False, "id": ext_id, "error": str(e)}


def scaffold(ext_id: str, kind: str = "bar-pill") -> dict:
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]{1,31}", ext_id):
        return {"ok": False, "error": "id must be 2-32 lowercase alphanumeric/hyphen/underscore chars"}
    if kind not in VALID_KINDS:
        return {"ok": False, "error": f"invalid kind: {kind}"}
    d = EXT_ROOT / ext_id
    d.mkdir(parents=True, exist_ok=True)
    manifest = {
        "id": ext_id,
        "name": ext_id.replace("-", " ").title(),
        "version": "0.1.0",
        "kind": kind,
        "description": f"Custom sea-shell {kind} extension",
        "icon": "extension",
        "command": ["sh", "run.sh"],
        "interval": 30,
        "enabled": True,
    }
    (d / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    script = d / "run.sh"
    script.write_text("#!/bin/sh\nprintf '{\"text\":\"Ready\",\"tone\":\"accent\"}\\n'\n", encoding="utf-8")
    script.chmod(0o755)
    return {"ok": True, "dir": str(d), "manifest": str(d / "manifest.json")}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps({"ok": True, "root": str(EXT_ROOT), "extensions": list_extensions()}, ensure_ascii=False))
        return 0
    if args[0] in ("enable", "disable") and len(args) >= 2:
        print(json.dumps(set_enabled(args[1], args[0] == "enable")))
        return 0
    if args[0] == "run" and len(args) >= 2:
        arg = args[2] if len(args) > 2 else ""
        print(json.dumps(run_extension(args[1], arg), ensure_ascii=False))
        return 0
    if args[0] == "scaffold" and len(args) >= 2:
        kind = args[2] if len(args) > 2 else "bar-pill"
        print(json.dumps(scaffold(args[1], kind)))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-ext.py list | enable|disable <id> | run <id> [arg] | scaffold <id> [kind]"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
