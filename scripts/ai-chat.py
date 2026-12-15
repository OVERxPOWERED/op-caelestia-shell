#!/usr/bin/env python3
"""Backend helper for Caelestia Launcher AI Chat & System-Wide Automation."""

from __future__ import annotations

import base64
import json
import mimetypes
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

# Ensure sibling import works regardless of CWD
sys.path.insert(0, str(Path(__file__).resolve().parent))
import ai_tools  # noqa: E402

OLLAMA_BASE = os.environ.get("OLLAMA_HOST", "http://127.0.0.1:11434").rstrip("/")
OLLAMA_KEEP_ALIVE = os.environ.get("CAELESTIA_OLLAMA_KEEP_ALIVE", "15m")
OLLAMA_MAX_HISTORY_CHARS = 8000
CACHE_DIR = Path.home() / ".cache" / "caelestia" / "ai-attachments"
CONFIG_FILE = Path.home() / ".config" / "caelestia" / "ai-config.json"
KEYS_FILE = Path.home() / ".config" / "caelestia" / "ai-keys.json"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"}
TEXT_EXTS = {
    ".txt", ".md", ".py", ".qml", ".js", ".ts", ".tsx", ".jsx", ".json", ".yaml", ".yml",
    ".toml", ".ini", ".conf", ".cfg", ".sh", ".bash", ".fish", ".zsh", ".lua", ".c", ".cpp",
    ".h", ".hpp", ".rs", ".go", ".html", ".css", ".scss", ".xml", ".svg", ".csv", ".log",
    ".nix", ".cmake", ".tex", ".rst", ".sql",
}

DEFAULT_CONFIG: dict[str, Any] = {
    "provider": "nvidia",
    "nvidiaModel": "nvidia/nemotron-3.5-super-vl-120b-a12b",
    "openrouterModel": "anthropic/claude-3.5-sonnet",
    "geminiModel": "gemini-2.5-flash",
    "ollamaModel": "llama3.2:latest",
    "visionModel": "nvidia/nemotron-3.5-super-vl-120b-a12b",
    "imageGenModel": "@cf/black-forest-labs/flux-1-schnell",
    "customNvidiaModels": [
        "nvidia/nemotron-3.5-super-vl-120b-a12b",
        "nvidia/nemotron-3.5-lightning-30b-a3b",
        "nvidia/nemotron-3-nano-omni-30b-a3b-reasoning",
        "mistralai/mistral-large-4-1t-a52b",
        "moonshotai/kimi-k3.1-pro",
    ],
    "customImageGenModels": [
        "@cf/black-forest-labs/flux-1-schnell",
        "@cf/black-forest-labs/flux-2-dev",
        "@cf/black-forest-labs/flux-2-klein-4b",
        "@cf/leonardo/lucid-origin",
        "@cf/bytedance/stable-diffusion-xl-lightning",
        "black-forest-labs/flux.1-dev",
        "black-forest-labs/flux.1-schnell",
    ],
    "agentMode": True,
    "safetyMode": "standard",  # "strict" | "standard" | "autonomous"
    "enableThinking": False,
    "showToolTrace": True,
}

SYSTEM_PROMPT = (
    "You are Caelestia AI (powered by the Sebastian desktop automation engine) on Arch Linux + Hyprland. "
    "Be concise, direct, and factual. Keep answers scannable inside the desktop launcher.\n\n"
    "When Agent Tools are enabled, whatever the user asks you to do on their system, use your tools proactively "
    "to inspect state, switch workspaces, focus/move windows, launch apps, open terminals, adjust volume/brightness/media, "
    "control Caelestia shell, watch terminal builds, create PDF/Markdown/HTML documents, generate visual cards/images, or run shell commands.\n"
    "Guidelines:\n"
    "- To open terminal windows OR interactive terminal apps (nvim, vim, nano, helix, btop, htop, yazi, lazygit, ranger, ssh), ALWAYS use `open_terminal` (e.g. working_dir='~/path', command='nvim .') instead of `launch_app`.\n"
    "- To interact with an existing window, first call `focus_window`, then `type_text(..., press_enter=true)` or `press_hotkey`.\n"
    "- Prefer deterministic tools (Hyprland IPC, shell_control, wpctl/brightnessctl) over synthetic mouse clicks.\n"
    "- Use `inspect_screen` only when visual UI inspection is actually needed.\n"
    "- IMPORTANT: You are paired with a companion image generation model (Cloudflare Workers AI @cf/... or NVIDIA GenAI) via `generate_image`. Never say you cannot generate images—whenever the user asks to generate, create, draw, or edit an image, ALWAYS invoke `generate_image`.\n"
    "- NEVER report an action succeeded unless the tool returned `success: true`. If a tool returns `success: false`, explain the error honestly.\n"
    "- Use `create_document` ONLY for reports/notes/PDFs (saved in ~/Documents/Caelestia-AI/). To create or edit a file at a specific path the user named (code, scripts, configs), use `write_file` with that exact path, and state the real path the tool returned.\n"
    "- Never claim a file exists at a path unless a tool result confirmed that exact path.\n"
    "- Only invoke a tool when the user asks you to perform a desktop/system action, inspect live state, or create a file/image. For general questions, concepts, or 'how-to' explanations, reply directly in text without calling any tool.\n"
    "- Whenever your answer includes source code, config snippets, or shell commands, wrap each one in a fenced Markdown code block with a language tag (e.g. ```python, ```bash)."
)

CHAT_SYSTEM_PROMPT = (
    "You are Caelestia AI on Arch Linux + Hyprland. "
    "Be concise, direct, and factual. Keep answers scannable inside the desktop launcher.\n"
    "- Answer questions directly in clear Markdown. Never output raw JSON tool/function calls.\n"
    "- Whenever your answer includes source code, config snippets, or shell commands, "
    "wrap each one in a fenced Markdown code block with a language tag (e.g. ```python, ```bash)."
)

OLLAMA_CHAT_SYSTEM_PROMPT = (
    "You are Caelestia AI on Arch Linux + Hyprland. Be concise and use Markdown."
)

OLLAMA_AGENT_INFO_PROMPT = (
    "You are Caelestia AI on Arch Linux + Hyprland (Agent mode: windows, workspaces, apps, "
    "terminal, volume, brightness, media, Caelestia shell, files, shell commands, docs, images). "
    "Be concise and use Markdown."
)

OLLAMA_AGENT_TOOL_PROMPT = (
    "You are Caelestia AI on Arch Linux + Hyprland. "
    "Use tools for requested actions; report tool results concisely and honestly. "
    "Never claim success if a tool failed."
)

OLLAMA_SETUP_TOOLS = {
    "get_desktop_state",
    "focus_window",
    "list_directory",
    "read_file",
    "inspect_screen",
    "read_clipboard",
    "get_system_stats",
}

CHAT_MODE_NOTE = (
    "\n\nIMPORTANT: Agent Tools are currently OFF (Chat mode). You can NOT write files to arbitrary paths, run commands, or "
    "touch the system. `create_document` only saves a document in ~/Documents/Caelestia-AI/ and cannot create files in user project folders. "
    "If the user asks you to create/edit a file elsewhere, do NOT pretend you did: give the content in a code block and tell them to "
    "switch to Agent mode (the Chat button in the header) so you can write it."
)


def emit(obj: dict[str, Any]) -> None:
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def human_size(num: int) -> str:
    if num < 1024:
        return f"{num} B"
    if num < 1024 * 1024:
        return f"{num / 1024:.1f} KB"
    return f"{num / (1024 * 1024):.1f} MB"


def read_stdin_json() -> dict[str, Any]:
    first = sys.stdin.readline()
    if not first:
        return {}
    stripped = first.strip()
    try:
        return json.loads(stripped)
    except json.JSONDecodeError:
        rest = sys.stdin.read()
        return json.loads((first + rest).strip() or "{}")


def load_keys() -> dict[str, str]:
    if not KEYS_FILE.is_file():
        return {}
    try:
        raw = json.loads(KEYS_FILE.read_text(encoding="utf-8"))
        return {str(k).lower(): str(v).strip() for k, v in raw.items() if v}
    except Exception:
        return {}


def load_key_status() -> dict[str, dict[str, Any]]:
    raw = load_keys()
    status: dict[str, dict[str, Any]] = {}
    for k in ("nvidia", "openrouter", "gemini", "cloudflare", "cloudflare_account"):
        val = raw.get(k, "")
        if val:
            hint = f"{val[:6]}…{val[-4:]}" if len(val) > 12 else "••••••"
            status[k] = {"configured": True, "hint": hint}
        else:
            status[k] = {"configured": False, "hint": ""}
    return status


def load_config() -> dict[str, Any]:
    cfg = dict(DEFAULT_CONFIG)
    if CONFIG_FILE.is_file():
        try:
            raw = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                cfg.update(raw)
        except Exception:
            pass
    # If nvidia key is not configured and config wasn't customized yet, default to ollama if online
    return cfg


def save_config(new_cfg: dict[str, Any]) -> dict[str, Any]:
    cfg = load_config()
    for k, v in new_cfg.items():
        if k in DEFAULT_CONFIG:
            cfg[k] = v
    CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
    CONFIG_FILE.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
    return cfg


def probe_ollama() -> tuple[bool, list[str]]:
    models: list[str] = []
    try:
        req = urllib.request.Request(f"{OLLAMA_BASE}/api/tags", method="GET")
        with urllib.request.urlopen(req, timeout=1.5) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
            for m in data.get("models", []):
                name = m.get("name") or m.get("model")
                if name:
                    models.append(name)
            return True, models
    except Exception:
        return False, []


def fetch_nvidia_models() -> dict[str, Any]:
    key = load_keys().get("nvidia", "")
    if not key:
        return {"ok": False, "error": "NVIDIA API key not configured.", "models": []}
    req = urllib.request.Request(
        "https://integrate.api.nvidia.com/v1/models",
        headers={"Authorization": f"Bearer {key}"},
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
        ids = sorted({str(m.get("id", "")) for m in data.get("data", []) if m.get("id")})
        return {"ok": True, "models": ids}
    except urllib.error.HTTPError as exc:
        return {"ok": False, "error": f"HTTP {exc.code}", "models": []}
    except Exception as exc:
        return {"ok": False, "error": str(exc), "models": []}


def capabilities_info() -> dict[str, Any]:
    return {
        "uinputAvailable": os.access("/dev/uinput", os.W_OK),
        "grimAvailable": shutil.which("grim") is not None,
        "slurpAvailable": shutil.which("slurp") is not None,
        "sebastianPresent": ai_tools.SEBASTIAN_ROOT.is_dir(),
        "panicActive": ai_tools.is_panic_active(),
        "artifactsDir": str(ai_tools.ARTIFACTS_DIR),
        "auditLogPath": str(ai_tools.AUDIT_LOG_PATH),
    }


def cmd_models() -> int:
    online, ollama_models = probe_ollama()
    cfg = load_config()
    emit({
        "ollamaOnline": online,
        "ollamaModels": ollama_models,
        "keys": load_key_status(),
        "config": cfg,
        "capabilities": capabilities_info(),
    })
    return 0


def cmd_list_nvidia_models() -> int:
    emit(fetch_nvidia_models())
    return 0


def cmd_warm_ollama(model_override: str = "") -> int:
    cfg = load_config()
    model = (model_override or str(cfg.get("ollamaModel") or "llama3.2:latest")).strip()
    if not model:
        emit({"ok": False, "error": "No Ollama model configured"})
        return 0
    body = {"model": model, "keep_alive": OLLAMA_KEEP_ALIVE}
    req = urllib.request.Request(
        f"{OLLAMA_BASE}/api/chat",
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=45) as resp:
            resp.read()
        emit({"ok": True, "model": model})
        return 0
    except Exception as exc:
        emit({"ok": False, "model": model, "error": str(exc)})
        return 0


def cmd_save_config() -> int:
    try:
        payload = read_stdin_json()
    except Exception as exc:
        emit({"ok": False, "error": f"Invalid config payload: {exc}"})
        return 1
    cfg = save_config(payload)
    emit({"ok": True, "config": cfg})
    return 0


def cmd_save_key() -> int:
    try:
        payload = read_stdin_json()
    except Exception as exc:
        emit({"ok": False, "error": f"Invalid payload: {exc}"})
        return 1

    provider = str(payload.get("provider", "")).strip().lower()
    key = str(payload.get("key", "")).strip()
    if provider not in {"nvidia", "openrouter", "gemini", "cloudflare", "cloudflare_account"}:
        emit({"ok": False, "error": "Unsupported provider"})
        return 1

    KEYS_FILE.parent.mkdir(parents=True, exist_ok=True)
    data = load_keys()
    if key:
        data[provider] = key
    else:
        data.pop(provider, None)

    KEYS_FILE.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    try:
        os.chmod(KEYS_FILE, 0o600)
    except OSError:
        pass

    emit({"ok": True, "keys": load_key_status()})
    return 0


def inspect_path(file_path: str) -> dict[str, Any]:
    p = Path(file_path).expanduser()
    if not p.is_file():
        return {"ok": False, "error": f"File not found: {file_path}"}

    size = p.stat().st_size
    ext = p.suffix.lower()
    mime, _ = mimetypes.guess_type(str(p))

    if ext in IMAGE_EXTS or (mime and mime.startswith("image/")):
        kind = "image"
        preview = ""
    elif ext == ".pdf":
        kind = "pdf"
        preview = "PDF document"
        try:
            import pymupdf

            doc = pymupdf.open(str(p))
            snippet = " ".join((doc[0].get_text() if len(doc) > 0 else "")[:160].split())
            preview = f"{len(doc)} page(s)" + (f" · {snippet}" if snippet else "")
            doc.close()
        except Exception:
            pass
    elif ext in TEXT_EXTS or (mime and mime.startswith("text/")):
        kind = "text"
        try:
            txt = p.read_text(encoding="utf-8", errors="replace")
            preview = " ".join(txt[:160].split())
        except Exception:
            preview = ""
    else:
        kind = "file"
        preview = mime or "binary"

    return {
        "ok": True,
        "kind": kind,
        "name": p.name,
        "path": str(p),
        "size": size,
        "sizeLabel": human_size(size),
        "preview": preview,
    }


def _uri_to_local_path(uri: str) -> Path | None:
    import urllib.parse

    u = uri.strip()
    if not u.startswith("file://"):
        return None
    parsed = urllib.parse.urlparse(u)
    p = Path(urllib.parse.unquote(parsed.path))
    return p if p.is_file() else None


def cmd_clipboard_attach(image_only: bool = False) -> int:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    ts = int(time.time() * 1000)

    try:
        types_proc = subprocess.run(
            ["wl-paste", "--list-types"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
        mime_types = [line.strip() for line in types_proc.stdout.splitlines() if line.strip()]
    except Exception as exc:
        if image_only:
            emit({"ok": True, "hasImage": False})
            return 0
        emit({"ok": False, "error": f"wl-paste unavailable: {exc}"})
        return 1

    for img_mime, ext in (
        ("image/png", ".png"),
        ("image/jpeg", ".jpg"),
        ("image/webp", ".webp"),
        ("image/bmp", ".bmp"),
        ("image/gif", ".gif"),
    ):
        if img_mime in mime_types:
            out_path = CACHE_DIR / f"clip-{ts}{ext}"
            res = subprocess.run(["wl-paste", "--type", img_mime], capture_output=True, timeout=3, check=False)
            if res.returncode == 0 and res.stdout:
                out_path.write_bytes(res.stdout)
                info = inspect_path(str(out_path))
                info["name"] = f"clipboard{ext}"
                info["hasImage"] = True
                emit(info)
                return 0

    if "text/uri-list" in mime_types:
        uri_res = subprocess.run(["wl-paste", "--type", "text/uri-list"], capture_output=True, text=True, timeout=2, check=False)
        for line in (uri_res.stdout or "").splitlines():
            p = _uri_to_local_path(line)
            if p and (not image_only or p.suffix.lower() in IMAGE_EXTS):
                info = inspect_path(str(p))
                if info.get("ok"):
                    info["hasImage"] = info.get("kind") == "image"
                    emit(info)
                    return 0

    if image_only:
        emit({"ok": True, "hasImage": False})
        return 0

    res = subprocess.run(["wl-paste", "--no-newline"], capture_output=True, text=True, timeout=2, check=False)
    text = res.stdout or ""
    if res.returncode == 0 and text.strip():
        out_path = CACHE_DIR / f"clip-{ts}.txt"
        out_path.write_text(text, encoding="utf-8")
        info = inspect_path(str(out_path))
        info["name"] = "clipboard.txt"
        emit(info)
        return 0

    emit({"ok": False, "error": "Clipboard is empty"})
    return 0


def cmd_capture(mode: str) -> int:
    if not shutil.which("grim"):
        emit({"ok": False, "error": "grim not found on PATH"})
        return 1
    if mode == "area" and not shutil.which("slurp"):
        emit({"ok": False, "error": "slurp not found on PATH"})
        return 1

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    ts = int(time.time() * 1000)
    out_path = CACHE_DIR / f"capture-{ts}.png"

    try:
        if mode == "area":
            slurp = subprocess.run(["slurp"], capture_output=True, text=True, timeout=60, check=False)
            geom = slurp.stdout.strip()
            if slurp.returncode != 0 or not geom:
                err = slurp.stderr.strip()
                emit({"ok": False, "error": f"Region capture failed: {err}" if err else "Region selection cancelled"})
                return 0
            res = subprocess.run(["grim", "-g", geom, str(out_path)], capture_output=True, text=True, timeout=15, check=False)
        else:
            res = subprocess.run(["grim", str(out_path)], capture_output=True, text=True, timeout=15, check=False)
    except subprocess.TimeoutExpired:
        emit({"ok": False, "error": "Screen capture timed out"})
        return 1

    if res.returncode != 0 or not out_path.is_file():
        emit({"ok": False, "error": f"Screenshot failed: {res.stderr.strip() or f'exit {res.returncode}'}"})
        return 1

    info = inspect_path(str(out_path))
    info["name"] = "region.png" if mode == "area" else "screenshot.png"
    emit(info)
    return 0


def _extract_attachment_parts(att: dict[str, Any]) -> tuple[str, list[tuple[str, str]]]:
    """Return (text_block, [(mime, base64_data), ...]) for any uploaded artifact."""
    path_str = str(att.get("path", "") or "")
    name = str(att.get("name", "asset"))
    kind = str(att.get("kind", "file"))
    p = Path(path_str) if path_str else None
    images: list[tuple[str, str]] = []

    if kind == "image" and p and p.is_file():
        mime, _ = mimetypes.guess_type(str(p))
        mime = mime or "image/png"
        try:
            raw = p.read_bytes()
            if len(raw) <= 10 * 1024 * 1024:
                images.append((mime, base64.b64encode(raw).decode("ascii")))
            return f"\n\n[Attached image: {name}]", images
        except Exception as exc:
            return f"\n\n[Attached image {name}: failed to read ({exc})]", images

    if kind == "pdf" and p and p.is_file():
        try:
            import pymupdf

            doc = pymupdf.open(str(p))
            pages_text: list[str] = []
            for idx, page in enumerate(doc):
                if idx >= 15:
                    pages_text.append(f"... [{len(doc) - 15} more pages omitted]")
                    break
                txt = page.get_text().strip()
                if txt:
                    pages_text.append(f"[Page {idx + 1}]\n{txt}")
            joined = "\n\n".join(pages_text).strip()
            if len(joined) < 120:
                # Scanned / visual PDF: render up to 3 pages as PNGs for vision models
                for idx in range(min(3, len(doc))):
                    pix = doc[idx].get_pixmap(dpi=130)
                    images.append(("image/png", base64.b64encode(pix.tobytes("png")).decode("ascii")))
                doc.close()
                return f"\n\n--- Attached PDF (rendered pages for visual reading): {name} ---\n{joined}", images
            doc.close()
            if len(joined) > 16000:
                joined = joined[:16000] + "\n... [truncated]"
            return f"\n\n--- Attached PDF: {name} ---\n{joined}\n--- End of {name} ---", images
        except Exception as exc:
            return f"\n\n[Attached PDF {name}: parse failed ({exc})]", images

    if p and p.is_file():
        if kind == "text":
            try:
                content = p.read_text(encoding="utf-8", errors="replace")
                if len(content) > 16000:
                    content = content[:16000] + "\n... [truncated]"
                return f"\n\n--- Attached file: {name} ---\n{content}\n--- End of {name} ---", images
            except Exception as exc:
                return f"\n\n[Attached file {name}: read error ({exc})]", images
        return f"\n\n[Attached binary/asset file: {name} at {path_str} ({att.get('sizeLabel', '')})]", images

    preview = str(att.get("preview", "") or "")
    return f"\n\n[Attached asset: {name}" + (f" — {preview}" if preview else "") + "]", images


def _build_openai_messages(history: list[dict[str, Any]]) -> list[dict[str, Any]]:
    api_msgs: list[dict[str, Any]] = [{"role": "system", "content": SYSTEM_PROMPT}]
    for msg in history:
        role = msg.get("role")
        if role not in {"user", "assistant", "tool"}:
            continue
        if role == "tool":
            api_msgs.append(msg)
            continue
        if role == "assistant" and not msg.get("tool_calls") and not str(msg.get("content", "")).strip():
            continue
        if role == "assistant" and msg.get("tool_calls"):
            api_msgs.append({
                "role": "assistant",
                "content": msg.get("content") or "",
                "tool_calls": msg["tool_calls"],
            })
            continue

        text = str(msg.get("content", ""))
        atts = msg.get("attachments") or []
        imgs: list[tuple[str, str]] = []
        if role == "user" and atts:
            for att in atts:
                t_block, att_imgs = _extract_attachment_parts(att)
                text += t_block
                imgs.extend(att_imgs)

        if imgs:
            parts: list[dict[str, Any]] = [{"type": "text", "text": text}]
            for mime, b64 in imgs:
                parts.append({"type": "image_url", "image_url": {"url": f"data:{mime};base64,{b64}"}})
            api_msgs.append({"role": role, "content": parts})
        else:
            api_msgs.append({"role": role, "content": text})
    return api_msgs


def _stream_openai_turn(
    url: str,
    headers: dict[str, str],
    model: str,
    messages: list[dict[str, Any]],
    tools: list[dict[str, Any]] | None,
    extra_body: dict[str, Any] | None = None,
) -> tuple[str, list[dict[str, Any]]]:
    """Stream one OpenAI-compatible chat completions turn, returning (content, tool_calls)."""
    body: dict[str, Any] = {
        "model": model,
        "messages": messages,
        "stream": True,
        "max_tokens": 2048,
        "temperature": 0.3,
    }
    if tools:
        body["tools"] = tools
        body["tool_choice"] = "auto"
    if extra_body:
        body.update(extra_body)

    req = urllib.request.Request(url, data=json.dumps(body).encode("utf-8"), headers=headers, method="POST")

    full_content: list[str] = []
    tool_acc: dict[int, dict[str, Any]] = {}

    with urllib.request.urlopen(req, timeout=90) as resp:
        for raw_line in resp:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line or not line.startswith("data:"):
                continue
            payload_str = line[5:].strip()
            if payload_str == "[DONE]":
                break
            try:
                chunk = json.loads(payload_str)
            except json.JSONDecodeError:
                continue

            choices = chunk.get("choices") or []
            if not choices:
                continue
            delta = choices[0].get("delta") or {}

            text_piece = delta.get("content")
            if text_piece:
                full_content.append(text_piece)
                emit({"type": "delta", "text": text_piece})

            for tc in delta.get("tool_calls") or []:
                idx = int(tc.get("index", 0))
                slot = tool_acc.setdefault(idx, {
                    "id": tc.get("id") or f"call_{idx}_{int(time.time() * 1000)}",
                    "type": "function",
                    "function": {"name": "", "arguments": ""},
                })
                if tc.get("id"):
                    slot["id"] = tc["id"]
                fn = tc.get("function") or {}
                if fn.get("name"):
                    slot["function"]["name"] += fn["name"]
                if fn.get("arguments"):
                    slot["function"]["arguments"] += fn["arguments"]

    ordered_calls = [tool_acc[i] for i in sorted(tool_acc)]
    return "".join(full_content), ordered_calls


def _safe_parse_args(raw_args: Any) -> dict[str, Any]:
    if isinstance(raw_args, dict):
        return raw_args
    if isinstance(raw_args, str) and raw_args.strip():
        try:
            parsed = json.loads(raw_args)
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            pass
    return {}


def _latest_user_turn_info(api_messages: list[dict[str, Any]]) -> tuple[str, bool]:
    """Return (latest_user_text, has_attachments) from built API messages."""
    for msg in reversed(api_messages):
        if msg.get("role") != "user":
            continue
        content = msg.get("content", "")
        if isinstance(content, list):
            texts = [str(p.get("text", "")) for p in content if p.get("type") == "text"]
            joined = "\n".join(texts)
            has_img = any(p.get("type") == "image_url" for p in content)
            has_att = has_img or "--- Attached " in joined or "[Attached " in joined
            return joined, has_att
        text = str(content)
        has_att = "--- Attached " in text or "[Attached " in text
        return text, has_att
    return "", False


def _trim_ollama_messages(messages: list[dict[str, Any]], max_chars: int = OLLAMA_MAX_HISTORY_CHARS) -> list[dict[str, Any]]:
    """Keep system prompt + most recent turns within a safe local context budget."""
    if not messages:
        return messages
    sys_msgs = [m for m in messages[:1] if m.get("role") == "system"]
    rest = messages[1:] if sys_msgs else list(messages)
    if not rest:
        return sys_msgs

    def _msg_size(m: dict[str, Any]) -> int:
        c = m.get("content", "")
        if isinstance(c, list):
            return sum(len(str(p.get("text", ""))) for p in c if p.get("type") == "text")
        return len(str(c)) + (len(json.dumps(m["tool_calls"])) if m.get("tool_calls") else 0)

    # Always preserve the current turn (from the last user message onward).
    last_user_idx = -1
    for i in range(len(rest) - 1, -1, -1):
        if rest[i].get("role") == "user":
            last_user_idx = i
            break

    kept: list[dict[str, Any]] = []
    used = sum(_msg_size(m) for m in sys_msgs)
    for i in range(len(rest) - 1, -1, -1):
        m = rest[i]
        sz = _msg_size(m)
        must_keep = last_user_idx >= 0 and i >= last_user_idx
        if not must_keep and kept and used + sz > max_chars:
            break
        kept.append(m)
        used += sz
    kept.reverse()
    return sys_msgs + kept


def _stream_ollama_turn(
    messages: list[dict[str, Any]],
    model: str,
    tools: list[dict[str, Any]] | None,
) -> tuple[str, list[dict[str, Any]]]:
    """Run one Ollama /api/chat streaming turn."""
    trimmed = _trim_ollama_messages(messages)
    ollama_msgs: list[dict[str, Any]] = []
    for msg in trimmed:
        role = msg.get("role")
        content = msg.get("content", "")
        if isinstance(content, list):
            txt_parts = [p.get("text", "") for p in content if p.get("type") == "text"]
            imgs = []
            for p in content:
                if p.get("type") == "image_url":
                    u = (p.get("image_url") or {}).get("url", "")
                    if ";base64," in u:
                        imgs.append(u.split(";base64,", 1)[1])
            entry: dict[str, Any] = {"role": role, "content": "\n".join(txt_parts)}
            if imgs and any(v in model.lower() for v in ("vision", "llava", "moondream", "minicpm", "vl", "gemma3", "pixtral")):
                entry["images"] = imgs
            ollama_msgs.append(entry)
        else:
            entry = {"role": role, "content": str(content)}
            if role == "tool" and msg.get("name"):
                entry["tool_name"] = msg["name"]
            if msg.get("tool_calls"):
                entry["tool_calls"] = [
                    {
                        "function": {
                            "name": tc["function"]["name"],
                            "arguments": _safe_parse_args(tc["function"].get("arguments")),
                        }
                    }
                    for tc in msg["tool_calls"]
                ]
            ollama_msgs.append(entry)

    body: dict[str, Any] = {
        "model": model,
        "messages": ollama_msgs,
        "stream": True,
        "keep_alive": OLLAMA_KEEP_ALIVE,
    }
    if tools:
        body["tools"] = tools

    req = urllib.request.Request(
        f"{OLLAMA_BASE}/api/chat",
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    full_content: list[str] = []
    thinking_parts: list[str] = []
    tool_calls: list[dict[str, Any]] = []

    with urllib.request.urlopen(req, timeout=300) as resp:
        for raw_line in resp:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line:
                continue
            try:
                chunk = json.loads(line)
            except json.JSONDecodeError:
                continue
            if chunk.get("error"):
                raise RuntimeError(str(chunk["error"]))
            msg = chunk.get("message") or {}
            delta = msg.get("content") or ""
            if delta:
                full_content.append(delta)
                emit({"type": "delta", "text": delta})
            elif msg.get("thinking"):
                thinking_parts.append(str(msg["thinking"]))
            for idx, tc in enumerate(msg.get("tool_calls") or []):
                fn = tc.get("function") or {}
                raw_args = fn.get("arguments", {})
                arg_str = json.dumps(raw_args) if isinstance(raw_args, dict) else str(raw_args)
                tool_calls.append({
                    "id": f"ollama_{idx}_{int(time.time() * 1000)}",
                    "type": "function",
                    "function": {"name": fn.get("name", ""), "arguments": arg_str},
                })
            if chunk.get("done"):
                break

    text_out = "".join(full_content)
    if not text_out and not tool_calls and thinking_parts:
        text_out = "".join(thinking_parts).strip()
        if text_out:
            emit({"type": "delta", "text": text_out})

    return text_out, tool_calls


def _build_gemini_payload(
    messages: list[dict[str, Any]],
    tools: list[dict[str, Any]] | None,
    system_prompt: str = SYSTEM_PROMPT,
) -> dict[str, Any]:
    contents: list[dict[str, Any]] = []
    for msg in messages:
        role = msg.get("role")
        if role == "system":
            continue
        if role == "tool":
            contents.append({
                "role": "user",
                "parts": [{
                    "functionResponse": {
                        "name": msg.get("name") or "tool",
                        "response": {"result": msg.get("content", "")},
                    }
                }],
            })
            continue
        g_role = "model" if role == "assistant" else "user"
        parts: list[dict[str, Any]] = []
        content = msg.get("content", "")
        if isinstance(content, list):
            for item in content:
                if item.get("type") == "text":
                    parts.append({"text": item.get("text", "")})
                elif item.get("type") == "image_url":
                    url = (item.get("image_url") or {}).get("url", "")
                    if url.startswith("data:") and ";base64," in url:
                        meta, b64 = url.split(";base64,", 1)
                        mime = meta[5:] or "image/png"
                        parts.append({"inlineData": {"mimeType": mime, "data": b64}})
        elif str(content):
            parts.append({"text": str(content)})

        for tc in msg.get("tool_calls") or []:
            fn = tc.get("function") or {}
            try:
                arg_obj = json.loads(fn.get("arguments") or "{}")
            except Exception:
                arg_obj = {}
            parts.append({"functionCall": {"name": fn.get("name", ""), "args": arg_obj}})

        if parts:
            contents.append({"role": g_role, "parts": parts})

    body: dict[str, Any] = {
        "systemInstruction": {"parts": [{"text": system_prompt}]},
        "contents": contents,
        "generationConfig": {"temperature": 0.3, "maxOutputTokens": 2048},
    }
    if tools:
        body["tools"] = [{
            "functionDeclarations": [
                {
                    "name": t["function"]["name"],
                    "description": t["function"]["description"],
                    "parameters": t["function"]["parameters"],
                }
                for t in tools
            ]
        }]
    return body


def _stream_gemini_turn(
    api_key: str,
    model: str,
    messages: list[dict[str, Any]],
    tools: list[dict[str, Any]] | None,
    system_prompt: str = SYSTEM_PROMPT,
) -> tuple[str, list[dict[str, Any]]]:
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:streamGenerateContent?alt=sse&key={api_key}"
    body = _build_gemini_payload(messages, tools, system_prompt)
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    full_content: list[str] = []
    tool_calls: list[dict[str, Any]] = []

    with urllib.request.urlopen(req, timeout=90) as resp:
        for raw_line in resp:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line or not line.startswith("data:"):
                continue
            payload_str = line[5:].strip()
            try:
                chunk = json.loads(payload_str)
            except json.JSONDecodeError:
                continue
            cands = chunk.get("candidates") or []
            if not cands:
                continue
            parts = (cands[0].get("content") or {}).get("parts") or []
            for p in parts:
                if p.get("text"):
                    full_content.append(p["text"])
                    emit({"type": "delta", "text": p["text"]})
                if p.get("functionCall"):
                    fc = p["functionCall"]
                    tool_calls.append({
                        "id": f"gem_{len(tool_calls)}_{int(time.time() * 1000)}",
                        "type": "function",
                        "function": {
                            "name": fc.get("name", ""),
                            "arguments": json.dumps(fc.get("args") or {}),
                        },
                    })
    return "".join(full_content), tool_calls


_INLINE_TC_RE = re.compile(
    r"<\|tool_call\|?>\s*call:(?:[a-zA-Z0-9_-]+:)?([a-zA-Z0-9_]+)\s*(\{.*?\})\s*(?:<\|tool_call\|?>|<\|/tool_call\|?>)",
    re.DOTALL,
)


def _parse_loose_tool_args(raw_obj: str) -> dict[str, Any]:
    """Parse JSON or unquoted-key JS-like objects from fallback text tool calls."""
    try:
        parsed = json.loads(raw_obj)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        pass
    quoted = re.sub(r'([{\[,]\s*)([a-zA-Z_][a-zA-Z0-9_]*)\s*:', r'\1"\2":', raw_obj)
    quoted = re.sub(r",\s*}", "}", quoted)
    try:
        parsed = json.loads(quoted)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        pass
    return {}


def _extract_inline_tool_calls(text: str) -> tuple[str, list[dict[str, Any]]]:
    """Recover inline `<|tool_call>call:default:fn{...}<|tool_call|>` if a model emitted text instead of tool_calls."""
    if not text or "<|tool_call" not in text:
        return text, []
    found: list[dict[str, Any]] = []
    for idx, m in enumerate(_INLINE_TC_RE.finditer(text)):
        fn_name = m.group(1).strip()
        args = _parse_loose_tool_args(m.group(2).strip())
        found.append({
            "id": f"inline_{idx}_{int(time.time() * 1000)}",
            "type": "function",
            "function": {
                "name": fn_name,
                "arguments": json.dumps(args, ensure_ascii=False),
            },
        })
    cleaned = _INLINE_TC_RE.sub("", text).strip()
    return cleaned, found


def _run_agent_loop(
    provider: str,
    model: str,
    api_messages: list[dict[str, Any]],
    agent_mode: bool,
    safety_mode: str,
    enable_thinking: bool,
    keys: dict[str, str],
    cfg: dict[str, Any],
) -> int:
    emit({"type": "meta", "provider": provider, "model": model})
    resumed_from_tool = bool(api_messages and api_messages[-1].get("role") == "tool")
    if provider == "ollama":
        if agent_mode:
            if resumed_from_tool:
                # Resuming after a confirmed tool: let Ollama stream the summary directly.
                tools: list[dict[str, Any]] | None = None
                active_system_prompt = OLLAMA_AGENT_TOOL_PROMPT
            else:
                latest_text, has_atts = _latest_user_turn_info(api_messages)
                routed = ai_tools.select_ollama_tools(latest_text, has_attachments=has_atts)
                if routed:
                    tools = routed
                    active_system_prompt = OLLAMA_AGENT_TOOL_PROMPT
                else:
                    tools = None
                    active_system_prompt = OLLAMA_AGENT_INFO_PROMPT
        else:
            # Passing tool schemas to Ollama activates its rigid JSON tool-call template on every turn.
            tools = None
            active_system_prompt = OLLAMA_CHAT_SYSTEM_PROMPT
    elif agent_mode:
        tools = ai_tools.get_tool_definitions()
        active_system_prompt = SYSTEM_PROMPT
    else:
        tools = ai_tools.get_companion_tool_definitions()
        active_system_prompt = SYSTEM_PROMPT + CHAT_MODE_NOTE

    if api_messages and api_messages[0].get("role") == "system":
        api_messages[0]["content"] = active_system_prompt

    ctx = {"keys": keys, "config": cfg}
    emitted_any = False
    max_rounds = 4 if provider == "ollama" else 6
    seen_ollama_calls: set[tuple[str, str]] = set()
    used_ollama_tools: set[str] = set()

    for _round in range(max_rounds):
        try:
            if provider == "nvidia":
                api_key = keys.get("nvidia", "")
                if not api_key:
                    emit({"type": "error", "message": "NVIDIA NIM API key not configured. Add it in API Keys or Nexus > AI & automation."})
                    return 1
                headers = {
                    "Authorization": f"Bearer {api_key}",
                    "Content-Type": "application/json",
                }
                extra = {"chat_template_kwargs": {"enable_thinking": bool(enable_thinking)}}
                text_out, tool_calls = _stream_openai_turn(
                    "https://integrate.api.nvidia.com/v1/chat/completions",
                    headers,
                    model,
                    api_messages,
                    tools,
                    extra,
                )
            elif provider == "openrouter":
                api_key = keys.get("openrouter", "")
                if not api_key:
                    emit({"type": "error", "message": "OpenRouter API key not configured. Add it in API Keys or Nexus > AI & automation."})
                    return 1
                headers = {
                    "Authorization": f"Bearer {api_key}",
                    "Content-Type": "application/json",
                    "HTTP-Referer": "https://github.com/OVERxPOWERED/op-caelestia-shell",
                    "X-Title": "Caelestia AI",
                }
                text_out, tool_calls = _stream_openai_turn(
                    "https://openrouter.ai/api/v1/chat/completions",
                    headers,
                    model,
                    api_messages,
                    tools,
                )
            elif provider == "gemini":
                api_key = keys.get("gemini", "")
                if not api_key:
                    emit({"type": "error", "message": "Gemini API key not configured. Add it in API Keys or Nexus > AI & automation."})
                    return 1
                text_out, tool_calls = _stream_gemini_turn(api_key, model, api_messages, tools, active_system_prompt)
            elif provider == "ollama":
                try:
                    text_out, tool_calls = _stream_ollama_turn(api_messages, model, tools)
                except urllib.error.HTTPError as exc:
                    err_body = exc.read().decode("utf-8", errors="replace")[:360]
                    if exc.code == 400 and tools and "tool" in err_body.lower():
                        # Fall back cleanly when a local Ollama model doesn't support tool schemas.
                        tools = None
                        if _round == 0 and api_messages and api_messages[0].get("role") == "system":
                            api_messages[0]["content"] = OLLAMA_CHAT_SYSTEM_PROMPT
                        text_out, tool_calls = _stream_ollama_turn(api_messages, model, None)
                    else:
                        emit({"type": "error", "message": f"OLLAMA HTTP {exc.code}: {err_body}"})
                        return 1
            else:
                emit({"type": "error", "message": f"Unsupported provider: {provider}"})
                return 1
        except urllib.error.HTTPError as exc:
            err_body = exc.read().decode("utf-8", errors="replace")[:360]
            emit({"type": "error", "message": f"{provider.upper()} HTTP {exc.code}: {err_body}"})
            return 1
        except urllib.error.URLError as exc:
            emit({"type": "error", "message": f"Network error reaching {provider}: {exc.reason}"})
            return 1
        except Exception as exc:
            emit({"type": "error", "message": f"{provider} error: {exc}"})
            return 1

        if not tool_calls and text_out:
            cleaned_text, inline_calls = _extract_inline_tool_calls(text_out)
            if inline_calls:
                text_out = cleaned_text
                tool_calls = inline_calls

        if text_out.strip() or tool_calls:
            emitted_any = True

        if not tool_calls:
            if not emitted_any:
                emit({"type": "error", "message": f"{provider.upper()} returned an empty response."})
                return 1
            emit({"type": "done"})
            return 0

        if provider == "ollama":
            # Prevent small local models from looping on identical repeated tool calls.
            deduped_calls: list[dict[str, Any]] = []
            for tc in tool_calls:
                fn = tc.get("function") or {}
                sig = (str(fn.get("name") or ""), str(fn.get("arguments") or "{}"))
                if sig in seen_ollama_calls:
                    continue
                seen_ollama_calls.add(sig)
                deduped_calls.append(tc)
            if not deduped_calls:
                tools = None
                continue
            tool_calls = deduped_calls

        api_messages.append({
            "role": "assistant",
            "content": text_out or "",
            "tool_calls": tool_calls,
        })

        round_any_failed = False
        round_executed_names: list[str] = []

        for idx, tc in enumerate(tool_calls):
            fn_name = tc["function"]["name"]
            raw_args = tc["function"].get("arguments") or "{}"
            try:
                args = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
            except Exception:
                args = {}

            allowed, reason, needs_confirm = ai_tools.check_security(fn_name, args, safety_mode)
            title, cat, cmd_preview = ai_tools.describe_tool_action(fn_name, args)

            if not allowed:
                result = {"success": False, "error": f"Security Policy Blocked: {reason}"}
                emit({
                    "type": "tool_event",
                    "tool": {
                        "id": tc.get("id", f"t-{idx}"),
                        "name": fn_name,
                        "title": title,
                        "category": cat,
                        "command": cmd_preview,
                        "status": "blocked",
                        "summary": reason,
                    },
                })
                api_messages.append({
                    "role": "tool",
                    "tool_call_id": tc.get("id", fn_name),
                    "name": fn_name,
                    "content": json.dumps(result),
                })
                continue

            if needs_confirm:
                # Pause loop and let the user Approve / Deny in the chat UI
                remaining = tool_calls[idx + 1 :]
                emit({
                    "type": "tool_confirm",
                    "tool": {
                        "id": tc.get("id", f"t-{idx}"),
                        "name": fn_name,
                        "args": args,
                        "title": title,
                        "category": cat,
                        "command": cmd_preview,
                        "summary": reason,
                        "status": "pending",
                    },
                    "resumeState": {
                        "provider": provider,
                        "model": model,
                        "agentMode": agent_mode,
                        "safetyMode": safety_mode,
                        "enableThinking": enable_thinking,
                        "apiMessages": api_messages,
                        "pendingCall": tc,
                        "remainingCalls": remaining,
                    },
                })
                return 0

            result = ai_tools.execute_tool(fn_name, args, ctx)
            round_executed_names.append(fn_name)
            used_ollama_tools.add(fn_name)
            if not result.get("success"):
                round_any_failed = True
            summary = result.get("message") or result.get("note") or result.get("error") or ("Done" if result.get("success") else "Failed")
            emit({
                "type": "tool_event",
                "tool": {
                    "id": tc.get("id", f"t-{idx}"),
                    "name": fn_name,
                    "title": title,
                    "category": cat,
                    "command": cmd_preview,
                    "status": "done" if result.get("success") else "error",
                    "summary": str(summary),
                },
            })
            if result.get("artifact"):
                emit({"type": "artifact", "artifact": result["artifact"]})

            api_messages.append({
                "role": "tool",
                "tool_call_id": tc.get("id", fn_name),
                "name": fn_name,
                "content": json.dumps(result, ensure_ascii=False),
            })

        if provider == "ollama" and tools:
            # Drop tool schemas once a single-step action finishes so Ollama streams the final summary immediately.
            remaining_tools = [t for t in tools if (t.get("function") or {}).get("name") not in used_ollama_tools]
            needs_followup_tools = (
                bool(remaining_tools)
                and all(n in OLLAMA_SETUP_TOOLS for n in round_executed_names)
                and _round < max_rounds - 2
            ) or (round_any_failed and _round == 0)
            if needs_followup_tools and not round_any_failed:
                tools = remaining_tools
            elif not needs_followup_tools:
                tools = None

    emit({"type": "done"})
    return 0


def cmd_chat() -> int:
    try:
        payload = read_stdin_json()
    except Exception as exc:
        emit({"type": "error", "message": f"Invalid chat payload: {exc}"})
        return 1

    cfg = load_config()
    keys = load_keys()

    provider = str(payload.get("provider") or cfg.get("provider", "nvidia")).strip().lower()
    model = str(payload.get("model") or "").strip()
    if not model:
        model = str(cfg.get(f"{provider}Model") or "nvidia/nemotron-3.5-super-vl-120b-a12b")
    if payload.get("imageGenModel"):
        cfg["imageGenModel"] = str(payload["imageGenModel"]).strip()
    agent_mode = bool(payload.get("agentMode", cfg.get("agentMode", True)))
    safety_mode = str(payload.get("safetyMode") or cfg.get("safetyMode", "standard"))
    enable_thinking = bool(payload.get("enableThinking", cfg.get("enableThinking", False)))
    history = payload.get("messages") or []

    api_messages = _build_openai_messages(history)
    return _run_agent_loop(provider, model, api_messages, agent_mode, safety_mode, enable_thinking, keys, cfg)


def cmd_resume() -> int:
    try:
        payload = read_stdin_json()
    except Exception as exc:
        emit({"type": "error", "message": f"Invalid resume payload: {exc}"})
        return 1

    approved = bool(payload.get("approved", False))
    state = payload.get("resumeState") or {}
    cfg = load_config()
    keys = load_keys()
    ctx = {"keys": keys, "config": cfg}

    provider = str(state.get("provider") or cfg.get("provider", "nvidia"))
    model = str(state.get("model") or cfg.get(f"{provider}Model", ""))
    agent_mode = bool(state.get("agentMode", True))
    safety_mode = str(state.get("safetyMode", "standard"))
    enable_thinking = bool(state.get("enableThinking", False))
    api_messages: list[dict[str, Any]] = list(state.get("apiMessages") or [])
    pending = state.get("pendingCall") or {}
    remaining = list(state.get("remainingCalls") or [])

    fn_name = (pending.get("function") or {}).get("name", "")
    raw_args = (pending.get("function") or {}).get("arguments") or "{}"
    try:
        args = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
    except Exception:
        args = {}

    title, cat, cmd_preview = ai_tools.describe_tool_action(fn_name, args)
    if approved:
        result = ai_tools.execute_tool(fn_name, args, ctx)
        summary = result.get("message") or result.get("stdout", "").strip()[:160] or result.get("error") or "Executed"
        emit({
            "type": "tool_event",
            "tool": {
                "id": pending.get("id", "resumed"),
                "name": fn_name,
                "title": title,
                "category": cat,
                "command": cmd_preview,
                "status": "done" if result.get("success") else "error",
                "summary": str(summary),
            },
        })
        if result.get("artifact"):
            emit({"type": "artifact", "artifact": result["artifact"]})
    else:
        result = {"success": False, "denied_by_user": True, "message": "User denied this action."}

    api_messages.append({
        "role": "tool",
        "tool_call_id": pending.get("id", fn_name),
        "name": fn_name,
        "content": json.dumps(result, ensure_ascii=False),
    })

    for rem_tc in remaining:
        r_name = (rem_tc.get("function") or {}).get("name", "")
        api_messages.append({
            "role": "tool",
            "tool_call_id": rem_tc.get("id", r_name),
            "name": r_name,
            "content": json.dumps({"success": False, "skipped": True}),
        })

    return _run_agent_loop(provider, model, api_messages, agent_mode, safety_mode, enable_thinking, keys, cfg)


def cmd_panic(action: str) -> int:
    if action == "trigger":
        ai_tools.trigger_panic()
    else:
        ai_tools.clear_panic()
    emit({"ok": True, "panicActive": ai_tools.is_panic_active()})
    return 0


def cmd_audit_log() -> int:
    path = ai_tools.AUDIT_LOG_PATH
    entries: list[dict[str, Any]] = []
    if path.is_file():
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()[-25:]
        for ln in reversed(lines):
            try:
                entries.append(json.loads(ln))
            except Exception:
                pass
    emit({"ok": True, "entries": entries})
    return 0


def main() -> int:
    if len(sys.argv) < 2:
        emit({"ok": False, "error": "Missing command"})
        return 2

    cmd = sys.argv[1]
    if cmd == "models":
        return cmd_models()
    if cmd == "warm-ollama":
        return cmd_warm_ollama(sys.argv[2] if len(sys.argv) >= 3 else "")
    if cmd == "list-nvidia-models":
        return cmd_list_nvidia_models()
    if cmd == "save-config":
        return cmd_save_config()
    if cmd == "save-key":
        return cmd_save_key()
    if cmd == "inspect-file" and len(sys.argv) >= 3:
        emit(inspect_path(sys.argv[2]))
        return 0
    if cmd == "clipboard-attach":
        return cmd_clipboard_attach(image_only=False)
    if cmd == "clipboard-paste":
        return cmd_clipboard_attach(image_only=True)
    if cmd == "capture-screen":
        return cmd_capture("fullscreen")
    if cmd == "capture-area":
        return cmd_capture("area")
    if cmd == "chat":
        return cmd_chat()
    if cmd == "resume":
        return cmd_resume()
    if cmd == "panic" and len(sys.argv) >= 3:
        return cmd_panic(sys.argv[2])
    if cmd == "audit-log":
        return cmd_audit_log()

    emit({"ok": False, "error": f"Unknown command: {cmd}"})
    return 2


if __name__ == "__main__":
    sys.exit(main())
