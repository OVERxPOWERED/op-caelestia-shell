#!/usr/bin/env python3
"""Backend helper for Caelestia Launcher AI Chat (Phase 1 interactive UI + Ollama live)."""

from __future__ import annotations

import base64
import json
import mimetypes
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

OLLAMA_BASE = os.environ.get("OLLAMA_HOST", "http://127.0.0.1:11434").rstrip("/")
CACHE_DIR = Path.home() / ".cache" / "caelestia" / "ai-attachments"
KEYS_FILE = Path.home() / ".config" / "caelestia" / "ai-keys.json"

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp"}
TEXT_EXTS = {
    ".txt", ".md", ".py", ".qml", ".js", ".ts", ".tsx", ".jsx", ".json", ".yaml", ".yml",
    ".toml", ".ini", ".conf", ".cfg", ".sh", ".bash", ".fish", ".zsh", ".lua", ".c", ".cpp",
    ".h", ".hpp", ".rs", ".go", ".html", ".css", ".scss", ".xml", ".svg", ".csv", ".log",
    ".nix", ".cmake",
}


def emit(obj: dict) -> None:
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def human_size(num: int) -> str:
    if num < 1024:
        return f"{num} B"
    if num < 1024 * 1024:
        return f"{num / 1024:.1f} KB"
    return f"{num / (1024 * 1024):.1f} MB"


def cmd_models() -> int:
    models: list[str] = []
    online = False
    try:
        req = urllib.request.Request(f"{OLLAMA_BASE}/api/tags", method="GET")
        with urllib.request.urlopen(req, timeout=1.8) as resp:
            data = json.loads(resp.read().decode("utf-8", errors="replace"))
            online = True
            for m in data.get("models", []):
                name = m.get("name") or m.get("model")
                if name:
                    models.append(name)
    except Exception:
        online = False

    emit({
        "ollamaOnline": online,
        "ollamaModels": models,
        "keys": load_key_status(),
    })
    return 0


def load_key_status() -> dict[str, dict[str, object]]:
    status: dict[str, dict[str, object]] = {
        "nvidia": {"configured": False, "hint": ""},
        "openrouter": {"configured": False, "hint": ""},
        "gemini": {"configured": False, "hint": ""},
    }
    if not KEYS_FILE.is_file():
        return status
    try:
        raw = json.loads(KEYS_FILE.read_text(encoding="utf-8"))
    except Exception:
        return status

    for k in status:
        val = str(raw.get(k, "") or "").strip()
        if val:
            hint = f"{val[:6]}…{val[-4:]}" if len(val) > 12 else "••••••"
            status[k] = {"configured": True, "hint": hint}
    return status


def read_stdin_json() -> dict:
    first = sys.stdin.readline()
    if not first:
        return {}
    stripped = first.strip()
    try:
        return json.loads(stripped)
    except json.JSONDecodeError:
        rest = sys.stdin.read()
        return json.loads((first + rest).strip() or "{}")


def cmd_save_key() -> int:
    try:
        payload = read_stdin_json()
    except Exception as exc:
        emit({"ok": False, "error": f"Invalid payload: {exc}"})
        return 1

    provider = str(payload.get("provider", "")).strip().lower()
    key = str(payload.get("key", "")).strip()
    if provider not in {"nvidia", "openrouter", "gemini"}:
        emit({"ok": False, "error": "Unsupported provider"})
        return 1

    KEYS_FILE.parent.mkdir(parents=True, exist_ok=True)
    data: dict[str, str] = {}
    if KEYS_FILE.is_file():
        try:
            data = json.loads(KEYS_FILE.read_text(encoding="utf-8"))
        except Exception:
            data = {}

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


def inspect_path(file_path: str) -> dict:
    p = Path(file_path).expanduser()
    if not p.is_file():
        return {"ok": False, "error": f"File not found: {file_path}"}

    size = p.stat().st_size
    ext = p.suffix.lower()
    mime, _ = mimetypes.guess_type(str(p))

    if ext in IMAGE_EXTS or (mime and mime.startswith("image/")):
        kind = "image"
        preview = ""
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


def cmd_inspect_file(path_arg: str) -> int:
    emit(inspect_path(path_arg))
    return 0


def cmd_clipboard_attach() -> int:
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
        emit({"ok": False, "error": f"wl-paste unavailable: {exc}"})
        return 1

    # Prefer image if clipboard holds an image
    for img_mime, ext in (("image/png", ".png"), ("image/jpeg", ".jpg"), ("image/webp", ".webp")):
        if img_mime in mime_types:
            out_path = CACHE_DIR / f"clip-{ts}{ext}"
            res = subprocess.run(
                ["wl-paste", "--type", img_mime],
                capture_output=True,
                timeout=3,
                check=False,
            )
            if res.returncode == 0 and res.stdout:
                out_path.write_bytes(res.stdout)
                info = inspect_path(str(out_path))
                info["name"] = f"clipboard{ext}"
                emit(info)
                return 0

    # Otherwise grab text
    res = subprocess.run(
        ["wl-paste", "--no-newline"],
        capture_output=True,
        text=True,
        timeout=2,
        check=False,
    )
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


def build_attachment_text(att: dict) -> str:
    path = att.get("path", "")
    name = att.get("name", "file")
    kind = att.get("kind", "file")
    if kind == "text" and path and Path(path).is_file():
        try:
            content = Path(path).read_text(encoding="utf-8", errors="replace")
            if len(content) > 12000:
                content = content[:12000] + "\n... [truncated]"
            return f"\n\n--- Attached file: {name} ---\n{content}\n--- End of {name} ---"
        except Exception:
            return f"\n\n[Attached file: {name} (could not read)]"
    if kind == "image":
        return f"\n\n[Attached image: {name}]"
    return f"\n\n[Attached file: {name} ({att.get('sizeLabel', '')})]"


def stream_mock_reply(prompt: str, attachments: list[dict], provider: str, model: str, agent_mode: bool) -> int:
    emit({"type": "meta", "provider": provider, "model": model})
    lower = prompt.lower()

    att_note = ""
    if attachments:
        names = ", ".join(a.get("name", "asset") for a in attachments)
        att_note = f"I received your attachment(s): **{names}**.\n\n"

    show_tool = agent_mode or any(k in lower for k in ("automation", "tool", "preview", "wallpaper", "theme", "workspace", "volume"))

    if provider in {"nvidia", "openrouter", "gemini"}:
        provider_label = {
            "nvidia": "NVIDIA NIM",
            "openrouter": "OpenRouter",
            "gemini": "Google Gemini",
        }[provider]
        reply = (
            f"{att_note}**{provider_label} UI Preview** (`{model}`)\n\n"
            f"This is a mockup streaming preview so you can inspect the layout, typography, and controls first. "
            f"Switch the selector to **Ollama · llama3.2** right now for real local inference, or give me the go-ahead "
            f"to wire your {provider_label} API key in Phase 1b!\n\n"
            f"```bash\n# Example: check running Hyprland workspaces\nhyprctl workspaces -j | jq '.[].name'\n```"
        )
    elif show_tool:
        reply = (
            f"{att_note}Here's a preview of how **Phase 2 System Automation** will work right inside the launcher:\n\n"
            f"1. Read-only context (active window, clipboard, system metrics) is gathered automatically.\n"
            f"2. Any system-changing action pauses and renders an inline **Approval Card** below—nothing runs until you click **Approve**."
        )
    else:
        reply = (
            f"{att_note}Hey! You're previewing the **Caelestia Launcher AI Chat** UI.\n\n"
            f"- **Live local model**: Switch to `Ollama · llama3.2` in the header to chat with your local Llama 3.2 model right now.\n"
            f"- **Assets**: Use the `+` button to attach files or grab your clipboard.\n"
            f"- **Phase 2 ready**: Toggle **Agent Tools** in the header to preview inline desktop automation approval cards."
        )

    words = reply.split(" ")
    for idx, word in enumerate(words):
        chunk = word if idx == 0 else " " + word
        emit({"type": "delta", "text": chunk})
        time.sleep(0.022)

    if show_tool:
        emit({
            "type": "tool_preview",
            "tool": {
                "id": f"tool-{int(time.time() * 1000)}",
                "title": "Switch Wallpaper & Sync M3 Scheme",
                "category": "caelestia",
                "command": "caelestia wallpaper -r",
                "summary": "Preview action card — in Phase 2, approving executes this desktop command and reports output back to the chat.",
                "status": "pending",
            },
        })

    emit({"type": "done"})
    return 0


def stream_ollama_reply(messages: list[dict], model: str, agent_mode: bool) -> int:
    emit({"type": "meta", "provider": "ollama", "model": model})

    system_prompt = (
        "You are a concise, helpful desktop AI assistant embedded inside the Caelestia Hyprland Quickshell launcher on Arch Linux. "
        "Keep answers clear, well-structured, and compact enough to read comfortably in a launcher chat panel."
    )
    if agent_mode:
        system_prompt += (
            " The user has Agent Tools preview enabled. If they ask for a desktop automation task, explain briefly what command or step you would run."
        )

    api_messages: list[dict] = [{"role": "system", "content": system_prompt}]
    last_attachments: list[dict] = []

    for msg in messages:
        role = msg.get("role", "user")
        if role not in {"user", "assistant"}:
            continue
        content = str(msg.get("content", ""))
        atts = msg.get("attachments") or []
        images_b64: list[str] = []

        if role == "user" and atts:
            last_attachments = atts
            for att in atts:
                content += build_attachment_text(att)
                if att.get("kind") == "image" and att.get("path") and Path(att["path"]).is_file():
                    try:
                        raw = Path(att["path"]).read_bytes()
                        if len(raw) <= 8 * 1024 * 1024:
                            images_b64.append(base64.b64encode(raw).decode("ascii"))
                    except Exception:
                        pass

        entry: dict = {"role": role, "content": content}
        # Only pass raw image payload for vision-capable model names to avoid Ollama 400 on text-only llama3.2
        if images_b64 and any(v in model.lower() for v in ("vision", "llava", "moondream", "minicpm", "qwen2.5vl", "gemma3", "pixtral")):
            entry["images"] = images_b64
        api_messages.append(entry)

    body = json.dumps({
        "model": model,
        "messages": api_messages,
        "stream": True,
    }).encode("utf-8")

    req = urllib.request.Request(
        f"{OLLAMA_BASE}/api/chat",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    try:
        with urllib.request.urlopen(req, timeout=120) as resp:
            for raw_line in resp:
                line = raw_line.decode("utf-8", errors="replace").strip()
                if not line:
                    continue
                try:
                    chunk = json.loads(line)
                except json.JSONDecodeError:
                    continue
                delta = chunk.get("message", {}).get("content", "")
                if delta:
                    emit({"type": "delta", "text": delta})
                if chunk.get("done"):
                    break
    except urllib.error.URLError as exc:
        emit({"type": "error", "message": f"Could not reach Ollama at {OLLAMA_BASE}: {exc.reason}"})
        return 1
    except Exception as exc:
        emit({"type": "error", "message": f"Ollama error: {exc}"})
        return 1

    if agent_mode:
        last_user = next((m.get("content", "") for m in reversed(messages) if m.get("role") == "user"), "")
        if any(k in last_user.lower() for k in ("wallpaper", "theme", "workspace", "volume", "brightness", "open", "focus", "note")):
            emit({
                "type": "tool_preview",
                "tool": {
                    "id": f"tool-{int(time.time() * 1000)}",
                    "title": "Proposed Desktop Action (Phase 2 Preview)",
                    "category": "hyprland",
                    "command": "hyprctl dispatch ...",
                    "summary": "Agent tool execution will hook directly into Hyprland & Caelestia IPC in Phase 2.",
                    "status": "pending",
                },
            })

    emit({"type": "done"})
    return 0


def cmd_chat(payload_path: str | None) -> int:
    try:
        if payload_path:
            payload = json.loads(Path(payload_path).read_text(encoding="utf-8") or "{}")
        else:
            payload = read_stdin_json()
    except Exception as exc:
        emit({"type": "error", "message": f"Invalid chat payload: {exc}"})
        return 1

    provider = str(payload.get("provider", "ollama")).strip().lower()
    model = str(payload.get("model", "llama3.2:latest")).strip()
    agent_mode = bool(payload.get("agentMode", False))
    messages = payload.get("messages") or []

    last_user = next((m for m in reversed(messages) if m.get("role") == "user"), {})
    prompt = str(last_user.get("content", ""))
    attachments = last_user.get("attachments") or []

    if provider == "ollama":
        return stream_ollama_reply(messages, model or "llama3.2:latest", agent_mode)

    return stream_mock_reply(prompt, attachments, provider, model, agent_mode)


def main() -> int:
    if len(sys.argv) < 2:
        emit({"ok": False, "error": "Missing command"})
        return 2

    cmd = sys.argv[1]
    if cmd == "models":
        return cmd_models()
    if cmd == "save-key":
        return cmd_save_key()
    if cmd == "inspect-file" and len(sys.argv) >= 3:
        return cmd_inspect_file(sys.argv[2])
    if cmd == "clipboard-attach":
        return cmd_clipboard_attach()
    if cmd == "chat":
        payload_path = sys.argv[2] if len(sys.argv) >= 3 else None
        return cmd_chat(payload_path)

    emit({"ok": False, "error": f"Unknown command: {cmd}"})
    return 2


if __name__ == "__main__":
    sys.exit(main())
