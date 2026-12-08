#!/usr/bin/env python3
"""sea-shell 9.0 — Context-Aware Dynamic Phone Deck & Scan-to-Notes Bridge (`sea-phone`).

Watches or resolves the active Hyprland window + Game Mode state and writes the
appropriate contextual Control Deck page to ~/.config/sea-shell/phone/deck.json so
the paired Android DeckActivity adapts automatically (Gaming / Coding / Media / Default).

Also provides `scan-to-note <image>`: runs Tesseract OCR on a phone-captured whiteboard
or document image and appends clean Markdown into ~/.config/sea-shell/notes/Scans.md.

Usage:
    sea-phone-deck-sync.py resolve [app_class] [--game]
    sea-phone-deck-sync.py sync [--game]
    sea-phone-deck-sync.py scan-to-note <image_path>
"""
from __future__ import annotations

import datetime as dt
import json
import os
import subprocess
import sys
from pathlib import Path

DECK_PATH = Path.home() / ".config/sea-shell/phone/deck.json"
NOTES_DIR = Path.home() / ".config/sea-shell/notes"

CODING_CLASSES = {
    "kitty", "alacritty", "foot", "wezterm", "code", "code-oss", "cursor",
    "antigravity", "dev.zed.zed", "neovide", "jetbrains-idea", "jetbrains-rustrover",
}
MEDIA_CLASSES = {
    "spotify", "mpv", "vlc", "libreoffice-impress", "firefox", "chromium",
    "zen", "brave-browser", "google-chrome", "obs",
}
GAMING_CLASSES = {
    "steam", "gamescope", "lutris", "heroic", "org.prismlauncher.prismlauncher",
}

DECK_PROFILES = {
    "gaming": [
        {"id": "save_replay", "label": "Save 30s Replay", "icon": "history", "command": "sh ~/.config/quickshell/sea-shell/sea-replay.sh save"},
        {"id": "radial", "label": "Game Radial", "icon": "sports_esports", "command": "qs -c sea-shell ipc call radial toggle"},
        {"id": "qam", "label": "Quick Access", "icon": "tune", "command": "qs -c sea-shell ipc call qam toggle"},
        {"id": "fan_cycle", "label": "Cycle Fans", "icon": "mode_fan", "command": "sh ~/.config/quickshell/sea-shell/sea-fancurve.sh cycle"},
        {"id": "mute_mic", "label": "Mute Mic", "icon": "mic_off", "command": "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"},
        {"id": "sink_cycle", "label": "Switch Audio", "icon": "headphones", "command": "python3 ~/.config/quickshell/sea-shell/sea-audio-scenes.py cycle-sink"},
    ],
    "coding": [
        {"id": "sea_lens", "label": "Sea Lens", "icon": "auto_awesome", "command": "qs -c sea-shell ipc call lens open"},
        {"id": "devhub", "label": "DevHub", "icon": "terminal", "command": "qs -c sea-shell ipc call dashboard dev"},
        {"id": "tidemarks", "label": "Tide Marks", "icon": "history", "command": "qs -c sea-shell ipc call tidemarks toggle"},
        {"id": "color_pick", "label": "Color Pick", "icon": "palette", "command": "sh ~/.config/quickshell/sea-shell/sea-colorpick.sh"},
        {"id": "privacy", "label": "Share Safe", "icon": "shield_lock", "command": "qs -c sea-shell ipc call privacy toggle"},
        {"id": "buoy_clear", "label": "Clear Buoys", "icon": "tsunami", "command": "qs -c sea-shell ipc call buoy clear"},
    ],
    "media": [
        {"id": "play_pause", "label": "Play / Pause", "icon": "play_arrow", "command": "playerctl play-pause"},
        {"id": "slide_prev", "label": "Prev Slide", "icon": "arrow_back", "command": "wtype -k Left"},
        {"id": "slide_next", "label": "Next Slide", "icon": "arrow_forward", "command": "wtype -k Right"},
        {"id": "privacy", "label": "Share Safe", "icon": "shield_lock", "command": "qs -c sea-shell ipc call privacy toggle"},
        {"id": "soundscape", "label": "Focus Audio", "icon": "waves", "command": "python3 ~/.config/quickshell/sea-shell/sea-soundscape.py toggle"},
        {"id": "night", "label": "Night Light", "icon": "nightlight", "command": "sh ~/.config/quickshell/sea-shell/sea-toggle-night.sh"},
    ],
    "default": [
        {"id": "mute_mic", "label": "Mute Mic", "icon": "mic_off", "command": "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"},
        {"id": "sea_lens", "label": "Sea Lens", "icon": "auto_awesome", "command": "qs -c sea-shell ipc call lens open"},
        {"id": "color_pick", "label": "Color Pick", "icon": "palette", "command": "sh ~/.config/quickshell/sea-shell/sea-colorpick.sh"},
        {"id": "privacy", "label": "Share Safe", "icon": "shield_lock", "command": "qs -c sea-shell ipc call privacy toggle"},
        {"id": "tiling", "label": "Tiling HUD", "icon": "grid_view", "command": "qs -c sea-shell ipc call tiling toggle"},
        {"id": "lock", "label": "Lock PC", "icon": "lock", "command": "sh ~/.config/quickshell/sea-shell/sea-lock.sh"},
    ],
}


def resolve_profile(app_class: str, game_mode: bool = False) -> str:
    if game_mode:
        return "gaming"
    lo = (app_class or "").strip().lower()
    if lo in GAMING_CLASSES or lo.startswith("steam_app_"):
        return "gaming"
    if lo in CODING_CLASSES:
        return "coding"
    if lo in MEDIA_CLASSES:
        return "media"
    return "default"


def active_class() -> str:
    try:
        r = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=0.8)
        j = json.loads(r.stdout or "{}")
        return j.get("class") or j.get("initialClass") or ""
    except Exception:
        return ""


def write_deck(profile: str) -> dict:
    tiles = DECK_PROFILES.get(profile, DECK_PROFILES["default"])
    payload = {"profile": profile, "tiles": tiles}
    DECK_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = DECK_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    tmp.replace(DECK_PATH)
    return {"ok": True, "profile": profile, "count": len(tiles), "path": str(DECK_PATH)}


def scan_to_note(image_path: Path) -> dict:
    if not image_path.is_file():
        return {"ok": False, "error": f"Image not found: {image_path}"}
    try:
        r = subprocess.run(["tesseract", str(image_path), "stdout", "--psm", "6"], capture_output=True, text=True, timeout=20)
        text = (r.stdout or "").strip()
    except OSError:
        return {"ok": False, "error": "tesseract not installed"}
    if not text:
        return {"ok": False, "error": "No readable text detected"}
    NOTES_DIR.mkdir(parents=True, exist_ok=True)
    note_file = NOTES_DIR / "Scans.md"
    stamp = dt.datetime.now().strftime("%Y-%m-%d %H:%M")
    block = f"\n## Phone Scan ({stamp} · {image_path.name})\n\n{text}\n"
    with note_file.open("a", encoding="utf-8") as f:
        f.write(block)
    subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "notes", "open"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {"ok": True, "note": str(note_file), "chars": len(text)}


def main() -> int:
    args = sys.argv[1:]
    game = "--game" in args
    clean = [a for a in args if a != "--game"]
    if not clean or clean[0] == "sync":
        prof = resolve_profile(active_class(), game)
        print(json.dumps(write_deck(prof)))
        return 0
    if clean[0] == "resolve":
        cls = clean[1] if len(clean) > 1 else active_class()
        prof = resolve_profile(cls, game)
        print(json.dumps({"ok": True, "profile": prof, "tiles": DECK_PROFILES[prof]}))
        return 0
    if clean[0] == "scan-to-note" and len(clean) >= 2:
        print(json.dumps(scan_to_note(Path(clean[1]))))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-phone-deck-sync.py sync|resolve|scan-to-note <img_path>"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
