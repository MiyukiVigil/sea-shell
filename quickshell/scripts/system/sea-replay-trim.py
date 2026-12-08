#!/usr/bin/env python3
"""sea-shell 9.0 — Instant Replay Clip Trimmer & Share Exporter.

Pairs with sea-replay.sh & RecorderPanel.qml to inspect recent recordings/replays,
generate preview thumbnails, and export trimmed clips:
  - lossless  : instant ffmpeg -c copy trim
  - discord10 : H.264 auto-bitrate sized safely under 9.5 MiB
  - discord25 : H.264 auto-bitrate sized safely under 24 MiB
  - webp      : looping animated WebP (640px wide, 15fps)

Usage:
    sea-replay-trim.py list
    sea-replay-trim.py probe <file>
    sea-replay-trim.py trim <file> <start_sec> <end_sec> <preset>
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path

REC_DIR = Path.home() / "Videos" / "Recordings"
THUMB_DIR = Path("/tmp/sea-replay-thumbs")


def _ffprobe(path: Path) -> dict:
    try:
        r = subprocess.run(
            [
                "ffprobe", "-v", "error", "-show_entries",
                "format=duration,size:stream=width,height,codec_type",
                "-of", "json", str(path),
            ],
            capture_output=True, text=True, timeout=3.0,
        )
        j = json.loads(r.stdout or "{}")
        fmt = j.get("format") or {}
        dur = float(fmt.get("duration") or 0.0)
        size = int(fmt.get("size") or path.stat().st_size)
        w, h = 0, 0
        for st in j.get("streams") or []:
            if st.get("codec_type") == "video":
                w = int(st.get("width") or 0)
                h = int(st.get("height") or 0)
                break
        return {"duration": round(dur, 2), "size": size, "width": w, "height": h}
    except Exception:
        try:
            sz = path.stat().st_size
        except OSError:
            sz = 0
        return {"duration": 0.0, "size": sz, "width": 0, "height": 0}


def _thumb_for(path: Path) -> str:
    THUMB_DIR.mkdir(parents=True, exist_ok=True)
    out = THUMB_DIR / f"{path.stem}.jpg"
    if not out.exists():
        try:
            subprocess.run(
                ["ffmpeg", "-y", "-ss", "1", "-i", str(path), "-vframes", "1", "-vf", "scale=320:-1", str(out)],
                capture_output=True, timeout=4.0,
            )
        except Exception:
            pass
    return str(out) if out.exists() else ""


def list_clips(limit: int = 12) -> dict:
    if not REC_DIR.is_dir():
        return {"ok": True, "clips": []}
    exts = {".mp4", ".mkv", ".webm", ".mov"}
    files = [p for p in REC_DIR.iterdir() if p.is_file() and p.suffix.lower() in exts]
    files.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    clips = []
    for p in files[:limit]:
        meta = _ffprobe(p)
        clips.append({
            "path": str(p),
            "name": p.name,
            "duration": meta["duration"],
            "size_mb": round(meta["size"] / (1024 * 1024), 2),
            "width": meta["width"],
            "height": meta["height"],
            "thumb": _thumb_for(p),
            "mtime": int(p.stat().st_mtime),
        })
    return {"ok": True, "clips": clips}


def calc_bitrate_kbps(duration_sec: float, target_mb: float, audio_kbps: int = 96) -> int:
    dur = max(1.0, duration_sec)
    total_kbits = target_mb * 8192.0 * 0.92
    vid = int(total_kbits / dur) - audio_kbps
    return max(250, min(14000, vid))


def _buoy(cmd: str, bid: str, label: str, arg: str = "") -> None:
    try:
        subprocess.Popen(
            ["qs", "-c", "sea-shell", "ipc", "call", "buoy", cmd, bid, label, arg],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    except OSError:
        pass


def trim_clip(src: Path, start: float, end: float, preset: str) -> dict:
    if not src.is_file():
        return {"ok": False, "error": f"File not found: {src}"}
    start = max(0.0, float(start))
    end = max(start + 0.5, float(end))
    dur = end - start
    stamp = time.strftime("%H%M%S")
    ext = "webp" if preset == "webp" else "mp4"
    out = src.with_name(f"{src.stem}-{preset}-{stamp}.{ext}")
    bid = f"trim-{int(time.time())}"
    label = f"Exporting {preset} ({dur:.1f}s)"
    _buoy("start", bid, label, "")

    if preset == "lossless":
        cmd = ["ffmpeg", "-y", "-ss", f"{start:.2f}", "-to", f"{end:.2f}", "-i", str(src), "-c", "copy", "-movflags", "+faststart", str(out)]
    elif preset in ("discord10", "discord25"):
        cap_mb = 9.5 if preset == "discord10" else 23.5
        v_kbps = calc_bitrate_kbps(dur, cap_mb)
        cmd = [
            "ffmpeg", "-y", "-ss", f"{start:.2f}", "-to", f"{end:.2f}", "-i", str(src),
            "-c:v", "libx264", "-preset", "veryfast", "-b:v", f"{v_kbps}k", "-maxrate", f"{int(v_kbps * 1.2)}k",
            "-bufsize", f"{v_kbps * 2}k", "-c:a", "aac", "-b:a", "96k", "-movflags", "+faststart", str(out),
        ]
    elif preset == "webp":
        cmd = [
            "ffmpeg", "-y", "-ss", f"{start:.2f}", "-to", f"{end:.2f}", "-i", str(src),
            "-vf", "fps=15,scale=640:-1:flags=lanczos", "-loop", "0", "-quality", "75", "-an", str(out),
        ]
    else:
        _buoy("done", bid, label, "fail")
        return {"ok": False, "error": f"Unknown preset: {preset}"}

    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
        if r.returncode != 0 or not out.exists():
            _buoy("done", bid, label, "fail")
            return {"ok": False, "error": (r.stderr or "ffmpeg failed")[-240:]}
        sz_mb = round(out.stat().st_size / (1024 * 1024), 2)
        _buoy("done", bid, f"Saved {out.name} ({sz_mb} MB)", "ok")
        return {"ok": True, "output": str(out), "name": out.name, "size_mb": sz_mb}
    except Exception as e:
        _buoy("done", bid, label, "fail")
        return {"ok": False, "error": str(e)}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "list":
        print(json.dumps(list_clips(), ensure_ascii=False))
        return 0
    if args[0] == "probe" and len(args) >= 2:
        p = Path(args[1])
        m = _ffprobe(p)
        m["path"] = str(p)
        m["name"] = p.name
        m["thumb"] = _thumb_for(p)
        print(json.dumps({"ok": p.is_file(), **m}, ensure_ascii=False))
        return 0
    if args[0] == "trim" and len(args) >= 5:
        print(json.dumps(trim_clip(Path(args[1]), float(args[2]), float(args[3]), args[4]), ensure_ascii=False))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-replay-trim.py list | probe <file> | trim <file> <start> <end> <preset>"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
