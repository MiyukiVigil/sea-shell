#!/usr/bin/env python3
"""sea-shell — Atmosphere Shader Studio & DDC/CI Hardware Monitor Control.

Manages Hyprland screen shaders (zero external deps, writes compact GLSL ES 3.00
fragment shaders to ~/.cache/sea-shell/shaders/) and optional per-monitor DDC/CI
hardware brightness & contrast via `ddcutil`.

Usage:
    sea-atmosphere.py status
    sea-atmosphere.py set <off|sunset|paper|tide|colorblind|crt>
    sea-atmosphere.py ddc-list
    sea-atmosphere.py ddc-set <bus> <brightness 0..100> [contrast 0..100]
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

CFG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "sea-shell"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "sea-shell"
SHADER_DIR = CACHE_DIR / "shaders"
STATE_FILE = CFG_DIR / "atmosphere.json"

SHADERS: dict[str, str] = {
    "sunset": """#version 300 es
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;
void main() {
    vec4 c = texture(tex, v_texcoord);
    c.r = min(1.0, c.r * 1.04);
    c.g *= 0.90;
    c.b *= 0.72;
    fragColor = c;
}
""",
    "tide": """#version 300 es
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;
void main() {
    vec4 c = texture(tex, v_texcoord);
    // Gentle late-evening sea-mist warmth with preserved cyan legibility
    c.r *= 1.00;
    c.g *= 0.94;
    c.b *= 0.84;
    fragColor = c;
}
""",
    "paper": """#version 300 es
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;
void main() {
    vec4 c = texture(tex, v_texcoord);
    float l = dot(c.rgb, vec3(0.299, 0.587, 0.114));
    vec3 warm = vec3(l * 0.96 + 0.03, l * 0.94 + 0.025, l * 0.87 + 0.015);
    fragColor = vec4(mix(c.rgb, warm, 0.88), c.a);
}
""",
    "colorblind": """#version 300 es
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;
void main() {
    vec4 c = texture(tex, v_texcoord);
    // Daltonization assist for deuteranopia (red-green separation)
    float r = c.r, g = c.g, b = c.b;
    vec3 sim = vec3(0.625 * r + 0.375 * g, 0.70 * r + 0.30 * g, 0.30 * g + 0.70 * b);
    vec3 err = c.rgb - sim;
    vec3 corr = vec3(0.0, err.r * 0.7 + err.g * 0.7, err.r * 0.7 + err.b * 0.7);
    fragColor = vec4(clamp(c.rgb + corr, 0.0, 1.0), c.a);
}
""",
    "crt": """#version 300 es
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;
void main() {
    vec2 uv = v_texcoord;
    vec4 c = texture(tex, uv);
    float scan = 0.93 + 0.07 * sin(uv.y * 1080.0 * 3.14159);
    vec2 d = uv - 0.5;
    float vig = clamp(1.0 - dot(d, d) * 0.45, 0.78, 1.0);
    fragColor = vec4(c.rgb * scan * vig, c.a);
}
""",
}

PRESETS = ["off", "sunset", "tide", "paper", "colorblind", "crt"]


def _read_state() -> dict:
    try:
        data = json.loads(STATE_FILE.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            return data
    except (OSError, json.JSONDecodeError):
        pass
    return {"preset": "off"}


def _write_state(preset: str) -> None:
    try:
        CFG_DIR.mkdir(parents=True, exist_ok=True)
        STATE_FILE.write_text(json.dumps({"preset": preset}), encoding="utf-8")
    except OSError:
        pass


def _hypr_shader(path: str) -> tuple[bool, str]:
    if not shutil.which("hyprctl"):
        return False, "hyprctl not found"
    try:
        r = subprocess.run(
            ["hyprctl", "keyword", "decoration:screen_shader", path],
            capture_output=True, text=True, timeout=4,
        )
        return r.returncode == 0, (r.stdout or r.stderr).strip()
    except (subprocess.SubprocessError, OSError) as exc:
        return False, str(exc)


def set_preset(preset: str) -> dict:
    p = (preset or "off").strip().lower()
    if p not in PRESETS:
        return {"ok": False, "error": f"unknown preset: {p}", "preset": _read_state().get("preset", "off")}
    if p == "off":
        ok, msg = _hypr_shader("[[EMPTY]]")
        _write_state("off")
        return {"ok": ok, "preset": "off", "note": msg}
    SHADER_DIR.mkdir(parents=True, exist_ok=True)
    sf = SHADER_DIR / f"{p}.glsl"
    sf.write_text(SHADERS[p], encoding="utf-8")
    ok, msg = _hypr_shader(str(sf))
    if ok:
        _write_state(p)
    return {"ok": ok, "preset": p if ok else _read_state().get("preset", "off"), "shader": str(sf), "note": msg}


def ddc_list() -> dict:
    if not shutil.which("ddcutil"):
        return {"ok": True, "available": False, "reason": "Install ddcutil for external monitor hardware brightness", "displays": []}
    try:
        r = subprocess.run(["ddcutil", "detect", "--brief"], capture_output=True, text=True, timeout=6)
    except (subprocess.SubprocessError, OSError) as exc:
        return {"ok": False, "available": True, "reason": str(exc), "displays": []}
    displays: list[dict] = []
    cur: dict | None = None
    for raw in (r.stdout or "").splitlines():
        line = raw.strip()
        if line.startswith("Display "):
            if cur and cur.get("bus"):
                displays.append(cur)
            cur = {"bus": "", "name": line, "brightness": -1, "contrast": -1}
        elif cur is not None:
            m = re.search(r"/dev/i2c-(\d+)", line)
            if m:
                cur["bus"] = m.group(1)
            elif line.startswith("Monitor:"):
                parts = [p.strip() for p in line.split(":", 1)[1].split(":") if p.strip()]
                if parts:
                    cur["name"] = parts[1] if len(parts) > 1 else parts[0]
    if cur and cur.get("bus"):
        displays.append(cur)

    for d in displays:
        for code, key in (("10", "brightness"), ("12", "contrast")):
            try:
                vr = subprocess.run(
                    ["ddcutil", "--bus", d["bus"], "getvcp", code, "--terse"],
                    capture_output=True, text=True, timeout=4,
                )
                # VCP 10 C 65 100
                parts = (vr.stdout or "").strip().split()
                if len(parts) >= 4 and parts[0] == "VCP":
                    cur_v = int(parts[3])
                    max_v = int(parts[4]) if len(parts) >= 5 else 100
                    d[key] = round(cur_v * 100 / max(1, max_v))
            except (subprocess.SubprocessError, ValueError, OSError):
                pass
    return {"ok": True, "available": True, "displays": displays}


def ddc_set(bus: str, brightness: int | None = None, contrast: int | None = None) -> dict:
    if not shutil.which("ddcutil"):
        return {"ok": False, "error": "ddcutil not installed"}
    if not re.fullmatch(r"\d+", str(bus)):
        return {"ok": False, "error": "invalid bus"}
    ok = True
    if brightness is not None:
        v = max(0, min(100, int(brightness)))
        r = subprocess.run(["ddcutil", "--bus", str(bus), "setvcp", "10", str(v)], capture_output=True, timeout=5)
        ok = ok and (r.returncode == 0)
    if contrast is not None:
        v = max(0, min(100, int(contrast)))
        r = subprocess.run(["ddcutil", "--bus", str(bus), "setvcp", "12", str(v)], capture_output=True, timeout=5)
        ok = ok and (r.returncode == 0)
    return {"ok": ok, "bus": str(bus), "brightness": brightness, "contrast": contrast}


def main(argv: list[str]) -> int:
    cmd = argv[0] if argv else "status"
    if cmd == "status":
        st = _read_state()
        print(json.dumps({"ok": True, "preset": st.get("preset", "off"), "presets": PRESETS}))
        return 0
    if cmd == "set" and len(argv) >= 2:
        print(json.dumps(set_preset(argv[1])))
        return 0
    if cmd == "ddc-list":
        print(json.dumps(ddc_list()))
        return 0
    if cmd == "ddc-set" and len(argv) >= 3:
        b = int(argv[2]) if argv[2] != "-" else None
        c = int(argv[3]) if len(argv) >= 4 and argv[3] != "-" else None
        print(json.dumps(ddc_set(argv[1], b, c)))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-atmosphere.py status|set|ddc-list|ddc-set"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
