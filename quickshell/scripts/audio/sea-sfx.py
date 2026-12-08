#!/usr/bin/env python3
"""sea-shell — Lightweight procedural UI soundscapes & tactile SFX engine.

Synthesizes tiny cached 16-bit WAV cues in pure Python (zero external sound packs needed)
and plays them asynchronously through PipeWire (`pw-play`) or PulseAudio (`paplay`).

Packs:   coastal | retro | mechanical | off
Events:  open | close | click | workspace | notify | connect | complete

Usage:
    sea-sfx.py play <event> [--pack <pack>] [--volume <0..1>]
    sea-sfx.py get
    sea-sfx.py set <pack> <volume>
"""
from __future__ import annotations

import json
import math
import os
import random
import shutil
import struct
import subprocess
import sys
import wave
from pathlib import Path

SR = 44100
HOME = Path.home()
CFG_FILE = HOME / ".config" / "sea-shell" / "sfx.json"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME") or str(HOME / ".cache")) / "sea-shell" / "sfx"
VALID_PACKS = ("off", "coastal", "retro", "mechanical")
VALID_EVENTS = ("open", "close", "click", "workspace", "notify", "connect", "complete")


def read_cfg() -> dict:
    try:
        j = json.loads(CFG_FILE.read_text(encoding="utf-8"))
        pack = str(j.get("pack") or "off")
        if pack not in VALID_PACKS:
            pack = "off"
        vol = max(0.0, min(1.0, float(j.get("volume", 0.55))))
        return {"pack": pack, "volume": vol}
    except Exception:
        return {"pack": "off", "volume": 0.55}


def write_cfg(pack: str, vol: float) -> dict:
    if pack not in VALID_PACKS:
        pack = "off"
    vol = max(0.0, min(1.0, float(vol)))
    CFG_FILE.parent.mkdir(parents=True, exist_ok=True)
    data = {"pack": pack, "volume": round(vol, 2)}
    tmp = CFG_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    os.replace(tmp, CFG_FILE)
    return data


def env_ad(t: float, atk: float, dec: float) -> float:
    if t < 0.0:
        return 0.0
    if t < atk:
        return t / max(1e-5, atk)
    return math.exp(-(t - atk) / max(1e-5, dec))


def synth_samples(pack: str, event: str) -> list[float]:
    rng = random.Random(hash((pack, event)) & 0xFFFFFFFF)
    if pack == "coastal":
        if event == "click":
            # Soft water droplet rising pitch
            dur = 0.095
            n = int(SR * dur)
            out, ph = [], 0.0
            for i in range(n):
                t = i / SR
                f = 520.0 + 680.0 * (1.0 - math.exp(-t * 28.0))
                ph += 2.0 * math.pi * f / SR
                out.append(0.55 * math.sin(ph) * env_ad(t, 0.004, 0.022))
            return out
        if event == "open":
            dur = 0.14
            n = int(SR * dur)
            out, ph1, ph2 = [], 0.0, 0.0
            for i in range(n):
                t = i / SR
                f1 = 440.0 + 260.0 * (t / dur)
                f2 = 660.0 + 320.0 * (t / dur)
                ph1 += 2.0 * math.pi * f1 / SR
                ph2 += 2.0 * math.pi * f2 / SR
                out.append((0.36 * math.sin(ph1) + 0.24 * math.sin(ph2)) * env_ad(t, 0.006, 0.042))
            return out
        if event == "close":
            dur = 0.11
            n = int(SR * dur)
            out, ph = [], 0.0
            for i in range(n):
                t = i / SR
                f = 580.0 - 240.0 * (t / dur)
                ph += 2.0 * math.pi * f / SR
                out.append(0.45 * math.sin(ph) * env_ad(t, 0.004, 0.032))
            return out
        if event == "workspace":
            # Gentle tide swish (low-passed noise + soft harmonic)
            dur = 0.16
            n = int(SR * dur)
            out, lp, ph = [], 0.0, 0.0
            for i in range(n):
                t = i / SR
                lp = lp * 0.88 + rng.uniform(-1.0, 1.0) * 0.12
                f = 320.0 + 180.0 * math.sin(math.pi * t / dur)
                ph += 2.0 * math.pi * f / SR
                e = math.sin(math.pi * t / dur) ** 1.6
                out.append((0.42 * lp + 0.16 * math.sin(ph)) * e)
            return out
        if event in ("notify", "connect", "complete"):
            notes = (523.25, 659.25, 783.99) if event == "complete" else (587.33, 880.0) if event == "connect" else (659.25, 987.77)
            step = 0.075
            dur = step * len(notes) + 0.22
            n = int(SR * dur)
            out = [0.0] * n
            for idx, freq in enumerate(notes):
                s0 = int(idx * step * SR)
                for i in range(s0, n):
                    t = (i - s0) / SR
                    w = math.sin(2.0 * math.pi * freq * t) + 0.25 * math.sin(4.0 * math.pi * freq * t)
                    out[i] += 0.34 * w * env_ad(t, 0.005, 0.085)
            return out

    if pack == "retro":
        def tri(ph: float) -> float:
            x = (ph / (2.0 * math.pi)) % 1.0
            return 4.0 * abs(x - 0.5) - 1.0

        def sq(ph: float) -> float:
            return 0.6 if math.sin(ph) >= 0 else -0.6

        seqs = {
            "click":     [(880.0, 0.045)],
            "open":      [(523.25, 0.055), (783.99, 0.085)],
            "close":     [(659.25, 0.050), (440.0, 0.075)],
            "workspace": [(440.0, 0.040), (587.33, 0.060)],
            "notify":    [(783.99, 0.060), (1046.5, 0.11)],
            "connect":   [(523.25, 0.055), (659.25, 0.055), (1046.5, 0.13)],
            "complete":  [(523.25, 0.06), (659.25, 0.06), (783.99, 0.06), (1046.5, 0.18)],
        }
        notes = seqs.get(event, [(660.0, 0.06)])
        out = []
        for freq, ndur in notes:
            n = int(SR * ndur)
            for i in range(n):
                t = i / SR
                ph = 2.0 * math.pi * freq * t
                e = env_ad(t, 0.003, ndur * 0.55)
                out.append(0.32 * (0.55 * tri(ph) + 0.45 * sq(ph)) * e)
        return out

    if pack == "mechanical":
        # Tactile mechanical switch thock + crisp click
        dur = 0.085 if event in ("click", "workspace", "close") else 0.12
        n = int(SR * dur)
        out = []
        base_f = 165.0 if event in ("open", "workspace") else 135.0
        click_f = 2400.0 if event in ("click", "open", "connect", "complete") else 1800.0
        for i in range(n):
            t = i / SR
            thock = math.sin(2.0 * math.pi * base_f * t * math.exp(-t * 14.0)) * env_ad(t, 0.001, 0.016)
            tick = (rng.uniform(-1.0, 1.0) * 0.4 + math.sin(2.0 * math.pi * click_f * t) * 0.6) * env_ad(t, 0.0006, 0.0045)
            val = 0.55 * thock + 0.35 * tick
            if event in ("notify", "connect", "complete") and t > 0.045:
                t2 = t - 0.045
                val += 0.35 * math.sin(2.0 * math.pi * (base_f * 2.5) * t2) * env_ad(t2, 0.001, 0.022)
            out.append(val)
        return out

    return []


def wav_for(pack: str, event: str) -> Path | None:
    if pack == "off" or pack not in VALID_PACKS:
        return None
    if event not in VALID_EVENTS:
        event = "click"
    p = CACHE_DIR / pack / f"{event}.wav"
    if p.is_file() and p.stat().st_size > 44:
        return p
    samples = synth_samples(pack, event)
    if not samples:
        return None
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".wav.tmp")
    with wave.open(str(tmp), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        raw = b"".join(struct.pack("<h", max(-32767, min(32767, int(s * 30000)))) for s in samples)
        wf.writeframes(raw)
    os.replace(tmp, p)
    return p


def play_wav(wav: Path, vol: float) -> None:
    if vol <= 0.001:
        return
    pw = shutil.which("pw-play")
    if pw:
        subprocess.Popen(
            [pw, "--volume", f"{vol:.2f}", str(wav)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        return
    pa = shutil.which("paplay")
    if pa:
        subprocess.Popen(
            [pa, f"--volume={int(vol * 65536)}", str(wav)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )


def main(argv: list[str]) -> int:
    if not argv:
        return 1
    cmd = argv[0]
    if cmd == "get":
        print(json.dumps(read_cfg()))
        return 0
    if cmd == "set" and len(argv) >= 3:
        cfg = write_cfg(argv[1], float(argv[2]))
        if cfg["pack"] != "off":
            w = wav_for(cfg["pack"], "connect")
            if w:
                play_wav(w, cfg["volume"])
        print(json.dumps(cfg))
        return 0
    if cmd == "play" and len(argv) >= 2:
        event = argv[1]
        cfg = read_cfg()
        pack = cfg["pack"]
        vol = cfg["volume"]
        i = 2
        while i < len(argv):
            if argv[i] == "--pack" and i + 1 < len(argv):
                pack = argv[i + 1]; i += 2
            elif argv[i] == "--volume" and i + 1 < len(argv):
                vol = max(0.0, min(1.0, float(argv[i + 1]))); i += 2
            else:
                i += 1
        w = wav_for(pack, event)
        if w:
            play_wav(w, vol)
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
