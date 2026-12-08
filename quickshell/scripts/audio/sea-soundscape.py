#!/usr/bin/env python3
"""sea-shell — Layerable Offline Ambient Coastal Soundscape Mixer.

Synthesizes 6 tiny seamless procedural loops (waves, rain, thunder, fire, brown, reef)
once into ~/.cache/sea-shell/soundscapes/, then blends all active channels in real time
into a single `pw-play` stream with smooth volume ramping. Exits completely (0 MB) when off.

Usage:
    sea-soundscape.py get
    sea-soundscape.py set-channel <name> <0..1>
    sea-soundscape.py preset <rainy_study|midnight_reef|cozy_hearth|deep_focus|off>
    sea-soundscape.py toggle
    sea-soundscape.py stop
    sea-soundscape.py _daemon
"""
from __future__ import annotations

import array
import json
import math
import os
import random
import shutil
import signal
import subprocess
import sys
import time
import wave
from pathlib import Path

SR = 22050
LOOP_SEC = 4
LOOP_N = SR * LOOP_SEC
CHANNELS = ("waves", "rain", "thunder", "fire", "brown", "reef")
HOME = Path.home()
CFG_FILE = HOME / ".config" / "sea-shell" / "soundscapes.json"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or str(HOME / ".cache")) / "sea-shell" / "soundscapes"
PID_FILE = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "sea-soundscape.pid"

PRESETS = {
    "rainy_study":   {"waves": 0.15, "rain": 0.65, "thunder": 0.25, "fire": 0.20, "brown": 0.10, "reef": 0.0},
    "midnight_reef": {"waves": 0.60, "rain": 0.10, "thunder": 0.0,  "fire": 0.0,  "brown": 0.15, "reef": 0.55},
    "cozy_hearth":   {"waves": 0.0,  "rain": 0.35, "thunder": 0.15, "fire": 0.72, "brown": 0.15, "reef": 0.0},
    "deep_focus":    {"waves": 0.25, "rain": 0.20, "thunder": 0.0,  "fire": 0.0,  "brown": 0.65, "reef": 0.20},
    "off":           {c: 0.0 for c in CHANNELS},
}


def default_cfg() -> dict:
    return {"playing": False, "master": 0.7, "channels": {c: 0.0 for c in CHANNELS}, "preset": ""}


def read_cfg() -> dict:
    try:
        j = json.loads(CFG_FILE.read_text(encoding="utf-8"))
        ch = {c: max(0.0, min(1.0, float((j.get("channels") or {}).get(c, 0.0)))) for c in CHANNELS}
        return {
            "playing": bool(j.get("playing", False)),
            "master": max(0.0, min(1.0, float(j.get("master", 0.7)))),
            "channels": ch,
            "preset": str(j.get("preset") or ""),
        }
    except Exception:
        return default_cfg()


def write_cfg(cfg: dict) -> None:
    CFG_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = CFG_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    os.replace(tmp, CFG_FILE)


def daemon_alive() -> int:
    try:
        pid = int(PID_FILE.read_text().strip())
        if pid > 1 and Path(f"/proc/{pid}/cmdline").exists():
            cmd = Path(f"/proc/{pid}/cmdline").read_bytes()
            if b"sea-soundscape" in cmd:
                return pid
    except Exception:
        pass
    return 0


def stop_daemon() -> None:
    pid = daemon_alive()
    if pid:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    try:
        PID_FILE.unlink(missing_ok=True)
    except OSError:
        pass


def ensure_daemon(cfg: dict) -> None:
    any_on = cfg["playing"] and cfg["master"] > 0.01 and any(v > 0.01 for v in cfg["channels"].values())
    if not any_on:
        stop_daemon()
        return
    if daemon_alive():
        return
    subprocess.Popen(
        [sys.executable, str(Path(__file__).resolve()), "_daemon"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
    )


def gen_loop(name: str) -> array.array:
    """Generate a seamless LOOP_SEC-second int16 mono PCM loop."""
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    p = CACHE_DIR / f"{name}.wav"
    if p.is_file() and p.stat().st_size > 44:
        with wave.open(str(p), "rb") as wf:
            raw = wf.readframes(wf.getnframes())
            a = array.array("h")
            a.frombytes(raw)
            if len(a) == LOOP_N:
                return a

    rng = random.Random(hash(("sea-scape", name)) & 0xFFFFFFFF)
    buf = [0.0] * LOOP_N
    if name == "waves":
        lp = 0.0
        for i in range(LOOP_N):
            lp = lp * 0.90 + rng.uniform(-1.0, 1.0) * 0.10
            env = 0.35 + 0.65 * (0.5 - 0.5 * math.cos(2.0 * math.pi * i / LOOP_N)) ** 1.4
            buf[i] = lp * env * 1.9
    elif name == "rain":
        hp = 0.0
        prev = 0.0
        for i in range(LOOP_N):
            w = rng.uniform(-1.0, 1.0)
            hp = 0.55 * (hp + w - prev)
            prev = w
            drop = 0.45 if rng.random() < 0.0018 else 0.0
            buf[i] = hp * 0.32 + drop
    elif name == "thunder":
        lp1 = lp2 = 0.0
        for i in range(LOOP_N):
            w = rng.uniform(-1.0, 1.0)
            lp1 = lp1 * 0.985 + w * 0.015
            lp2 = lp2 * 0.97 + lp1 * 0.03
            swell = 0.3 + 0.7 * (0.5 + 0.5 * math.sin(2.0 * math.pi * i / LOOP_N - 0.8)) ** 2
            buf[i] = lp2 * 8.5 * swell
    elif name == "fire":
        lp = 0.0
        crackle = 0.0
        for i in range(LOOP_N):
            w = rng.uniform(-1.0, 1.0)
            lp = lp * 0.96 + w * 0.04
            if rng.random() < 0.0022:
                crackle = rng.uniform(0.35, 0.85) * (1 if rng.random() > 0.5 else -1)
            crackle *= 0.86
            buf[i] = lp * 2.2 + crackle * 0.55
    elif name == "brown":
        b = 0.0
        for i in range(LOOP_N):
            b = (b + rng.uniform(-0.08, 0.08)) * 0.988
            buf[i] = b * 2.0
    elif name == "reef":
        # Warm submerged harmonic chord (C3 + G3 + D4) with gentle tide swell
        freqs = (130.81, 196.00, 293.66)
        lp = 0.0
        for i in range(LOOP_N):
            t = i / SR
            swell = 0.55 + 0.45 * math.sin(2.0 * math.pi * i / LOOP_N)
            chord = sum(math.sin(2.0 * math.pi * f * t) for f in freqs) / 3.0
            lp = lp * 0.96 + rng.uniform(-1.0, 1.0) * 0.04
            buf[i] = (chord * 0.38 + lp * 0.9) * swell

    # Crossfade the last 2048 samples into the start for seamless zero-click looping
    xf = 2048
    for i in range(xf):
        a = i / xf
        buf[i] = buf[i] * a + buf[LOOP_N - xf + i] * (1.0 - a)

    out = array.array("h", (max(-32000, min(32000, int(v * 24000))) for v in buf))
    tmp = p.with_suffix(".wav.tmp")
    with wave.open(str(tmp), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(out.tobytes())
    os.replace(tmp, p)
    return out


def run_daemon() -> int:
    PID_FILE.write_text(str(os.getpid()), encoding="utf-8")
    pw = shutil.which("pw-play")
    if not pw:
        return 1
    running = True

    def on_term(_sig, _frm):
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, on_term)
    signal.signal(signal.SIGINT, on_term)

    loops = {c: gen_loop(c) for c in CHANNELS}
    proc = subprocess.Popen(
        [pw, "--raw", "--rate", str(SR), "--channels", "1", "--format", "s16",
         "--media-role", "Music", "-"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    chunk = SR // 5  # 200ms slices for fast live slider response
    pos = 0
    cur_gains = {c: 0.0 for c in CHANNELS}

    try:
        while running and proc.poll() is None:
            cfg = read_cfg()
            if not cfg["playing"] or cfg["master"] <= 0.01 or not any(v > 0.01 for v in cfg["channels"].values()):
                break
            m = cfg["master"]
            # Smoothly blend each channel towards target gain
            active = []
            for c in CHANNELS:
                tgt = cfg["channels"][c] * m * 0.42
                cur_gains[c] = cur_gains[c] * 0.4 + tgt * 0.6
                if cur_gains[c] > 0.002:
                    active.append((loops[c], cur_gains[c]))
            out = array.array("h", [0] * chunk)
            for i in range(chunk):
                idx = (pos + i) % LOOP_N
                acc = 0.0
                for lp, g in active:
                    acc += lp[idx] * g
                if acc > 32000:
                    acc = 32000
                elif acc < -32000:
                    acc = -32000
                out[i] = int(acc)
            pos = (pos + chunk) % LOOP_N
            try:
                assert proc.stdin is not None
                proc.stdin.write(out.tobytes())
                proc.stdin.flush()
            except BrokenPipeError:
                break
    finally:
        try:
            if proc.stdin:
                proc.stdin.close()
            proc.terminate()
        except Exception:
            pass
        PID_FILE.unlink(missing_ok=True)
    return 0


def _quick_mode(cfg: dict) -> str:
    """Return a short mode label (surf/rain/brown/preset) for AudioDrop status."""
    preset = str(cfg.get("preset") or "")
    if preset in ("surf", "rain", "brown"):
        return preset
    ch = cfg.get("channels") or {}
    best = max(CHANNELS, key=lambda c: float(ch.get(c, 0.0)), default="")
    if best and float(ch.get(best, 0.0)) > 0.01:
        return "surf" if best == "waves" else best
    return preset


def _apply_quick_mode(cfg: dict, mode: str, vol: float | None = None) -> dict:
    alias = {"surf": "waves", "ocean": "waves", "waves": "waves", "rain": "rain",
             "brown": "brown", "thunder": "thunder", "fire": "fire", "reef": "reef"}
    ch_name = alias.get(mode)
    if ch_name:
        cfg["channels"] = {c: (0.85 if c == ch_name else 0.0) for c in CHANNELS}
        cfg["preset"] = mode
    elif mode in PRESETS:
        cfg["channels"] = dict(PRESETS[mode])
        cfg["preset"] = "" if mode == "off" else mode
    else:
        cfg["channels"] = {c: (0.85 if c == "waves" else 0.0) for c in CHANNELS}
        cfg["preset"] = "surf"
    if vol is not None:
        cfg["master"] = max(0.05, min(1.0, vol))
    cfg["playing"] = cfg["preset"] != ""
    return cfg


def main(argv: list[str]) -> int:
    if not argv:
        return 1
    cmd = argv[0]
    if cmd == "_daemon":
        return run_daemon()
    if cmd == "get":
        cfg = read_cfg()
        cfg["alive"] = bool(daemon_alive())
        print(json.dumps(cfg))
        return 0
    if cmd == "status":
        cfg = read_cfg()
        alive = bool(daemon_alive()) and bool(cfg.get("playing"))
        print(json.dumps({
            "running": alive,
            "mode": _quick_mode(cfg) if alive else "",
            "volume": cfg.get("master", 0.7),
        }))
        return 0
    if cmd == "start":
        mode = argv[1] if len(argv) >= 2 else "surf"
        vol = float(argv[2]) if len(argv) >= 3 else None
        cfg = _apply_quick_mode(read_cfg(), mode, vol)
        write_cfg(cfg)
        ensure_daemon(cfg)
        print(json.dumps({
            "running": bool(cfg.get("playing")),
            "mode": _quick_mode(cfg),
            "volume": cfg.get("master", 0.7),
        }))
        return 0
    if cmd == "stop":
        cfg = read_cfg()
        cfg["playing"] = False
        write_cfg(cfg)
        stop_daemon()
        print(json.dumps(cfg))
        return 0
    if cmd == "toggle":
        cfg = read_cfg()
        if len(argv) >= 2:
            mode = argv[1]
            alive = bool(daemon_alive()) and bool(cfg.get("playing"))
            if alive and _quick_mode(cfg) == mode:
                cfg["playing"] = False
                write_cfg(cfg)
                stop_daemon()
            else:
                cfg = _apply_quick_mode(cfg, mode)
                write_cfg(cfg)
                ensure_daemon(cfg)
        else:
            cfg["playing"] = not cfg["playing"]
            if cfg["playing"] and not any(v > 0.01 for v in cfg["channels"].values()):
                cfg["channels"] = dict(PRESETS["midnight_reef"])
                cfg["preset"] = "midnight_reef"
            write_cfg(cfg)
            ensure_daemon(cfg)
        print(json.dumps(cfg))
        return 0
    if cmd == "master" and len(argv) >= 2:
        cfg = read_cfg()
        cfg["master"] = max(0.0, min(1.0, float(argv[1])))
        write_cfg(cfg)
        ensure_daemon(cfg)
        print(json.dumps(cfg))
        return 0
    if cmd == "set-channel" and len(argv) >= 3:
        name = argv[1]
        val = max(0.0, min(1.0, float(argv[2])))
        if name not in CHANNELS:
            return 1
        cfg = read_cfg()
        cfg["channels"][name] = round(val, 2)
        cfg["preset"] = "custom"
        if val > 0.01:
            cfg["playing"] = True
        elif not any(v > 0.01 for v in cfg["channels"].values()):
            cfg["playing"] = False
        write_cfg(cfg)
        ensure_daemon(cfg)
        print(json.dumps(cfg))
        return 0
    if cmd == "preset" and len(argv) >= 2:
        p = argv[1]
        if p not in PRESETS:
            return 1
        cfg = read_cfg()
        cfg["channels"] = dict(PRESETS[p])
        cfg["preset"] = "" if p == "off" else p
        cfg["playing"] = p != "off"
        write_cfg(cfg)
        ensure_daemon(cfg)
        print(json.dumps(cfg))
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
