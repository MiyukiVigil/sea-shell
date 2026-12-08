#!/usr/bin/env python3
"""sea-shell — Local Music Listening Journal & Shareable Song Card Generator.

Usage:
    sea-music-journal.py log <title> <artist> <album> <art_url>
    sea-music-journal.py stats
    sea-music-journal.py card <title> <artist> <album> <art_url> <lyric> <accent_hex>
"""
from __future__ import annotations

import collections
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

HOME = Path.home()
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or str(HOME / ".cache")) / "sea-shell"
HIST_FILE = CACHE / "music-history.json"
CARD_OUT = Path("/tmp/sea-song-card.png")
MAX_ENTRIES = 500


def read_hist() -> list[dict]:
    try:
        j = json.loads(HIST_FILE.read_text(encoding="utf-8"))
        return j if isinstance(j, list) else []
    except Exception:
        return []


def write_hist(items: list[dict]) -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    tmp = HIST_FILE.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(items[-MAX_ENTRIES:], indent=2), encoding="utf-8")
    os.replace(tmp, HIST_FILE)


def cmd_log(title: str, artist: str, album: str, art: str) -> int:
    title = title.strip()
    artist = artist.strip()
    if not title or title.lower() in ("unknown track", "nothing playing"):
        return 0
    hist = read_hist()
    now = int(time.time())
    if hist:
        last = hist[-1]
        if last.get("title") == title and last.get("artist") == artist and (now - int(last.get("ts") or 0)) < 120:
            return 0
    hist.append({"title": title, "artist": artist, "album": album.strip(), "art": art.strip(), "ts": now})
    write_hist(hist)
    return 0


def cmd_stats() -> int:
    hist = read_hist()
    tr_cnt: collections.Counter = collections.Counter()
    ar_cnt: collections.Counter = collections.Counter()
    tr_meta: dict[tuple[str, str], dict] = {}
    for e in hist:
        t = str(e.get("title") or "").strip()
        a = str(e.get("artist") or "").strip()
        if not t:
            continue
        tr_cnt[(t, a)] += 1
        if a:
            ar_cnt[a] += 1
        tr_meta[(t, a)] = e

    top_tracks = [
        {"title": t, "artist": a, "plays": n, "art": tr_meta[(t, a)].get("art", "")}
        for (t, a), n in tr_cnt.most_common(6)
    ]
    top_artists = [{"artist": a, "plays": n} for a, n in ar_cnt.most_common(5)]
    recent = list(reversed(hist[-10:]))
    print(json.dumps({
        "totalPlays": len(hist),
        "uniqueTracks": len(tr_cnt),
        "topTracks": top_tracks,
        "topArtists": top_artists,
        "recent": recent,
    }))
    return 0


def load_cover(art_url: str):
    from PIL import Image
    if not art_url:
        return None
    try:
        if art_url.startswith("file://"):
            p = urllib.parse.unquote(art_url[7:])
            if os.path.isfile(p):
                return Image.open(p).convert("RGB")
        elif os.path.isfile(art_url):
            return Image.open(art_url).convert("RGB")
        elif art_url.startswith(("http://", "https://")):
            req = urllib.request.Request(art_url, headers={"User-Agent": "sea-shell"})
            with urllib.request.urlopen(req, timeout=5) as resp:
                from io import BytesIO
                return Image.open(BytesIO(resp.read())).convert("RGB")
    except Exception:
        return None
    return None


def pick_font(size: int, bold: bool = False):
    from PIL import ImageFont
    cands = (
        ["/usr/share/fonts/inter/InterVariable.ttf", "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf", "/usr/share/fonts/Adwaita/AdwaitaSans-Bold.ttf"]
        if bold else
        ["/usr/share/fonts/inter/InterVariable.ttf", "/usr/share/fonts/TTF/DejaVuSans.ttf", "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf"]
    )
    for c in cands:
        if os.path.isfile(c):
            try:
                return ImageFont.truetype(c, size)
            except Exception:
                pass
    return ImageFont.load_default()


def hex_rgb(h: str) -> tuple[int, int, int]:
    h = (h or "#63c7dd").lstrip("#")
    if len(h) == 6:
        try:
            return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
        except ValueError:
            pass
    return (99, 199, 221)


def wrap_lines(draw, text: str, font, max_w: int, max_lines: int = 3) -> list[str]:
    words = text.split()
    if not words:
        return []
    lines: list[str] = []
    cur = words[0]
    for idx, w in enumerate(words[1:], start=1):
        cand = cur + " " + w
        if draw.textlength(cand, font=font) <= max_w:
            cur = cand
        elif len(lines) < max_lines - 1:
            lines.append(cur)
            cur = w
        else:
            # Final line overflow: append ellipsis cleanly
            while cur and draw.textlength(cur + "…", font=font) > max_w:
                cur = cur[:-1].rstrip()
            cur = (cur + "…") if cur else "…"
            break
    lines.append(cur)
    return lines[:max_lines]


def cmd_card(title: str, artist: str, album: str, art_url: str, lyric: str, accent: str) -> int:
    from PIL import Image, ImageDraw, ImageFilter

    W, H = 960, 480
    ar, ag, ab = hex_rgb(accent)
    cover = load_cover(art_url)

    # Lush blurred album art backdrop (or deep coastal gradient fallback)
    if cover is not None:
        bg = cover.resize((W, H), Image.Resampling.BILINEAR).filter(ImageFilter.GaussianBlur(radius=38))
        overlay = Image.new("RGBA", (W, H), (10, 14, 24, 178))
        canvas = Image.alpha_composite(bg.convert("RGBA"), overlay)
    else:
        canvas = Image.new("RGBA", (W, H), (14, 19, 30, 255))
        glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow)
        gd.ellipse((-120, -120, 520, 520), fill=(ar, ag, ab, 56))
        gd.ellipse((560, 220, 1080, 680), fill=(ar, ag, ab, 32))
        glow = glow.filter(ImageFilter.GaussianBlur(radius=42))
        canvas = Image.alpha_composite(canvas, glow)

    # Inner frosted card surface
    card = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cd = ImageDraw.Draw(card)
    cd.rounded_rectangle((36, 36, W - 36, H - 36), radius=34, fill=(18, 23, 35, 214), outline=(255, 255, 255, 38), width=2)
    canvas = Image.alpha_composite(canvas, card)

    # Rounded album artwork on left (or tasteful tinted cover with music note emblem)
    if cover is not None:
        sq = min(cover.width, cover.height)
        crop = cover.crop(((cover.width - sq) // 2, (cover.height - sq) // 2, (cover.width + sq) // 2, (cover.height + sq) // 2))
        art_im = crop.resize((320, 320), Image.Resampling.LANCZOS).convert("RGBA")
        mask = Image.new("L", (320, 320), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, 319, 319), radius=26, fill=255)
        canvas.paste(art_im, (72, 80), mask)
    else:
        ph = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        pd = ImageDraw.Draw(ph)
        pd.rounded_rectangle((72, 80, 392, 400), radius=26, fill=(ar, ag, ab, 46), outline=(ar, ag, ab, 105), width=2)
        # Centered musical eighth-note emblem
        note_col = (min(255, ar + 90), min(255, ag + 90), min(255, ab + 90), 210)
        pd.ellipse((178, 258, 218, 290), fill=note_col)
        pd.ellipse((254, 244, 294, 276), fill=note_col)
        pd.rectangle((210, 174, 218, 274), fill=note_col)
        pd.rectangle((286, 160, 294, 260), fill=note_col)
        pd.polygon([(210, 174), (294, 158), (294, 174), (210, 190)], fill=note_col)
        canvas = Image.alpha_composite(canvas, ph)

    f_tag = pick_font(16, bold=True)
    f_title = pick_font(34, bold=True)
    f_sub = pick_font(21)
    f_lyr = pick_font(23, bold=True)

    # Measure text first so translucent pills & quote box can be properly alpha-composited
    measure = ImageDraw.Draw(canvas)
    tx = 432
    max_w = W - tx - 72
    title_lines = wrap_lines(measure, title or "Unknown Track", f_title, max_w, 2)
    sub = artist + (f" · {album}" if album and album != title else "")
    sub_lines = wrap_lines(measure, sub or "Music", f_sub, max_w, 1)
    lyr_lines = wrap_lines(measure, f"“{lyric.strip()}”", f_lyr, max_w - 36, 3) if lyric.strip() else []

    y_title = 136
    y_sub = y_title + len(title_lines) * 42 + 6
    y_lyr = y_sub + 44

    # Alpha-composited translucent accents (pill, lyric glass card, bottom accent bar)
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    od.rounded_rectangle((tx, 84, tx + 154, 116), radius=16, fill=(ar, ag, ab, 54), outline=(ar, ag, ab, 110), width=1)
    if lyr_lines:
        box_h = 28 + len(lyr_lines) * 32
        od.rounded_rectangle((tx, y_lyr, tx + max_w, min(H - 84, y_lyr + box_h)), radius=18, fill=(255, 255, 255, 20), outline=(ar, ag, ab, 105), width=2)
    od.rounded_rectangle((tx, H - 72, tx + 64, H - 66), radius=3, fill=(ar, ag, ab, 225))
    canvas = Image.alpha_composite(canvas, ov)

    # Crisp opaque foreground typography
    draw = ImageDraw.Draw(canvas)
    draw.text((tx + 17, 91), "NOW PLAYING", fill=(min(255, ar + 85), min(255, ag + 85), min(255, ab + 85), 255), font=f_tag)

    y = y_title
    for ln in title_lines:
        draw.text((tx, y), ln, fill=(246, 249, 255, 255), font=f_title)
        y += 42
    for ln in sub_lines:
        draw.text((tx, y_sub), ln, fill=(176, 188, 210, 255), font=f_sub)
    if lyr_lines:
        ly = y_lyr + 14
        for ln in lyr_lines:
            draw.text((tx + 18, ly), ln, fill=(242, 246, 255, 255), font=f_lyr)
            ly += 31

    draw.text((W - 156, H - 78), "sea-shell", fill=(148, 162, 188, 255), font=f_tag)

    canvas.convert("RGB").save(CARD_OUT, "PNG")
    copied = False
    wl = shutil.which("wl-copy")
    if wl:
        try:
            with CARD_OUT.open("rb") as fh:
                subprocess.run([wl, "--type", "image/png"], stdin=fh, check=True, timeout=4)
            copied = True
        except Exception:
            pass
    print(json.dumps({"ok": True, "path": str(CARD_OUT), "copied": copied}))
    return 0


def main(argv: list[str]) -> int:
    if not argv:
        return 1
    cmd = argv[0]
    if cmd == "log" and len(argv) >= 5:
        return cmd_log(argv[1], argv[2], argv[3], argv[4])
    if cmd == "stats":
        return cmd_stats()
    if cmd == "card" and len(argv) >= 7:
        return cmd_card(argv[1], argv[2], argv[3], argv[4], argv[5], argv[6])
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
