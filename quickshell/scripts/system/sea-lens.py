#!/usr/bin/env python3
"""sea-shell 9.0 — Sea Lens: Selection-Aware Contextual Micro-Bar backend.

Inspects the current Wayland primary selection (falling back to clipboard) and returns
detected content kind, a live human preview, and relevant 1-click contextual actions.

Usage:
    sea-lens.py inspect            -> JSON { ok, kind, title, preview, raw, swatch, actions: [...] }
    sea-lens.py run <action> <arg> -> executes action and prints JSON { ok, message, copied }
"""
from __future__ import annotations

import base64
import datetime as dt
import json
import os
import re
import subprocess
import sys
import urllib.parse
from pathlib import Path

TRACKING_PARAMS = {
    "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
    "fbclid", "gclid", "igshid", "si", "ref", "ref_src", "mc_cid", "mc_eid",
}


def _read_wl(primary: bool) -> str:
    cmd = ["wl-paste", "--no-newline"]
    if primary:
        cmd.append("--primary")
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=0.8)
        if r.returncode == 0:
            return r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    return ""


def _has_clipboard_image() -> bool:
    try:
        r = subprocess.run(["wl-paste", "--list-types"], capture_output=True, text=True, timeout=0.6)
        return any(t.startswith("image/") for t in r.stdout.splitlines())
    except (OSError, subprocess.SubprocessError):
        return False


def _wl_copy(text: str) -> None:
    try:
        subprocess.run(["wl-copy"], input=text, text=True, timeout=1.0)
    except (OSError, subprocess.SubprocessError):
        pass


def clean_url(url: str) -> str:
    p = urllib.parse.urlsplit(url)
    q = [(k, v) for k, v in urllib.parse.parse_qsl(p.query, keep_blank_values=True) if k.lower() not in TRACKING_PARAMS]
    return urllib.parse.urlunsplit((p.scheme, p.netloc, p.path, urllib.parse.urlencode(q), p.fragment))


def relative_delta(target: dt.datetime) -> str:
    now = dt.datetime.now(dt.timezone.utc)
    sec = int((now - target.astimezone(dt.timezone.utc)).total_seconds())
    future = sec < 0
    sec = abs(sec)
    if sec < 60:
        span = f"{sec}s"
    elif sec < 3600:
        span = f"{sec // 60}m"
    elif sec < 86400:
        span = f"{sec // 3600}h {(sec % 3600) // 60}m"
    else:
        span = f"{sec // 86400}d"
    return f"in {span}" if future else f"{span} ago"


def inspect_text(raw: str) -> dict:
    raw = (raw or "").strip()
    if not raw:
        if _has_clipboard_image():
            return {
                "ok": True,
                "kind": "image",
                "title": "Clipboard Image",
                "preview": "Image ready in clipboard",
                "raw": "",
                "swatch": "",
                "actions": [
                    {"id": "img_ocr", "icon": "document_scanner", "label": "OCR Text"},
                    {"id": "img_pin", "icon": "push_pin", "label": "Pin to Screen"},
                    {"id": "img_phone", "icon": "smartphone", "label": "Send to Phone"},
                    {"id": "img_drop", "icon": "inventory_2", "label": "Drop Shelf"},
                ],
            }
        return {"ok": False, "kind": "empty", "title": "Nothing selected", "preview": "Highlight text or copy something first", "raw": "", "swatch": "", "actions": []}

    # 1. Color (#hex or rgb())
    m_hex = re.fullmatch(r"#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})", raw)
    if m_hex:
        h = raw.lower()
        if len(h) == 4:
            h = "#" + "".join(c * 2 for c in h[1:])
        r, g, b = int(h[1:3], 16), int(h[3:5], 16), int(h[5:7], 16)
        return {
            "ok": True,
            "kind": "color",
            "title": "Color Swatch",
            "preview": f"{h.upper()}  ·  rgb({r}, {g}, {b})",
            "raw": h.upper(),
            "swatch": h[:7],
            "actions": [
                {"id": "color_studio", "icon": "palette", "label": "Color Studio"},
                {"id": "copy_rgb", "icon": "content_copy", "label": "Copy RGB"},
                {"id": "set_accent", "icon": "format_color_fill", "label": "Set Accent"},
            ],
        }

    # 2. Unix timestamp (10-digit seconds or 13-digit ms)
    if re.fullmatch(r"\d{10}|\d{13}", raw):
        val = int(raw)
        ts = val / 1000.0 if len(raw) == 13 else float(val)
        if 946684800 <= ts <= 4102444800:
            local = dt.datetime.fromtimestamp(ts).astimezone()
            iso = local.isoformat(timespec="seconds")
            return {
                "ok": True,
                "kind": "timestamp",
                "title": "Unix Timestamp",
                "preview": f"{local.strftime('%Y-%m-%d %H:%M:%S %Z')}  ({relative_delta(local)})",
                "raw": iso,
                "swatch": "",
                "actions": [
                    {"id": "copy_raw", "icon": "content_copy", "label": "Copy ISO"},
                    {"id": "copy_utc", "icon": "schedule", "label": "Copy UTC"},
                ],
            }

    # 3. URL
    if re.match(r"^https?://\S+$", raw):
        cleaned = clean_url(raw)
        host = urllib.parse.urlsplit(raw).netloc
        acts = [
            {"id": "url_open", "icon": "open_in_browser", "label": "Open"},
            {"id": "url_phone", "icon": "smartphone", "label": "Open on Phone"},
        ]
        if cleaned != raw:
            acts.append({"id": "url_clean", "icon": "cleaning_services", "label": "Copy Clean URL"})
        acts.append({"id": "url_note", "icon": "sticky_note_2", "label": "Save Note"})
        return {
            "ok": True,
            "kind": "url",
            "title": host or "Web Link",
            "preview": raw[:90] + ("…" if len(raw) > 90 else ""),
            "raw": raw,
            "swatch": "",
            "actions": acts,
        }

    # 4. Local file / folder path
    expanded = os.path.expanduser(raw)
    if (raw.startswith("/") or raw.startswith("~/")) and "\n" not in raw and os.path.exists(expanded):
        p = Path(expanded)
        kind_lbl = "Folder" if p.is_dir() else "Local File"
        acts = [
            {"id": "path_files", "icon": "folder_open", "label": "Open in Files"},
            {"id": "path_drop", "icon": "inventory_2", "label": "Drop Shelf"},
            {"id": "path_phone", "icon": "smartphone", "label": "Send to Phone"},
            {"id": "copy_raw", "icon": "content_copy", "label": "Copy Path"},
        ]
        return {
            "ok": True,
            "kind": "path",
            "title": kind_lbl,
            "preview": str(p),
            "raw": str(p),
            "swatch": "",
            "actions": acts,
        }

    # 5. JSON object / array
    if (raw.startswith("{") and raw.endswith("}")) or (raw.startswith("[") and raw.endswith("]")):
        try:
            parsed = json.loads(raw)
            summary = f"JSON object · {len(parsed)} keys" if isinstance(parsed, dict) else f"JSON array · {len(parsed)} items"
            return {
                "ok": True,
                "kind": "json",
                "title": "JSON Payload",
                "preview": summary,
                "raw": raw,
                "swatch": "",
                "actions": [
                    {"id": "json_pretty", "icon": "data_object", "label": "Copy Pretty JSON"},
                    {"id": "json_minify", "icon": "compress", "label": "Copy Minified"},
                    {"id": "note_add", "icon": "sticky_note_2", "label": "Save to Notes"},
                ],
            }
        except json.JSONDecodeError:
            pass

    # 6. Base64 string (at least 12 chars, decodes to clean UTF-8)
    if len(raw) >= 12 and len(raw) % 4 == 0 and re.fullmatch(r"[A-Za-z0-9+/=]+", raw):
        try:
            dec = base64.b64decode(raw, validate=True).decode("utf-8")
            if dec and all(ch.isprintable() or ch in "\n\r\t" for ch in dec):
                return {
                    "ok": True,
                    "kind": "base64",
                    "title": "Base64 Text",
                    "preview": dec[:100] + ("…" if len(dec) > 100 else ""),
                    "raw": dec,
                    "swatch": "",
                    "actions": [
                        {"id": "copy_raw", "icon": "lock_open", "label": "Copy Decoded"},
                        {"id": "note_add", "icon": "sticky_note_2", "label": "Save to Notes"},
                    ],
                }
        except Exception:
            pass

    # 7. General text (translate, bottle reminder, scratchpad, search)
    snippet = " ".join(raw.split())
    return {
        "ok": True,
        "kind": "text",
        "title": f"Selection · {len(raw)} chars",
        "preview": snippet[:100] + ("…" if len(snippet) > 100 else ""),
        "raw": raw,
        "swatch": "",
        "actions": [
            {"id": "text_translate", "icon": "translate", "label": "Translate"},
            {"id": "text_bottle", "icon": "sailing", "label": "Cast Bottle"},
            {"id": "note_add", "icon": "sticky_note_2", "label": "To Notes"},
            {"id": "copy_raw", "icon": "content_copy", "label": "Copy"},
        ],
    }


def run_action(action: str, raw: str) -> dict:
    home = Path.home()
    qs_dir = home / ".config/quickshell/sea-shell"
    if action == "copy_raw":
        _wl_copy(raw)
        return {"ok": True, "message": "Copied"}
    if action == "copy_rgb" and raw.startswith("#") and len(raw) >= 7:
        rgb = f"rgb({int(raw[1:3],16)}, {int(raw[3:5],16)}, {int(raw[5:7],16)})"
        _wl_copy(rgb)
        return {"ok": True, "message": f"Copied {rgb}"}
    if action == "copy_utc":
        try:
            d = dt.datetime.fromisoformat(raw).astimezone(dt.timezone.utc)
            s = d.strftime("%Y-%m-%dT%H:%M:%SZ")
            _wl_copy(s)
            return {"ok": True, "message": f"Copied {s}"}
        except ValueError:
            pass
    if action == "color_studio":
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "colors", "open"])
        return {"ok": True, "message": "Opened Color Studio"}
    if action == "set_accent":
        subprocess.Popen(["python3", str(qs_dir / "sea-set-appearance.py"), "--accent", raw])
        return {"ok": True, "message": f"Accent set to {raw}"}
    if action == "url_open":
        subprocess.Popen(["xdg-open", raw])
        return {"ok": True, "message": "Opened in browser"}
    if action == "url_clean":
        c = clean_url(raw)
        _wl_copy(c)
        return {"ok": True, "message": "Copied clean URL"}
    if action == "url_phone":
        subprocess.Popen(["sh", str(qs_dir / "sea-phone.sh"), "open-url", raw])
        return {"ok": True, "message": "Sent URL to phone"}
    if action == "path_files":
        subprocess.Popen(["sh", str(qs_dir / "sea-files-launch.sh"), raw])
        return {"ok": True, "message": "Opened in sea-files"}
    if action == "path_drop":
        subprocess.Popen(["python3", str(qs_dir / "sea-dropzone.py"), "add", raw])
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "dropzone", "open"])
        return {"ok": True, "message": "Staged on Drop Shelf"}
    if action == "path_phone":
        subprocess.Popen(["sh", str(qs_dir / "sea-phone.sh"), "send", raw])
        return {"ok": True, "message": "Sent file to phone"}
    if action == "json_pretty":
        _wl_copy(json.dumps(json.loads(raw), indent=2, ensure_ascii=False))
        return {"ok": True, "message": "Copied formatted JSON"}
    if action == "json_minify":
        _wl_copy(json.dumps(json.loads(raw), separators=(",", ":"), ensure_ascii=False))
        return {"ok": True, "message": "Copied minified JSON"}
    if action == "text_translate":
        _wl_copy(raw)
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "translate", "open"])
        return {"ok": True, "message": "Opened Translate"}
    if action == "text_bottle":
        subprocess.Popen(["python3", str(qs_dir / "sea-bottle.py"), "cast", raw[:400]])
        return {"ok": True, "message": "Cast message in a bottle"}
    if action in ("note_add", "url_note"):
        notes_dir = home / ".config/sea-shell/notes"
        notes_dir.mkdir(parents=True, exist_ok=True)
        note_file = notes_dir / "Lens.md"
        stamp = dt.datetime.now().strftime("%Y-%m-%d %H:%M")
        with note_file.open("a", encoding="utf-8") as f:
            f.write(f"\n- [{stamp}] {raw}\n")
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "notes", "open"])
        return {"ok": True, "message": "Saved to Scratch Notes"}
    if action == "img_ocr":
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "translate", "ocr"])
        return {"ok": True, "message": "Started OCR"}
    if action == "img_pin":
        out = "/tmp/sea-shot-pin.png"
        subprocess.run(["sh", "-c", f"wl-paste --type image/png > {out}"], timeout=2.0)
        env = {**os.environ, "SEA_PIN_IMAGE": out}
        subprocess.Popen(["qs", "-p", str(qs_dir / "PinImage.qml")], env=env)
        return {"ok": True, "message": "Pinned image"}
    if action == "img_drop":
        out = f"/tmp/sea-lens-{int(dt.datetime.now().timestamp())}.png"
        subprocess.run(["sh", "-c", f"wl-paste --type image/png > {out}"], timeout=2.0)
        subprocess.Popen(["python3", str(qs_dir / "sea-dropzone.py"), "add", out])
        subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "dropzone", "open"])
        return {"ok": True, "message": "Staged image"}
    if action == "img_phone":
        out = f"/tmp/sea-lens-{int(dt.datetime.now().timestamp())}.png"
        subprocess.run(["sh", "-c", f"wl-paste --type image/png > {out}"], timeout=2.0)
        subprocess.Popen(["sh", str(qs_dir / "sea-phone.sh"), "send", out])
        return {"ok": True, "message": "Sent image to phone"}
    return {"ok": False, "message": f"Unknown action: {action}"}


def main() -> int:
    args = sys.argv[1:]
    if not args or args[0] == "inspect":
        text = args[1] if len(args) > 1 else (_read_wl(True) or _read_wl(False))
        print(json.dumps(inspect_text(text), ensure_ascii=False))
        return 0
    if args[0] == "run" and len(args) >= 2:
        act = args[1]
        raw = args[2] if len(args) > 2 else ""
        print(json.dumps(run_action(act, raw), ensure_ascii=False))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-lens.py inspect | run <action> <arg>"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
