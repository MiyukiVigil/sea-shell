#!/usr/bin/env python3
"""sea-shell — Navigator AI Sidebar backend (Ollama · Gemini · Claude).

Zero external Python dependencies (stdlib urllib only). Reads configuration from
~/.config/sea-shell/navigator.json with env fallbacks (GEMINI_API_KEY, ANTHROPIC_API_KEY,
OLLAMA_HOST).

Usage:
    sea-navigator.py config
    sea-navigator.py set-config '<json>'
    sea-navigator.py history
    sea-navigator.py clear-history
    sea-navigator.py context <clipboard|git|ports|notes|screen>
    sea-navigator.py ask          # reads JSON {messages, contexts} from stdin
    sea-navigator.py run-action '<json>'
    sea-navigator.py save-note    # appends stdin text to ScratchNotes
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

CFG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "sea-shell"
CFG_FILE = CFG_DIR / "navigator.json"
HIST_FILE = CFG_DIR / "navigator-history.json"
NOTES_FILE = CFG_DIR / "scratch-notes.md"
SCRIPTS_DIR = Path(__file__).resolve().parent

TILING_RECIPES = {"split50", "focus70", "docs30", "master", "dwindle", "center75", "pip"}
SOUNDSCAPE_PRESETS = {"rainy_study", "midnight_reef", "cozy_hearth", "deep_focus", "off"}
OPEN_PANELS = {
    "dashboard": ("dashboard", "toggle", "Dashboard"),
    "notes": ("notes", "toggle", "ScratchNotes"),
    "colors": ("colors", "toggle", "Color Studio"),
    "dropzone": ("dropzone", "toggle", "Drop Shelf"),
    "sessions": ("sessions", "toggle", "Sessions"),
    "tidemarks": ("tidemarks", "toggle", "Tide Marks"),
    "studio": ("studio", "toggle", "Music Studio"),
    "concert": ("concert", "toggle", "Concert Mode"),
    "standby": ("standby", "toggle", "StandBy Mode"),
    "arcade": ("arcade", "toggle", "Sea Arcade"),
    "focusreef": ("focusreef", "toggle", "Focus Reef"),
    "tiling": ("tiling", "toggle", "Tiling HUD"),
    "snap": ("snap", "toggle", "Snap Zones"),
    "clipboard": ("clipboard", "toggle", "Clipboard"),
}
ACTION_RE = re.compile(r"\[\[sea-action:(\{.*?\})\]\]", re.DOTALL)

DEFAULT_CFG = {
    "provider": "ollama",
    "model": "llama3.2",
    "ollama_url": "http://127.0.0.1:11434",
    "api_key": "",
}


def load_cfg() -> dict:
    cfg = dict(DEFAULT_CFG)
    try:
        raw = json.loads(CFG_FILE.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            cfg.update({k: raw[k] for k in DEFAULT_CFG if k in raw})
    except (OSError, json.JSONDecodeError):
        pass
    if os.environ.get("OLLAMA_HOST") and cfg["ollama_url"] == DEFAULT_CFG["ollama_url"]:
        cfg["ollama_url"] = os.environ["OLLAMA_HOST"].rstrip("/")
    return cfg


def save_cfg(patch: dict) -> dict:
    cfg = load_cfg()
    for k in DEFAULT_CFG:
        if k in patch and patch[k] is not None:
            cfg[k] = str(patch[k]).strip()
    CFG_DIR.mkdir(parents=True, exist_ok=True)
    CFG_FILE.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    try:
        os.chmod(CFG_FILE, 0o600)
    except OSError:
        pass
    return cfg


def load_history() -> list[dict]:
    try:
        raw = json.loads(HIST_FILE.read_text(encoding="utf-8"))
        if isinstance(raw, list):
            out = []
            for m in raw[-40:]:
                if isinstance(m, dict) and m.get("role") in ("user", "assistant") and isinstance(m.get("text"), str):
                    out.append({
                        "role": m["role"],
                        "text": m["text"],
                        "saved": bool(m.get("saved", False)),
                        "actions": m.get("actions") if isinstance(m.get("actions"), list) else [],
                    })
            return out
    except (OSError, json.JSONDecodeError):
        pass
    return []


def save_history(messages: list[dict]) -> None:
    try:
        CFG_DIR.mkdir(parents=True, exist_ok=True)
        trimmed = []
        for m in messages[-40:]:
            if not isinstance(m, dict):
                continue
            trimmed.append({
                "role": "assistant" if m.get("role") == "assistant" else "user",
                "text": str(m.get("text", ""))[:8000],
                "saved": bool(m.get("saved", False)),
                "actions": m.get("actions") if isinstance(m.get("actions"), list) else [],
            })
        tmp = HIST_FILE.with_suffix(".tmp")
        tmp.write_text(json.dumps(trimmed, indent=2), encoding="utf-8")
        tmp.replace(HIST_FILE)
    except OSError:
        pass


def describe_action(spec: dict) -> dict | None:
    if not isinstance(spec, dict):
        return None
    act = str(spec.get("action") or "").strip().lower()
    args = spec.get("args") if isinstance(spec.get("args"), dict) else {}
    if act == "tiling":
        recipe = str(args.get("recipe") or "").strip().lower()
        if recipe not in TILING_RECIPES:
            return None
        return {"action": "tiling", "args": {"recipe": recipe}, "label": f"Tile: {recipe}", "icon": "view_quilt"}
    if act == "soundscape":
        preset = str(args.get("preset") or "").strip().lower()
        if preset not in SOUNDSCAPE_PRESETS:
            return None
        pretty = "Stop soundscape" if preset == "off" else f"Soundscape: {preset.replace('_', ' ')}"
        return {"action": "soundscape", "args": {"preset": preset}, "label": pretty, "icon": "waves"}
    if act == "audio_scene":
        name = str(args.get("name") or "").strip()[:48]
        if not name:
            return None
        return {"action": "audio_scene", "args": {"name": name}, "label": f"Audio scene: {name}", "icon": "tune"}
    if act == "focus_reef":
        return {"action": "focus_reef", "args": {}, "label": "Toggle Focus Reef", "icon": "self_improvement"}
    if act == "open_panel":
        panel = str(args.get("panel") or "").strip().lower()
        if panel not in OPEN_PANELS:
            return None
        return {"action": "open_panel", "args": {"panel": panel}, "label": f"Open {OPEN_PANELS[panel][2]}", "icon": "open_in_new"}
    if act == "cove":
        ws = str(args.get("ws") or "").strip()
        name = str(args.get("name") or "").strip()[:24]
        icon = str(args.get("icon") or "workspaces").strip()[:32]
        if not ws.isdigit() or not name:
            return None
        return {"action": "cove", "args": {"ws": ws, "name": name, "icon": icon}, "label": f"Name WS {ws}: {name}", "icon": "sailing"}
    if act == "save_note":
        text = str(args.get("text") or "").strip()[:2000]
        if not text:
            return None
        return {"action": "save_note", "args": {"text": text}, "label": "Save to ScratchNotes", "icon": "note_add"}
    return None


def parse_actions(reply: str) -> tuple[str, list[dict]]:
    actions: list[dict] = []
    def _collect(match: re.Match) -> str:
        try:
            spec = json.loads(match.group(1))
            desc = describe_action(spec)
            if desc and len(actions) < 4:
                actions.append(desc)
        except json.JSONDecodeError:
            pass
        return ""
    cleaned = ACTION_RE.sub(_collect, reply).strip()
    return cleaned or reply.strip(), actions


def run_action(spec: dict) -> dict:
    desc = describe_action(spec)
    if not desc:
        return {"ok": False, "error": "Unsupported or invalid Navigator action"}
    act = desc["action"]
    args = desc["args"]
    try:
        if act == "tiling":
            script = SCRIPTS_DIR / "sea-tiling.sh"
            subprocess.Popen(["sh", str(script), args["recipe"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif act == "soundscape":
            script = SCRIPTS_DIR / "sea-soundscape.py"
            if not script.is_file():
                script = SCRIPTS_DIR.parent / "audio" / "sea-soundscape.py"
            subprocess.Popen(["python3", str(script), "preset", args["preset"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif act == "audio_scene":
            script = SCRIPTS_DIR / "sea-audio-scenes.py"
            subprocess.Popen(["python3", str(script), "apply-scene", args["name"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif act == "focus_reef":
            subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", "focusreef", "toggle"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif act == "open_panel":
            target, method, _ = OPEN_PANELS[args["panel"]]
            subprocess.Popen(["qs", "-c", "sea-shell", "ipc", "call", target, method], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif act == "cove":
            script = SCRIPTS_DIR / "sea-coves.py"
            subprocess.Popen(["python3", str(script), "set", args["ws"], args["name"], args["icon"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif act == "save_note":
            CFG_DIR.mkdir(parents=True, exist_ok=True)
            stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
            with NOTES_FILE.open("a", encoding="utf-8") as fh:
                fh.write(f"\n\n### Navigator ({stamp})\n{args['text']}\n")
        return {"ok": True, "label": desc["label"]}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def _ollama_models(url: str) -> list[str]:
    try:
        req = urllib.request.Request(f"{url.rstrip('/')}/api/tags", method="GET")
        with urllib.request.urlopen(req, timeout=2) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
            return [str(m.get("name")) for m in (data.get("models") or []) if m.get("name")][:12]
    except Exception:
        return []


def _http_json(url: str, payload: dict, headers: dict[str, str], timeout: int = 60) -> tuple[bool, dict | str]:
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        method="POST",
        headers={"Content-Type": "application/json", **headers},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return True, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")[:300]
        return False, f"HTTP {exc.code}: {body}"
    except Exception as exc:
        return False, str(exc)


def grab_context(kind: str) -> dict:
    if kind == "clipboard":
        if not shutil.which("wl-paste"):
            return {"ok": False, "error": "wl-paste not installed"}
        try:
            r = subprocess.run(["wl-paste", "--no-newline"], capture_output=True, text=True, timeout=2)
            txt = (r.stdout or "").strip()
            if not txt:
                return {"ok": False, "error": "Clipboard is empty"}
            return {"ok": True, "kind": "clipboard", "label": "Clipboard", "text": txt[:4000]}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}

    if kind == "git":
        # Check most recently modified git repo in ~/Documents or ~/Projects
        roots = [Path.home() / "Documents", Path.home() / "Projects", Path.home() / "src"]
        candidates: list[tuple[float, Path]] = []
        for rt in roots:
            if not rt.is_dir():
                continue
            for p in rt.iterdir():
                if (p / ".git").exists():
                    try:
                        candidates.append((p.stat().st_mtime, p))
                    except OSError:
                        pass
        if not candidates:
            return {"ok": False, "error": "No local git repo found"}
        candidates.sort(reverse=True)
        repo = candidates[0][1]
        try:
            st = subprocess.run(["git", "-C", str(repo), "status", "-sb"], capture_output=True, text=True, timeout=3).stdout
            df = subprocess.run(["git", "-C", str(repo), "diff", "--stat"], capture_output=True, text=True, timeout=3).stdout
            txt = f"Repo: {repo.name}\n{st.strip()}\n{df.strip()}".strip()
            return {"ok": True, "kind": "git", "label": f"Git · {repo.name}", "text": txt[:4000]}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}

    if kind == "ports":
        try:
            r = subprocess.run(["ss", "-tlnp"], capture_output=True, text=True, timeout=3)
            lines = [ln for ln in (r.stdout or "").splitlines() if "LISTEN" in ln][:20]
            if not lines:
                return {"ok": False, "error": "No listening ports found"}
            return {"ok": True, "kind": "ports", "label": "Localhost Ports", "text": "\n".join(lines)[:3000]}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}

    if kind == "notes":
        if not NOTES_FILE.is_file():
            return {"ok": False, "error": "ScratchNotes is empty"}
        txt = NOTES_FILE.read_text(encoding="utf-8", errors="replace").strip()
        if not txt:
            return {"ok": False, "error": "ScratchNotes is empty"}
        return {"ok": True, "kind": "notes", "label": "ScratchNotes", "text": txt[-3500:]}

    if kind == "screen":
        lines: list[str] = []
        geom = ""
        if shutil.which("hyprctl"):
            try:
                aw = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, timeout=2)
                w = json.loads(aw.stdout or "{}")
                if isinstance(w, dict) and (w.get("class") or w.get("title")):
                    ws_name = (w.get("workspace") or {}).get("name", "?")
                    lines.append(f"Active window: {w.get('class', '')} — {w.get('title', '')} (WS {ws_name})")
                    at = w.get("at") or []
                    sz = w.get("size") or []
                    if len(at) == 2 and len(sz) == 2 and sz[0] > 40 and sz[1] > 40:
                        geom = f"{int(at[0])},{int(at[1])} {int(sz[0])}x{int(sz[1])}"
            except Exception:
                pass
            try:
                cl = subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=2)
                clients = json.loads(cl.stdout or "[]")
                if isinstance(clients, list) and clients:
                    summary = [
                        f"WS {(c.get('workspace') or {}).get('id', '?')}: {c.get('class', '?')} — {str(c.get('title', ''))[:60]}"
                        for c in clients[:12]
                    ]
                    lines.append("Open windows:\n" + "\n".join(summary))
            except Exception:
                pass
        if geom and shutil.which("grim") and shutil.which("tesseract"):
            try:
                with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
                    png_path = tf.name
                try:
                    subprocess.run(["grim", "-g", geom, png_path], capture_output=True, timeout=2)
                    ocr = subprocess.run(["tesseract", png_path, "stdout", "--psm", "6"], capture_output=True, text=True, timeout=4)
                    ocr_txt = (ocr.stdout or "").strip()
                    if ocr_txt:
                        lines.append("Visible window text (OCR):\n" + ocr_txt[:2200])
                finally:
                    try:
                        os.unlink(png_path)
                    except OSError:
                        pass
            except Exception:
                pass
        if not lines:
            return {"ok": False, "error": "Could not inspect active window (hyprctl unavailable)"}
        return {"ok": True, "kind": "screen", "label": "Active Window", "text": "\n\n".join(lines)[:4000]}

    return {"ok": False, "error": f"unknown context kind: {kind}"}


def ask(payload: dict) -> dict:
    cfg = load_cfg()
    provider = cfg["provider"].lower()
    model = cfg["model"]
    messages = list(payload.get("messages") or [])
    contexts = list(payload.get("contexts") or [])

    sys_prompt = (
        "You are Navigator, the concise AI assistant built into sea-shell (Hyprland/Arch Linux). "
        "Keep answers crisp, practical, and easy to skim in a narrow desktop sidebar. "
        "When the user explicitly asks to perform a sea-shell desktop action, you may append one or more "
        "action tags on their own line using exact JSON: "
        "[[sea-action:{\"action\":\"tiling\",\"args\":{\"recipe\":\"split50|focus70|docs30|master|dwindle|center75|pip\"}}]], "
        "[[sea-action:{\"action\":\"soundscape\",\"args\":{\"preset\":\"rainy_study|midnight_reef|cozy_hearth|deep_focus|off\"}}]], "
        "[[sea-action:{\"action\":\"audio_scene\",\"args\":{\"name\":\"<scene>\"}}]], "
        "[[sea-action:{\"action\":\"focus_reef\",\"args\":{}}]], "
        "[[sea-action:{\"action\":\"open_panel\",\"args\":{\"panel\":\"dashboard|notes|colors|dropzone|sessions|tidemarks|studio|concert|standby|arcade|focusreef|tiling|snap|clipboard\"}}]], "
        "[[sea-action:{\"action\":\"cove\",\"args\":{\"ws\":\"1\",\"name\":\"Code\",\"icon\":\"terminal\"}}]], or "
        "[[sea-action:{\"action\":\"save_note\",\"args\":{\"text\":\"...\"}}]]. "
        "Only include action tags when the user asks to change or open something."
    )
    if contexts:
        ctx_blob = "\n\n".join(f"[{c.get('label', 'Context')}]\n{c.get('text', '')}" for c in contexts if c.get("text"))
        if ctx_blob:
            sys_prompt += "\n\nAttached desktop context:\n" + ctx_blob

    def _finish(raw_reply: str, prov: str, mdl: str) -> dict:
        clean_reply, actions = parse_actions(raw_reply or "(empty reply)")
        hist = list(messages) + [{"role": "assistant", "text": clean_reply, "saved": False, "actions": actions}]
        save_history(hist)
        return {"ok": True, "reply": clean_reply, "actions": actions, "provider": prov, "model": mdl}

    if provider == "ollama":
        url = f"{cfg['ollama_url'].rstrip('/')}/api/chat"
        ollama_msgs = [{"role": "system", "content": sys_prompt}] + [
            {"role": m.get("role", "user"), "content": str(m.get("text", ""))} for m in messages
        ]
        ok, res = _http_json(url, {"model": model, "messages": ollama_msgs, "stream": False}, {})
        if not ok:
            return {"ok": False, "error": f"Ollama error ({model}): {res}"}
        reply = ((res.get("message") or {}).get("content") or "").strip() if isinstance(res, dict) else ""
        return _finish(reply, provider, model)

    if provider == "gemini":
        key = cfg["api_key"] or os.environ.get("GEMINI_API_KEY", "").strip()
        if not key:
            return {"ok": False, "error": "Set a Gemini API key in Navigator settings or GEMINI_API_KEY"}
        mdl = model or "gemini-2.5-flash"
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{mdl}:generateContent?key={key}"
        contents = [
            {"role": "model" if m.get("role") == "assistant" else "user", "parts": [{"text": str(m.get("text", ""))}]}
            for m in messages
        ]
        body = {"systemInstruction": {"parts": [{"text": sys_prompt}]}, "contents": contents}
        ok, res = _http_json(url, body, {})
        if not ok:
            return {"ok": False, "error": f"Gemini error: {res}"}
        try:
            parts = res["candidates"][0]["content"]["parts"]
            reply = "".join(p.get("text", "") for p in parts).strip()
        except Exception:
            reply = ""
        return _finish(reply, provider, mdl)

    if provider == "claude":
        key = cfg["api_key"] or os.environ.get("ANTHROPIC_API_KEY", "").strip()
        if not key:
            return {"ok": False, "error": "Set an Anthropic API key in Navigator settings or ANTHROPIC_API_KEY"}
        mdl = model or "claude-sonnet-4-20250514"
        url = "https://api.anthropic.com/v1/messages"
        anth_msgs = [
            {"role": "assistant" if m.get("role") == "assistant" else "user", "content": str(m.get("text", ""))}
            for m in messages
        ]
        ok, res = _http_json(
            url,
            {"model": mdl, "max_tokens": 1024, "system": sys_prompt, "messages": anth_msgs},
            {"x-api-key": key, "anthropic-version": "2023-06-01"},
        )
        if not ok:
            return {"ok": False, "error": f"Claude error: {res}"}
        try:
            reply = "".join(b.get("text", "") for b in (res.get("content") or []) if b.get("type") == "text").strip()
        except Exception:
            reply = ""
        return _finish(reply, provider, mdl)

    return {"ok": False, "error": f"Unknown provider: {provider}"}


def main(argv: list[str]) -> int:
    cmd = argv[0] if argv else "config"
    if cmd == "config":
        cfg = load_cfg()
        out = {
            "ok": True,
            "provider": cfg["provider"],
            "model": cfg["model"],
            "ollama_url": cfg["ollama_url"],
            "has_key": bool(cfg["api_key"] or os.environ.get("GEMINI_API_KEY") or os.environ.get("ANTHROPIC_API_KEY")),
            "ollama_models": _ollama_models(cfg["ollama_url"]),
        }
        print(json.dumps(out))
        return 0
    if cmd == "set-config" and len(argv) >= 2:
        try:
            patch = json.loads(argv[1])
            cfg = save_cfg(patch if isinstance(patch, dict) else {})
            print(json.dumps({"ok": True, "provider": cfg["provider"], "model": cfg["model"], "ollama_url": cfg["ollama_url"], "has_key": bool(cfg["api_key"])}))
            return 0
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}))
            return 1
    if cmd == "history":
        print(json.dumps({"ok": True, "messages": load_history()}))
        return 0
    if cmd == "clear-history":
        try:
            if HIST_FILE.exists():
                HIST_FILE.unlink()
        except OSError:
            pass
        print(json.dumps({"ok": True}))
        return 0
    if cmd == "run-action" and len(argv) >= 2:
        try:
            spec = json.loads(argv[1])
            res = run_action(spec if isinstance(spec, dict) else {})
            print(json.dumps(res))
            return 0 if res.get("ok") else 1
        except Exception as exc:
            print(json.dumps({"ok": False, "error": str(exc)}))
            return 1
    if cmd == "context" and len(argv) >= 2:
        print(json.dumps(grab_context(argv[1])))
        return 0
    if cmd == "ask":
        raw = sys.stdin.read()
        try:
            payload = json.loads(raw) if raw.strip() else {}
        except json.JSONDecodeError:
            payload = {}
        print(json.dumps(ask(payload)))
        return 0
    if cmd == "save-note":
        txt = sys.stdin.read().strip()
        if not txt:
            print(json.dumps({"ok": False, "error": "empty text"}))
            return 1
        CFG_DIR.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now().strftime("%Y-%m-%d %H:%M")
        with NOTES_FILE.open("a", encoding="utf-8") as fh:
            fh.write(f"\n\n### Navigator ({stamp})\n{txt}\n")
        print(json.dumps({"ok": True, "path": str(NOTES_FILE)}))
        return 0
    print(json.dumps({"ok": False, "error": "usage: sea-navigator.py config|set-config|history|clear-history|context|ask|run-action|save-note"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
