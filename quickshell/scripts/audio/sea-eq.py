#!/usr/bin/env python3
"""sea-shell — Native PipeWire 6-Band Parametric Equalizer & Tone Presets.

Creates a lightweight PipeWire `filter-chain` virtual sink (`sea-shell EQ`) using built-in
biquad filters (60 Hz, 180 Hz, 500 Hz, 1.5 kHz, 4.5 kHz, 12 kHz) and routes default audio
through it. When bypassed or Flat, stops the filter-chain cleanly (0% CPU) and restores
the hardware sink.

Usage:
    sea-eq.py get
    sea-eq.py preset <flat|bass|vocal|lofi|night|concert>
    sea-eq.py band <0..5> <db -12..12>
    sea-eq.py bypass <0|1>
"""
from __future__ import annotations

import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

HOME = Path.home()
CFG_FILE = HOME / ".config" / "sea-shell" / "eq.json"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or str(HOME / ".cache")) / "sea-shell" / "eq"
CONF_OUT = CACHE_DIR / "sea-eq.conf"
PID_FILE = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "sea-eq.pid"

FREQS = [60, 180, 500, 1500, 4500, 12000]
LABELS = ["60Hz", "180Hz", "500Hz", "1.5k", "4.5k", "12k"]
PRESETS = {
    "flat":    [0.0,  0.0,  0.0,  0.0,  0.0,  0.0],
    "bass":    [6.5,  4.0,  0.5, -1.0,  1.5,  2.5],
    "vocal":   [-2.0, 0.5,  3.0,  4.5,  2.5,  0.5],
    "lofi":    [3.5,  2.5,  1.0, -1.5, -4.5, -7.0],
    "night":   [-4.0, -1.5, 2.5,  3.0, -1.0, -3.5],
    "concert": [4.5,  2.0, -1.5,  1.5,  4.0,  5.0],
}


def read_cfg() -> dict:
    try:
        j = json.loads(CFG_FILE.read_text(encoding="utf-8"))
        b = j.get("bands")
        if not isinstance(b, list) or len(b) != 6:
            b = list(PRESETS["flat"])
        bands = [round(max(-12.0, min(12.0, float(x))), 1) for x in b]
        return {
            "enabled": bool(j.get("enabled", False)),
            "preset": str(j.get("preset") or "flat"),
            "bands": bands,
            "labels": LABELS,
        }
    except Exception:
        return {"enabled": False, "preset": "flat", "bands": list(PRESETS["flat"]), "labels": LABELS}


def write_cfg(cfg: dict) -> None:
    CFG_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = CFG_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps({
        "enabled": bool(cfg["enabled"]),
        "preset": cfg["preset"],
        "bands": cfg["bands"],
    }, indent=2), encoding="utf-8")
    os.replace(tmp, CFG_FILE)


def stop_eq() -> None:
    try:
        pid = int(PID_FILE.read_text().strip())
        if pid > 1 and Path(f"/proc/{pid}/cmdline").exists():
            if b"sea-eq.conf" in Path(f"/proc/{pid}/cmdline").read_bytes():
                os.kill(pid, signal.SIGTERM)
                time.sleep(0.15)
    except Exception:
        pass
    PID_FILE.unlink(missing_ok=True)


def write_pw_conf(bands: list[float]) -> None:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    nodes = []
    for i, (freq, gain) in enumerate(zip(FREQS, bands)):
        btype = "bq_lowshelf" if i == 0 else ("bq_highshelf" if i == 5 else "bq_peaking")
        nodes.append(f"""                {{
                    type  = builtin
                    name  = eq_band_{i + 1}
                    label = {btype}
                    control = {{ "Freq" = {float(freq):.1f} "Q" = 1.0 "Gain" = {float(gain):.1f} }}
                }}""")
    links = [
        f'                {{ output = "eq_band_{i}:Out" input = "eq_band_{i + 1}:In" }}'
        for i in range(1, 6)
    ]
    conf = f"""context.properties = {{
    log.level = 0
}}
context.spa-libs = {{
    audio.convert.* = audioconvert/libspa-audioconvert
    support.*       = support/libspa-support
}}
context.modules = [
    {{ name = libpipewire-module-rt args = {{ nice.level = -11 }} flags = [ ifexists nofail ] }}
    {{ name = libpipewire-module-protocol-native }}
    {{ name = libpipewire-module-client-node }}
    {{ name = libpipewire-module-adapter }}
    {{ name = libpipewire-module-filter-chain
        args = {{
            node.description = "sea-shell EQ"
            media.name       = "sea-shell EQ"
            filter.graph = {{
                nodes = [
{chr(10).join(nodes)}
                ]
                links = [
{chr(10).join(links)}
                ]
            }}
            audio.channels = 2
            audio.position = [ FL FR ]
            capture.props = {{
                node.name      = "sea_shell_eq_sink"
                media.class    = Audio/Sink
                priority.session = 1500
            }}
            playback.props = {{
                node.name      = "sea_shell_eq_out"
                node.passive   = true
            }}
        }}
    }}
]
"""
    CONF_OUT.write_text(conf, encoding="utf-8")


def apply_eq(cfg: dict) -> None:
    stop_eq()
    is_flat = all(abs(g) < 0.05 for g in cfg["bands"])
    if not cfg["enabled"] or is_flat:
        return
    pw = shutil.which("pipewire")
    if not pw:
        return
    write_pw_conf(cfg["bands"])
    proc = subprocess.Popen(
        [pw, "-c", str(CONF_OUT)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
    )
    PID_FILE.write_text(str(proc.pid), encoding="utf-8")


def main(argv: list[str]) -> int:
    if not argv:
        return 1
    cmd = argv[0]
    if cmd == "get":
        print(json.dumps(read_cfg()))
        return 0
    if cmd == "preset" and len(argv) >= 2:
        p = argv[1]
        if p not in PRESETS:
            return 1
        cfg = read_cfg()
        cfg["preset"] = p
        cfg["bands"] = list(PRESETS[p])
        cfg["enabled"] = p != "flat"
        write_cfg(cfg)
        apply_eq(cfg)
        print(json.dumps(cfg))
        return 0
    if cmd == "band" and len(argv) >= 3:
        idx = int(argv[1])
        db = round(max(-12.0, min(12.0, float(argv[2]))), 1)
        if not (0 <= idx < 6):
            return 1
        cfg = read_cfg()
        cfg["bands"][idx] = db
        cfg["preset"] = "custom"
        cfg["enabled"] = True
        write_cfg(cfg)
        apply_eq(cfg)
        print(json.dumps(cfg))
        return 0
    if cmd == "bypass" and len(argv) >= 2:
        cfg = read_cfg()
        cfg["enabled"] = argv[1] not in ("1", "true", "off")
        write_cfg(cfg)
        apply_eq(cfg)
        print(json.dumps(cfg))
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
