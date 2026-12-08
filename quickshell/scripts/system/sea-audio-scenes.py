#!/usr/bin/env python3
"""sea-shell 9.0 — PipeWire Per-App Audio Routing, Audio Scenes & 3-Second Pre-Call Mic Check.

Usage:
    sea-audio-scenes.py list-scenes
    sea-audio-scenes.py save-scene <name>
    sea-audio-scenes.py apply-scene <name>
    sea-audio-scenes.py delete-scene <name>
    sea-audio-scenes.py route-app <sink_input_id> <sink_name>
    sea-audio-scenes.py cycle-sink
    sea-audio-scenes.py mic-check [seconds]
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

CFG_DIR = Path.home() / ".config/sea-shell"
SCENES_FILE = CFG_DIR / "audio-scenes.json"


def _load_scenes() -> dict:
    try:
        j = json.loads(SCENES_FILE.read_text(encoding="utf-8"))
        return j if isinstance(j, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _save_scenes(data: dict) -> None:
    CFG_DIR.mkdir(parents=True, exist_ok=True)
    tmp = SCENES_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    tmp.replace(SCENES_FILE)


def _pactl_json(kind: str) -> list[dict]:
    try:
        r = subprocess.run(["pactl", "-f", "json", "list", kind], capture_output=True, text=True, timeout=2.0)
        return json.loads(r.stdout or "[]")
    except Exception:
        return []


def _default_sink() -> str:
    try:
        r = subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True, timeout=1.0)
        return r.stdout.strip()
    except Exception:
        return ""


def _default_source() -> str:
    try:
        r = subprocess.run(["pactl", "get-default-source"], capture_output=True, text=True, timeout=1.0)
        return r.stdout.strip()
    except Exception:
        return ""


def save_scene(name: str) -> dict:
    name = (name or "").strip()
    if not name:
        return {"ok": False, "error": "empty scene name"}
    sinks = {s.get("index"): s.get("name", "") for s in _pactl_json("sinks")}
    app_routes: dict[str, str] = {}
    for inp in _pactl_json("sink-inputs"):
        props = inp.get("properties") or {}
        app = props.get("application.name") or props.get("media.name") or ""
        sname = sinks.get(inp.get("sink"), "")
        if app and sname:
            app_routes[app] = sname
    scenes = _load_scenes()
    scenes[name] = {
        "default_sink": _default_sink(),
        "default_source": _default_source(),
        "routes": app_routes,
        "saved_at": int(time.time()),
    }
    _save_scenes(scenes)
    return {"ok": True, "name": name, "scene": scenes[name]}


def apply_scene(name: str) -> dict:
    scenes = _load_scenes()
    sc = scenes.get(name)
    if not sc:
        return {"ok": False, "error": f"scene not found: {name}"}
    if sc.get("default_sink"):
        subprocess.run(["pactl", "set-default-sink", sc["default_sink"]], capture_output=True, timeout=1.5)
    if sc.get("default_source"):
        subprocess.run(["pactl", "set-default-source", sc["default_source"]], capture_output=True, timeout=1.5)
    routes = sc.get("routes") or {}
    moved = 0
    for inp in _pactl_json("sink-inputs"):
        props = inp.get("properties") or {}
        app = props.get("application.name") or props.get("media.name") or ""
        target = routes.get(app)
        if target and inp.get("index") is not None:
            r = subprocess.run(["pactl", "move-sink-input", str(inp["index"]), target], capture_output=True, timeout=1.5)
            if r.returncode == 0:
                moved += 1
    return {"ok": True, "name": name, "moved": moved}


def route_app(sink_input_id: str, sink_name: str) -> dict:
    r = subprocess.run(["pactl", "move-sink-input", str(sink_input_id), str(sink_name)], capture_output=True, text=True, timeout=1.5)
    return {"ok": r.returncode == 0, "error": r.stderr.strip()}


def cycle_sink() -> dict:
    sinks = [s.get("name", "") for s in _pactl_json("sinks") if s.get("name") and not str(s.get("name")).endswith(".monitor")]
    if len(sinks) < 2:
        return {"ok": False, "error": "only one audio output"}
    cur = _default_sink()
    idx = sinks.index(cur) if cur in sinks else -1
    nxt = sinks[(idx + 1) % len(sinks)]
    subprocess.run(["pactl", "set-default-sink", nxt], capture_output=True, timeout=1.5)
    return {"ok": True, "sink": nxt}


def mic_check(seconds: float = 3.0) -> dict:
    secs = max(1.0, min(6.0, float(seconds)))
    tmp = Path("/tmp/sea-mic-check.wav")
    tmp.unlink(missing_ok=True)
    # Record 3 seconds from default PipeWire mic, then play back immediately.
    rec = subprocess.run(
        ["timeout", f"{secs:.1f}", "pw-record", "--rate", "48000", "--channels", "1", str(tmp)],
        capture_output=True, text=True, timeout=secs + 3.0,
    )
    if not tmp.exists() or tmp.stat().st_size < 1000:
        return {"ok": False, "error": "No mic audio captured (check mute or pw-record)"}
    subprocess.Popen(["pw-play", str(tmp)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {"ok": True, "seconds": secs, "bytes": tmp.stat().st_size}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list-scenes":
        sc = _load_scenes()
        print(json.dumps({"ok": True, "scenes": [{"name": k, **v} for k, v in sc.items()]}))
        return 0
    if args[0] == "save-scene" and len(args) >= 2:
        print(json.dumps(save_scene(args[1])))
        return 0
    if args[0] == "apply-scene" and len(args) >= 2:
        print(json.dumps(apply_scene(args[1])))
        return 0
    if args[0] == "delete-scene" and len(args) >= 2:
        sc = _load_scenes()
        sc.pop(args[1], None)
        _save_scenes(sc)
        print(json.dumps({"ok": True}))
        return 0
    if args[0] == "route-app" and len(args) >= 3:
        print(json.dumps(route_app(args[1], args[2])))
        return 0
    if args[0] == "cycle-sink":
        print(json.dumps(cycle_sink()))
        return 0
    if args[0] == "mic-check":
        secs = float(args[1]) if len(args) > 1 else 3.0
        print(json.dumps(mic_check(secs)))
        return 0
    print(json.dumps({"ok": False, "error": "unknown subcommand"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
