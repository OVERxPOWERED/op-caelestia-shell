#!/usr/bin/env python3
"""Unified system-wide automation tools and security engine for Caelestia AI."""

from __future__ import annotations

import base64
import html
import json
import os
import re
import shutil
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ARTIFACTS_DIR = Path.home() / "Documents" / "Caelestia-AI"
AUDIT_LOG_PATH = Path.home() / ".local" / "state" / "caelestia" / "ai-audit.log"
PANIC_FLAG_PATH = Path.home() / ".cache" / "caelestia" / "ai-panic"
SEBASTIAN_VENV_PY = Path("/home/overxpowered/windows/Padhai ka samaan/Sebastian/.venv/bin/python")
SEBASTIAN_ROOT = Path("/home/overxpowered/windows/Padhai ka samaan/Sebastian")

SENSITIVE_APP_CLASSES = {
    "keepassxc",
    "bitwarden",
    "1password",
    "org.gnome.keyring",
    "gcr-prompter",
    "polkit-gnome-authentication-agent-1",
    "org.kde.polkit-kde-authentication-agent-1",
    "hyprpolkitagent",
}

SENSITIVE_TITLE_KEYWORDS = {
    "password",
    "bitwarden",
    "keepass",
    "1password",
    "credential",
    "sudo",
    "authentication required",
}

HARDCODED_COMMAND_BLACKLIST = [
    re.compile(r"\brm\s+-[rfR]{1,3}\s+/\s*$", re.IGNORECASE),
    re.compile(r"\brm\s+-[rfR]{1,3}\s+/\*", re.IGNORECASE),
    re.compile(r"\bmkfs\b", re.IGNORECASE),
    re.compile(r"\bdd\s+if=", re.IGNORECASE),
    re.compile(r">\s*/dev/(sd[a-z]|nvme[0-9]n[0-9])", re.IGNORECASE),
    re.compile(r":\(\)\s*\{\s*:\s*\|\s*:\s*&\s*\}\s*;\s*:", re.IGNORECASE),
    re.compile(r"\bchmod\s+-R\s+777\s+/", re.IGNORECASE),
    re.compile(r"curl\s+.*\|\s*sudo\s+bash", re.IGNORECASE),
]

TOOL_RINGS: dict[str, int] = {
    # Ring 0: Read-only perception
    "get_desktop_state": 0,
    "get_system_stats": 0,
    "read_clipboard": 0,
    "read_file": 0,
    "list_directory": 0,
    "inspect_screen": 0,
    # Ring 1: Desktop, media, shell, and artifact creation
    "switch_workspace": 1,
    "focus_window": 1,
    "move_window": 1,
    "launch_app": 1,
    "open_terminal": 1,
    "set_volume": 1,
    "set_brightness": 1,
    "media_control": 1,
    "shell_control": 1,
    "watch_terminal_task": 1,
    "create_document": 1,
    "generate_image": 1,
    # Ring 2: Synthetic mouse/keyboard input
    "mouse_click": 2,
    "type_text": 2,
    "press_hotkey": 2,
    # Ring 3: Arbitrary shell commands, file writes, process killing
    "write_file": 3,
    "run_command": 3,
    "kill_process": 3,
}


def audit_log(ring: int, action: str, args: dict[str, Any], status: str, details: str = "") -> None:
    try:
        AUDIT_LOG_PATH.parent.mkdir(parents=True, exist_ok=True)
        rec = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "ring": ring,
            "action": action,
            "parameters": args,
            "status": status,
            "details": details,
        }
        with AUDIT_LOG_PATH.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
    except Exception:
        pass


def is_panic_active() -> bool:
    return PANIC_FLAG_PATH.exists()


def trigger_panic() -> None:
    PANIC_FLAG_PATH.parent.mkdir(parents=True, exist_ok=True)
    PANIC_FLAG_PATH.write_text(str(time.time()), encoding="utf-8")
    audit_log(3, "PANIC_KILLSWITCH", {}, "TRIGGERED", "Emergency stop activated")


def clear_panic() -> None:
    PANIC_FLAG_PATH.unlink(missing_ok=True)
    audit_log(3, "PANIC_RESET", {}, "CLEARED", "Panic mode cleared")


def _hypr_socket_path() -> str:
    xdg = os.getenv("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    his = os.getenv("HYPRLAND_INSTANCE_SIGNATURE", "")
    if not his:
        return ""
    candidate = f"{xdg}/hypr/{his}/.socket.sock"
    return candidate if os.path.exists(candidate) else ""


def hypr_request(command: str) -> str:
    sock_path = _hypr_socket_path()
    if sock_path:
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                s.settimeout(3.0)
                s.connect(sock_path)
                s.sendall(command.encode("utf-8"))
                chunks: list[bytes] = []
                while True:
                    chunk = s.recv(8192)
                    if not chunk:
                        break
                    chunks.append(chunk)
                return b"".join(chunks).decode("utf-8", errors="replace")
        except Exception:
            pass

    if command.startswith("j/"):
        sub = command[2:]
        res = subprocess.run(["hyprctl", sub, "-j"], capture_output=True, text=True, check=False)
        return res.stdout
    if command.startswith("/dispatch "):
        rest = command[len("/dispatch "):].strip().split(" ", 1)
        cmd = ["hyprctl", "dispatch", rest[0]]
        if len(rest) > 1:
            cmd.append(rest[1])
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
        return res.stdout
    res = subprocess.run(["hyprctl", command], capture_output=True, text=True, check=False)
    return res.stdout


def hypr_uses_lua() -> bool:
    if (Path.home() / ".config" / "hypr" / "hyprland.lua").is_file():
        return True
    try:
        res = hypr_request("eval return type(hl)")
        return "table" in res
    except Exception:
        return False


def _lua_quote(val: str) -> str:
    return json.dumps(str(val))


def _hypr_dispatch(lua_expr: str, legacy_cmd: str) -> tuple[bool, str]:
    cmd = f"/dispatch {lua_expr}" if hypr_uses_lua() else f"/dispatch {legacy_cmd}"
    out = hypr_request(cmd).strip()
    ok = out == "ok" or out == ""
    if out.lower().startswith("error") or "invalid" in out.lower() or "not found" in out.lower():
        ok = False
    return ok, out


def _resolve_window_target(window_query: str) -> tuple[str | None, str]:
    """Resolve a query to a concrete Hyprland window target. Returns (target, error)."""
    q = (window_query or "").strip()
    if not q:
        return None, "Empty window query."
    if q.startswith(("address:", "class:", "title:", "pid:", "initialclass:", "initialtitle:")):
        return q, ""
    try:
        clients = json.loads(hypr_request("j/clients") or "[]")
    except Exception as exc:
        return None, f"Failed to query Hyprland windows: {exc}"
    ql = q.lower()
    for c in clients:
        cls = str(c.get("class") or "").lower()
        icls = str(c.get("initialClass") or "").lower()
        title = str(c.get("title") or "").lower()
        if ql == cls or ql == icls or ql in cls or ql in title:
            addr = str(c.get("address") or "")
            if addr:
                return (f"address:{addr}" if addr.startswith("0x") else f"address:0x{addr}"), ""
    available = [f"{c.get('class')} ({(c.get('title') or '')[:32]})" for c in clients[:10]]
    return None, f"No open window matching '{q}'. Open windows: {', '.join(available) or 'none'}"


def _check_executable(cmd_str: str) -> tuple[bool, str]:
    import shlex

    try:
        tokens = shlex.split(cmd_str)
    except ValueError as exc:
        return False, f"Invalid command syntax: {exc}"
    exe = None
    for tok in tokens:
        if "=" in tok and not tok.startswith(("=", "/", "./")):
            continue
        exe = tok
        break
    if not exe:
        return False, "No executable found in command."
    if exe in {"bash", "sh", "zsh", "fish"}:
        return True, exe
    if Path(exe).expanduser().is_file() or shutil.which(exe):
        return True, exe
    return False, f"Executable '{exe}' not found on PATH."


def _qs_ipc(target: str, func: str, *args: str) -> tuple[bool, str]:
    if not shutil.which("qs"):
        return False, "qs binary not found on PATH."
    candidates = [
        Path(__file__).resolve().parent.parent / "shell.qml",
        Path.home() / ".config" / "quickshell" / "caelestia-stable" / "shell.qml",
    ]
    last_err = "No running Quickshell instance found."
    for shell_qml in candidates:
        if not shell_qml.is_file():
            continue
        res = subprocess.run(
            ["qs", "-p", str(shell_qml), "ipc", "call", target, func, *args],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if res.returncode == 0:
            return True, res.stdout.strip()
        last_err = (res.stderr or res.stdout).strip() or f"qs exited with code {res.returncode}"
    return False, last_err


def get_active_window() -> dict[str, Any] | None:
    try:
        data = json.loads(hypr_request("j/activewindow") or "{}")
        if data and data.get("address"):
            return data
    except Exception:
        pass
    return None


def is_window_sensitive(win: dict[str, Any] | None) -> bool:
    if not win:
        return False
    w_class = str(win.get("class") or win.get("initialClass") or "").lower()
    w_title = str(win.get("title") or "").lower()
    if any(sc in w_class for sc in SENSITIVE_APP_CLASSES):
        return True
    if any(kw in w_title for kw in SENSITIVE_TITLE_KEYWORDS):
        return True
    return False


def check_security(tool_name: str, args: dict[str, Any], safety_mode: str = "standard") -> tuple[bool, str, bool]:
    """Return (allowed, reason, needs_confirmation)."""
    if is_panic_active():
        audit_log(3, tool_name, args, "BLOCKED", "Panic mode active")
        return False, "Emergency panic mode is active. Reset panic mode in Nexus AI settings to resume actions.", False

    ring = TOOL_RINGS.get(tool_name, 3)
    active_win = get_active_window()

    if (ring == 2 or tool_name == "inspect_screen") and is_window_sensitive(active_win):
        title = (active_win or {}).get("title", "")
        reason = f"Blocked by sensitive window shield ('{title}')"
        audit_log(ring, tool_name, args, "BLOCKED", reason)
        return False, reason, False

    if tool_name == "run_command":
        cmd = str(args.get("command", ""))
        for pat in HARDCODED_COMMAND_BLACKLIST:
            if pat.search(cmd):
                reason = f"Command matched hardcoded safety blacklist: {pat.pattern}"
                audit_log(ring, tool_name, args, "BLOCKED", reason)
                return False, reason, False

    mode = (safety_mode or "standard").lower()
    if mode == "strict" and ring >= 2:
        return True, "Strict safety mode requires confirmation for input and shell actions.", True
    if mode == "standard" and ring >= 3:
        return True, "Ring 3 action requires confirmation before execution.", True

    audit_log(ring, tool_name, args, "ALLOWED", f"mode={mode}")
    return True, "Allowed", False


def get_tool_definitions() -> list[dict[str, Any]]:
    return [
        {
            "type": "function",
            "function": {
                "name": "get_desktop_state",
                "description": "Inspect active Hyprland window, open windows, workspaces, and monitors.",
                "parameters": {"type": "object", "properties": {}},
            },
        },
        {
            "type": "function",
            "function": {
                "name": "get_system_stats",
                "description": "Read current CPU load, RAM usage, battery status, audio volume, and screen brightness.",
                "parameters": {"type": "object", "properties": {}},
            },
        },
        {
            "type": "function",
            "function": {
                "name": "read_clipboard",
                "description": "Read current text content from the Wayland clipboard.",
                "parameters": {"type": "object", "properties": {}},
            },
        },
        {
            "type": "function",
            "function": {
                "name": "inspect_screen",
                "description": "Capture the active window or full screen and analyze it visually (only when visual UI state is needed).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "query": {"type": "string", "description": "What to look for on screen."},
                        "target": {"type": "string", "enum": ["active_window", "fullscreen"]},
                    },
                    "required": ["query"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "switch_workspace",
                "description": "Switch Hyprland to a workspace ID or name.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "workspace_id": {"type": "string", "description": "Workspace number or name (e.g. '1', '2', 'special')."},
                    },
                    "required": ["workspace_id"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "focus_window",
                "description": "Focus an open window by application class, title, or address.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "window_query": {"type": "string", "description": "Class/title regex or Hyprland address (e.g. 'firefox', 'kitty')."},
                    },
                    "required": ["window_query"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "move_window",
                "description": "Move the focused or specified window silently to another workspace.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "workspace_id": {"type": "string"},
                        "window_query": {"type": "string", "description": "Optional class/title; empty moves active window."},
                    },
                    "required": ["workspace_id"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "launch_app",
                "description": "Launch a desktop GUI app or binary, optionally pinned to a workspace. Note: for terminal/TUI programs (nvim, vim, btop, yazi, lazygit, etc.), prefer open_terminal.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "app_command": {"type": "string", "description": "Command to launch (e.g. 'firefox', 'foot', 'spotify')."},
                        "workspace_id": {"type": "string"},
                        "silent": {"type": "boolean"},
                        "working_dir": {"type": "string", "description": "Optional working directory (for terminals/CLI apps)."},
                    },
                    "required": ["app_command"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "open_terminal",
                "description": "Open a foot terminal window, optionally on a specific workspace, starting in working_dir, and/or running an initial command.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "workspace_id": {"type": "string", "description": "Optional workspace ID (e.g. '3')."},
                        "working_dir": {"type": "string", "description": "Optional starting directory path (supports ~)."},
                        "command": {"type": "string", "description": "Optional shell command to run inside the terminal (keeps shell open afterwards)."},
                        "title": {"type": "string", "description": "Optional terminal window title."},
                        "silent": {"type": "boolean", "description": "Open without switching focus away from current workspace."},
                    },
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "set_volume",
                "description": "Adjust default audio sink volume or mute state.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "volume_percent": {"type": "integer", "description": "Target volume 0-150."},
                        "mute": {"type": "boolean"},
                    },
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "set_brightness",
                "description": "Set screen backlight brightness percentage (1-100).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "percent": {"type": "integer"},
                    },
                    "required": ["percent"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "media_control",
                "description": "Control media playback via MPRIS (play_pause, next, previous, stop).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "action": {"type": "string", "enum": ["play_pause", "next", "previous", "stop"]},
                    },
                    "required": ["action"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "shell_control",
                "description": (
                    "Control Caelestia desktop shell features: random_wallpaper, set_mode (dark/light), "
                    "toggle_drawer (clipboard/quicknote/overview/dashboard/sidebar/utilities/dock/launcher), "
                    "open_nexus, toast, dnd (on/off/toggle), gamemode (on/off/toggle), "
                    "idle_inhibit (on/off/toggle), pomodoro (toggle/status/reset/skip), lock, screenshot."
                ),
                "parameters": {
                    "type": "object",
                    "properties": {
                        "action": {
                            "type": "string",
                            "enum": [
                                "random_wallpaper",
                                "set_mode",
                                "toggle_drawer",
                                "open_nexus",
                                "toast",
                                "dnd",
                                "gamemode",
                                "idle_inhibit",
                                "pomodoro",
                                "lock",
                                "screenshot",
                            ],
                        },
                        "target": {
                            "type": "string",
                            "description": "Sub-target or parameter (e.g. 'dark'|'light', drawer name, 'on'|'off'|'toggle', pomodoro action, or toast message).",
                        },
                    },
                    "required": ["action"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "watch_terminal_task",
                "description": "Track the currently running command inside the active terminal (or specified PID) and send a desktop notification when it finishes.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "pid": {"type": "integer"},
                    },
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "read_file",
                "description": "Read a local text/code/config file on disk.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "path": {"type": "string"},
                        "max_chars": {"type": "integer"},
                    },
                    "required": ["path"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "list_directory",
                "description": "List files and folders inside a directory.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "path": {"type": "string"},
                    },
                    "required": ["path"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "create_document",
                "description": "Generate and save a formatted document artifact (PDF, Markdown, HTML, TXT, CSV, JSON) to ~/Documents/Caelestia-AI/.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "filename": {"type": "string", "description": "File name without directory (e.g. 'study-notes.pdf', 'report.md')."},
                        "format": {"type": "string", "enum": ["pdf", "md", "txt", "html", "csv", "json"]},
                        "title": {"type": "string"},
                        "content": {"type": "string", "description": "Full document content (Markdown/plain text/HTML/CSV/JSON)."},
                    },
                    "required": ["filename", "format", "content"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "generate_image",
                "description": (
                    "Generate or edit an image using the configured companion image generation model (Cloudflare Workers AI @cf/... or NVIDIA GenAI), "
                    "saving the image to ~/Documents/Caelestia-AI/. Always invoke this tool whenever the user asks to generate, draw, create, render, or edit an image."
                ),
                "parameters": {
                    "type": "object",
                    "properties": {
                        "prompt": {"type": "string", "description": "Detailed visual prompt describing the image to generate or edit."},
                        "filename": {"type": "string", "description": "Output PNG filename (e.g. 'artwork.png')."},
                        "width": {"type": "integer", "description": "Pixel width (snapped to supported sizes like 768, 1024, 1280)."},
                        "height": {"type": "integer", "description": "Pixel height (snapped to supported sizes like 768, 1024, 1280)."},
                        "source_image": {"type": "string", "description": "Optional path to an input image when using an editing model such as black-forest-labs/flux.1-kontext-dev."},
                    },
                    "required": ["prompt"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "mouse_click",
                "description": "Simulate a mouse click at screen coordinates (X, Y) via /dev/uinput (Ring 2).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "x": {"type": "integer"},
                        "y": {"type": "integer"},
                        "button": {"type": "string", "enum": ["left", "right", "middle"]},
                        "double": {"type": "boolean"},
                    },
                    "required": ["x", "y"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "type_text",
                "description": "Type text into the currently focused Wayland window via wtype (Ring 2).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "text": {"type": "string"},
                        "press_enter": {"type": "boolean", "description": "Press Return after typing."},
                    },
                    "required": ["text"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "press_hotkey",
                "description": "Send a key press or shortcut (e.g. Return, Tab, ctrl+c, alt+Tab) to the focused window via wtype (Ring 2).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "key": {"type": "string", "description": "Key name (e.g. 'Return', 'Escape', 'Tab', 'c', 'v')."},
                        "modifiers": {
                            "type": "array",
                            "items": {"type": "string", "enum": ["ctrl", "shift", "alt", "logo"]},
                        },
                    },
                    "required": ["key"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "write_file",
                "description": "Write or overwrite a file on disk (Ring 3: requires confirmation in standard mode).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "path": {"type": "string"},
                        "content": {"type": "string"},
                    },
                    "required": ["path", "content"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "run_command",
                "description": "Run a bash shell command on the system and return stdout/stderr (Ring 3: requires confirmation in standard mode).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "command": {"type": "string"},
                        "working_dir": {"type": "string"},
                    },
                    "required": ["command"],
                },
            },
        },
        {
            "type": "function",
            "function": {
                "name": "kill_process",
                "description": "Terminate a process by PID (Ring 3: requires confirmation).",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "pid": {"type": "integer"},
                    },
                    "required": ["pid"],
                },
            },
        },
    ]


def get_companion_tool_definitions() -> list[dict[str, Any]]:
    """Safe artifact-only tools (image gen + document creation) active even in Chat mode."""
    allowed = {"generate_image", "create_document"}
    return [t for t in get_tool_definitions() if t.get("function", {}).get("name") in allowed]


_COMPACT_TOOL_DESCRIPTIONS: dict[str, str] = {
    "get_desktop_state": "List active window, open windows, workspaces, and monitors.",
    "get_system_stats": "Read CPU, RAM, battery, volume, and brightness.",
    "read_clipboard": "Read text from Wayland clipboard.",
    "inspect_screen": "Capture and visually inspect active window or fullscreen.",
    "switch_workspace": "Switch Hyprland workspace by ID or name.",
    "focus_window": "Focus an open window by class, title, or address.",
    "move_window": "Move active or matching window to a workspace.",
    "launch_app": "Launch a GUI app/binary (use open_terminal for CLI/TUI apps).",
    "open_terminal": "Open foot terminal (optional workspace, working_dir, command).",
    "set_volume": "Set audio volume (0-150) or mute state.",
    "set_brightness": "Set screen brightness percent (1-100).",
    "media_control": "Control MPRIS playback (play_pause/next/previous/stop).",
    "shell_control": "Control Caelestia shell (wallpaper/mode/drawer/dnd/gamemode/pomodoro/lock/screenshot/nexus/toast).",
    "watch_terminal_task": "Watch active terminal command or PID and notify on finish.",
    "read_file": "Read a local text/code file.",
    "list_directory": "List files and folders in a directory.",
    "create_document": "Save PDF/MD/TXT/HTML/CSV/JSON doc in ~/Documents/Caelestia-AI/.",
    "generate_image": "Generate or edit an image using companion image model.",
    "mouse_click": "Click screen coordinates (x, y).",
    "type_text": "Type text into focused window (optional press_enter).",
    "press_hotkey": "Press key or shortcut (e.g. ctrl+c, Return) in focused window.",
    "write_file": "Write or overwrite a file at an explicit path.",
    "run_command": "Run a bash command and return stdout/stderr.",
    "kill_process": "Terminate a process by PID.",
}

_COMPACT_PARAM_HINTS: dict[tuple[str, str], str] = {
    ("set_volume", "volume_percent"): "0-150",
    ("set_brightness", "percent"): "1-100",
    ("shell_control", "target"): "dark|light|drawer|on|off|toggle|msg",
    ("open_terminal", "working_dir"): "dir path",
    ("open_terminal", "command"): "shell cmd",
    ("create_document", "filename"): "name only",
}

_CAPABILITY_QUESTION_RE = re.compile(
    r"\b(?:what|which)\s+(?:are\s+)?(?:the\s+)?(?:different\s+|various\s+|all\s+)?(?:tasks?|things?|actions?|tools?|commands?|features?|capabilities)\s+(?:that\s+)?(?:you\s+can|can\s+you|do\s+you)\b"
    r"|\bwhat\s+can\s+you\s+do\b"
    r"|\bwhat\s+do\s+you\s+do\b"
    r"|\blist\s+your\s+(?:tools?|capabilities|features|actions?)\b"
    r"|\bwho\s+are\s+you\b",
    re.IGNORECASE,
)

_INFO_QUESTION_RE = re.compile(
    r"^\s*(?:how\s+(?:do|can|to|would|should)\b"
    r"|what\s+(?:is|are|does|was|were|makes?)\b"
    r"|why\s+(?:is|are|does|do|did|would)\b"
    r"|explain\b|describe\b|compare\b|define\b|difference\s+between\b|tell\s+me\s+about\b|summarize\b)",
    re.IGNORECASE,
)

_LIVE_STATE_RE = re.compile(
    r"\b(?:my\s+(?:cpu|ram|memory|battery|volume|brightness|screen|clipboard|windows?|desktop|system|files?|folder|directory|workspace|disk|storage|ip|wifi|network|processes?|terminal)"
    r"|open\s+windows?|active\s+window|focused\s+window|currently\s+(?:open|focused|running|playing)"
    r"|on\s+my\s+(?:screen|clipboard|system|machine|laptop|pc)"
    r"|do\s+i\s+have\b.*\binstalled\b|is\s+[a-z0-9_.-]+\s+installed\b"
    r"|check\s+(?:my|if|the)\s+(?:cpu|ram|memory|battery|disk|volume|brightness|windows?|clipboard|status|service|process))\b",
    re.IGNORECASE,
)

_EXPLICIT_PATH_RE = re.compile(r"(?:~/|\./|/(?:home|etc|var|usr|tmp|opt|proc|sys|mnt|srv)/[\w./-]+)")
_FILE_EXT_RE = re.compile(r"\b[\w.-]+\.(?:py|qml|js|ts|tsx|jsx|json|ya?ml|toml|ini|conf|cfg|sh|bash|fish|zsh|lua|c|cpp|h|hpp|rs|go|html|css|scss|xml|csv|log|md|txt|pdf|sql|nix)\b", re.IGNORECASE)
_TUI_APPS_RE = re.compile(r"\b(?:nvim|neovim|vim|nano|helix|btop|htop|yazi|lazygit|ranger|tmux|ssh)\b", re.IGNORECASE)
_GUI_APPS_RE = re.compile(
    r"\b(?:firefox|zen|chrome|chromium|brave|vivaldi|librewolf|spotify|discord|vesktop|telegram|signal|slack|obsidian|code|vscode|vscodium|vlc|mpv|steam|thunar|nautilus|dolphin|gimp|inkscape|blender|obs|libreoffice|kitty|alacritty|wezterm|ghostty|foot|browser|file\s+manager|editor|music\s+player|calculator|settings)\b",
    re.IGNORECASE,
)


def get_compact_tool_definitions(names: list[str] | None = None) -> list[dict[str, Any]]:
    """Compact tool schemas for local Ollama models to keep prompt tokens and latency low."""
    wanted = set(names) if names is not None else None
    out: list[dict[str, Any]] = []
    for raw in get_tool_definitions():
        fn = raw.get("function") or {}
        name = str(fn.get("name") or "")
        if wanted is not None and name not in wanted:
            continue
        params = fn.get("parameters") or {"type": "object", "properties": {}}
        c_props: dict[str, Any] = {}
        for p_name, p_spec in (params.get("properties") or {}).items():
            entry: dict[str, Any] = {"type": p_spec.get("type", "string")}
            if "enum" in p_spec:
                entry["enum"] = p_spec["enum"]
            if "items" in p_spec:
                entry["items"] = p_spec["items"]
            hint = _COMPACT_PARAM_HINTS.get((name, p_name))
            if hint:
                entry["description"] = hint
            c_props[p_name] = entry
        c_params: dict[str, Any] = {"type": "object", "properties": c_props}
        if params.get("required"):
            c_params["required"] = params["required"]
        out.append({
            "type": "function",
            "function": {
                "name": name,
                "description": _COMPACT_TOOL_DESCRIPTIONS.get(name, str(fn.get("description") or "")[:72]),
                "parameters": c_params,
            },
        })
    return out


def select_ollama_tools(user_text: str, has_attachments: bool = False, max_tools: int = 4) -> list[dict[str, Any]]:
    """Select only the relevant compact tools for a local Ollama agent turn (empty list for normal Q&A)."""
    text = (user_text or "").strip()
    if not text:
        return []
    tl = text.lower()

    # Pure capability/meta questions should answer directly in text without invoking tools.
    if _CAPABILITY_QUESTION_RE.search(tl):
        return []

    selected: list[str] = []

    def add(name: str) -> None:
        if name not in selected:
            selected.append(name)

    has_path = bool(_EXPLICIT_PATH_RE.search(text))
    has_file_ext = bool(_FILE_EXT_RE.search(text))

    # 1. Explicit artifact creation (images & formatted documents)
    if re.search(r"\b(?:generate|create|draw|render|make|paint|edit)\b.{0,32}\b(?:image|picture|photo|artwork|illustration|logo|icon|wallpaper\s+image|drawing)\b|\bflux\b", tl):
        add("generate_image")
    if re.search(r"\b(?:create|generate|make|export|save|write)\b.{0,36}\b(?:pdf|cheat\s*sheet|cheatsheet|report|document|doc|markdown\s+file|notes?\s+file|html\s+report)\b", tl):
        add("create_document")

    # 2. Screen inspection & clipboard
    if re.search(r"\b(?:inspect|see|look\s+at|check|analyze|read|describe|what(?:'s|\s+is)\s+on)\b.{0,20}\b(?:my\s+)?screen\b", tl):
        add("inspect_screen")
    if not has_attachments and re.search(r"\b(?:read|check|show|get|what(?:'s|\s+is)\s+(?:on|in))\b.{0,20}\bclipboard\b|\bclipboard\b.{0,20}\b(?:content|text|copied)\b", tl):
        add("read_clipboard")

    # 3. Hardware controls & system stats
    if re.search(r"\b(?:set|change|turn|raise|lower|increase|decrease|adjust|mute|unmute)\b.{0,24}\b(?:volume|audio|sound|speaker)\b|\b(?:mute|unmute)\b|\bvolume\s+(?:to\s+)?\d+", tl):
        add("set_volume")
    if re.search(r"\b(?:set|change|turn|raise|lower|increase|decrease|adjust|dim|brighten)\b.{0,24}\b(?:brightness|backlight|screen)\b|\bbrightness\s+(?:to\s+)?\d+", tl):
        add("set_brightness")
    if re.search(r"\b(?:play|pause|resume|stop|next|previous|prev|skip)\b.{0,20}\b(?:music|song|track|media|playback|audio|spotify|video)\b|\b(?:play/pause|play_pause|pause\s+it|next\s+track|prev(?:ious)?\s+track)\b", tl):
        add("media_control")
    if re.search(r"\b(?:cpu|ram|memory|battery|system\s+stats?|sys\s+stats?|uptime|resource\s+usage)\b", tl):
        if re.search(r"\b(?:check|show|get|what|how\s+much|current|my|usage|status|stats?|level|left|percent)\b", tl):
            add("get_system_stats")

    # 4. Caelestia shell controls
    if re.search(
        r"\b(?:random\s+wallpaper|change\s+(?:the\s+)?wallpaper|next\s+wallpaper|new\s+wallpaper"
        r"|(?:dark|light)\s+mode|(?:set|switch|toggle)\s+(?:to\s+)?(?:dark|light)"
        r"|(?:toggle|open|show|close)\s+(?:the\s+)?(?:clipboard|quicknote|overview|dashboard|sidebar|utilities|dock|launcher|nexus)"
        r"|open\s+nexus|send\s+(?:a\s+)?toast|\bdnd\b|do\s+not\s+disturb|game\s*mode|idle\s+inhibit|caffeine|pomodoro"
        r"|lock\s+(?:the\s+)?screen|lock\s+my\s+(?:pc|laptop|desktop|session)"
        r"|(?:take|capture)\s+(?:a\s+)?screenshot)\b",
        tl,
    ):
        add("shell_control")

    # 5. Desktop / Hyprland windows & workspaces
    if re.search(r"\b(?:list|show|what|which|check|get)\b.{0,24}\b(?:open\s+windows?|active\s+window|focused\s+window|windows?|workspaces?|monitors?|desktop\s+state)\b", tl):
        add("get_desktop_state")
    if re.search(r"\b(?:switch|go|jump|change)\b.{0,18}\b(?:workspace|ws)\b", tl):
        add("switch_workspace")
    if re.search(r"\bmove\b.{0,28}\b(?:window|workspace|ws)\b", tl):
        add("move_window")
    if re.search(r"\b(?:focus|activate|bring\s+up|switch\s+to)\b.{0,28}\b(?:window|firefox|chrome|kitty|foot|code|vscode|discord|spotify|terminal|browser|obsidian)\b|\bfocus\s+[a-z0-9_.-]+", tl):
        add("focus_window")

    # 6. Terminal & App launching
    if re.search(r"\b(?:watch|track|monitor)\b.{0,24}\b(?:terminal|build|command|task|pid)\b|\bnotify\b.{0,24}\b(?:finish|done|complete)\b", tl):
        add("watch_terminal_task")
    if re.search(r"\b(?:open|launch|start|run)\b.{0,24}\b(?:terminal|foot|shell)\b", tl) or (
        re.search(r"\b(?:open|launch|start|run)\b", tl) and _TUI_APPS_RE.search(tl)
    ):
        add("open_terminal")
    if re.search(r"\b(?:open|launch|start)\b", tl) and _GUI_APPS_RE.search(tl) and not _TUI_APPS_RE.search(tl):
        add("launch_app")

    # 7. Synthetic input (Ring 2)
    if re.search(r"\b(?:click|double[- ]?click|right[- ]?click|middle[- ]?click)\b.{0,24}\b(?:\d+|at|coords?|coordinates?|position)\b", tl):
        add("mouse_click")
    if re.search(r"\b(?:type|enter\s+text|input\s+text)\b.{1,40}", tl) and not re.search(r"\b(?:what\s+type|file\s+type|data\s+type|type\s+of)\b", tl):
        add("type_text")
    if re.search(r"\b(?:press|send)\b.{0,20}\b(?:hotkey|shortcut|key|return|enter|escape|tab|ctrl\+|alt\+|shift\+|super\+)\b|\b(?:ctrl|alt|shift|super)\+[a-z0-9]+\b", tl):
        add("press_hotkey")

    # 8. Files & directories
    if re.search(r"\b(?:write|save|create|edit|modify|update|overwrite|put)\b", tl) and (has_path or has_file_ext):
        if "create_document" not in selected or has_path:
            add("write_file")
    if re.search(r"\b(?:list|ls|show|what\s+files|folders?\s+in|files?\s+in|contents?\s+of)\b", tl) and (
        has_path or re.search(r"\b(?:directory|folder|dir|desktop|downloads|documents|home|pictures|videos|projects?)\b", tl)
    ):
        add("list_directory")
    if re.search(r"\b(?:read|cat|show|view|inspect|open|check|print)\b", tl) and (has_path or has_file_ext):
        add("read_file")

    # 9. Processes & arbitrary shell commands (Ring 3)
    if re.search(r"\b(?:kill|terminate|pkill|killall|stop\s+process)\b.{0,20}\b(?:pid|\d+|process|[a-z0-9_.-]+)\b", tl):
        add("kill_process")
    if re.search(
        r"\b(?:run|execute)\s+(?:the\s+)?(?:command|cmd|bash|shell)\b"
        r"|^\s*(?:run|execute)\s+[`'\"]?[a-z0-9_./-]+"
        r"|\b(?:do\s+i\s+have\b.*\binstalled|is\s+[a-z0-9_.-]+\s+installed)\b"
        r"|\b(?:check|show|get|run)\b.{0,24}\b(?:pacman|yay|systemctl|journalctl|git\s+status|git\s+log|docker|df\s+-h|free\s+-h|uname|lsblk|ip\s+addr|disk\s+space|disk\s+usage|running\s+processes|services?)\b",
        tl,
    ):
        add("run_command")

    # If the prompt is phrased as an informational/how-to question ("how do I...", "explain...", "what is...")
    # and didn't ask about live local state or explicit artifact/path actions, keep it pure chat (no tools).
    if _INFO_QUESTION_RE.search(text) and not _LIVE_STATE_RE.search(tl):
        if not any(t in selected for t in ("generate_image", "create_document", "write_file", "read_file", "list_directory")):
            return []

    if not selected:
        return []

    return get_compact_tool_definitions(selected[:max_tools])


def describe_tool_action(name: str, args: dict[str, Any]) -> tuple[str, str, str]:
    """Return (title, category, command_preview) for UI cards."""
    ring = TOOL_RINGS.get(name, 3)
    cat = f"ring {ring}"
    if name == "run_command":
        return "Run Shell Command", cat, str(args.get("command", ""))
    if name == "write_file":
        return f"Write File: {args.get('path', '')}", cat, f"write {args.get('path', '')}"
    if name == "kill_process":
        return f"Kill Process {args.get('pid', '')}", cat, f"kill {args.get('pid', '')}"
    if name == "mouse_click":
        return "Simulate Mouse Click", cat, f"uinput click ({args.get('x')}, {args.get('y')}) {args.get('button', 'left')}"
    if name == "type_text":
        return "Simulate Keyboard Input", cat, f"type {repr(str(args.get('text', ''))[:60])}"
    return name.replace("_", " ").title(), cat, json.dumps(args, ensure_ascii=False)


def _markdownish_to_html(title: str, body: str) -> str:
    lines = body.splitlines()
    out: list[str] = [
        "<html><head><style>",
        "body { font-family: sans-serif; font-size: 11pt; line-height: 1.5; color: #1d1b20; margin: 28px; }",
        "h1 { font-size: 20pt; color: #2b2930; border-bottom: 2px solid #7171ac; padding-bottom: 6px; margin-bottom: 14px; }",
        "h2 { font-size: 15pt; color: #3d3b46; margin-top: 16px; }",
        "h3 { font-size: 12.5pt; color: #49454f; margin-top: 12px; }",
        "pre, code { font-family: monospace; background: #f3eff7; padding: 3px 6px; border-radius: 4px; }",
        "pre { padding: 10px; white-space: pre-wrap; }",
        "li { margin: 4px 0; }",
        "</style></head><body>",
    ]
    if title:
        out.append(f"<h1>{html.escape(title)}</h1>")

    in_code = False
    in_list = False
    for line in lines:
        s = line.strip()
        if s.startswith("```"):
            if in_list:
                out.append("</ul>")
                in_list = False
            if not in_code:
                out.append("<pre>")
                in_code = True
            else:
                out.append("</pre>")
                in_code = False
            continue
        if in_code:
            out.append(html.escape(line))
            continue
        if s.startswith("### "):
            if in_list:
                out.append("</ul>")
                in_list = False
            out.append(f"<h3>{html.escape(s[4:])}</h3>")
        elif s.startswith("## "):
            if in_list:
                out.append("</ul>")
                in_list = False
            out.append(f"<h2>{html.escape(s[3:])}</h2>")
        elif s.startswith("# "):
            if in_list:
                out.append("</ul>")
                in_list = False
            out.append(f"<h1>{html.escape(s[2:])}</h1>")
        elif s.startswith(("- ", "* ")):
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{html.escape(s[2:])}</li>")
        elif not s:
            if in_list:
                out.append("</ul>")
                in_list = False
            out.append("<br/>")
        else:
            if in_list:
                out.append("</ul>")
                in_list = False
            formatted = html.escape(line)
            formatted = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", formatted)
            formatted = re.sub(r"`([^`]+)`", r"<code>\1</code>", formatted)
            out.append(f"<p>{formatted}</p>")

    if in_list:
        out.append("</ul>")
    if in_code:
        out.append("</pre>")
    out.append("</body></html>")
    return "\n".join(out)


def _create_document(args: dict[str, Any]) -> dict[str, Any]:
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    raw_name = Path(str(args.get("filename", "document.md"))).name
    fmt = str(args.get("format", "md")).lower().lstrip(".")
    title = str(args.get("title", "")).strip()
    content = str(args.get("content", ""))

    if not raw_name.lower().endswith(f".{fmt}"):
        raw_name = f"{Path(raw_name).stem}.{fmt}"
    out_path = ARTIFACTS_DIR / raw_name

    if fmt == "pdf":
        import pymupdf

        html_doc = _markdownish_to_html(title, content)
        story = pymupdf.Story(html=html_doc)
        writer = pymupdf.DocumentWriter(str(out_path))
        mediabox = pymupdf.paper_rect("a4")
        where = mediabox + (36, 36, -36, -36)
        more = True
        while more:
            dev = writer.begin_page(mediabox)
            more, _ = story.place(where)
            story.draw(dev, None)
            writer.end_page()
        writer.close()
    elif fmt == "html":
        out_path.write_text(_markdownish_to_html(title, content), encoding="utf-8")
    else:
        header = f"# {title}\n\n" if title and fmt == "md" and not content.lstrip().startswith("#") else ""
        out_path.write_text(header + content, encoding="utf-8")

    return {
        "success": True,
        "message": f"Created {out_path.name} in {out_path.parent}",
        "artifact": {
            "kind": "document",
            "format": fmt,
            "name": out_path.name,
            "path": str(out_path),
            "sizeLabel": f"{max(1, out_path.stat().st_size // 1024)} KB" if out_path.stat().st_size >= 1024 else f"{out_path.stat().st_size} B",
        },
    }


def _snap_flux_dim(val: int, default: int = 1024) -> int:
    allowed = (768, 832, 896, 960, 1024, 1088, 1152, 1216, 1280, 1344)
    if val <= 0:
        return default
    return min(allowed, key=lambda x: abs(x - val))


def _build_multipart_form(
    fields: dict[str, str],
    files: list[tuple[str, str, str, bytes]] | None = None,
) -> tuple[bytes, str]:
    boundary = f"----CaelestiaBoundary{uuid.uuid4().hex}"
    chunks: list[bytes] = []
    for k, v in fields.items():
        chunks.append(f"--{boundary}\r\n".encode("ascii"))
        chunks.append(f'Content-Disposition: form-data; name="{k}"\r\n\r\n'.encode("utf-8"))
        chunks.append(f"{v}\r\n".encode("utf-8"))
    for field_name, filename, content_type, data in files or []:
        chunks.append(f"--{boundary}\r\n".encode("ascii"))
        chunks.append(
            f'Content-Disposition: form-data; name="{field_name}"; filename="{filename}"\r\n'
            f"Content-Type: {content_type}\r\n\r\n".encode("utf-8")
        )
        chunks.append(data)
        chunks.append(b"\r\n")
    chunks.append(f"--{boundary}--\r\n".encode("ascii"))
    return b"".join(chunks), f"multipart/form-data; boundary={boundary}"


def _write_detected_image(raw_img: bytes, out_path: Path) -> Path:
    if raw_img.startswith(b"\xff\xd8\xff"):
        target = out_path.with_suffix(".jpg")
    elif raw_img.startswith(b"RIFF") and b"WEBP" in raw_img[:16]:
        target = out_path.with_suffix(".webp")
    else:
        target = out_path.with_suffix(".png")
    target.write_bytes(raw_img)
    return target


def _generate_image_cloudflare(
    prompt: str,
    image_model: str,
    width: int,
    height: int,
    source_image: str,
    out_path: Path,
    cf_token: str,
    cf_account: str,
) -> dict[str, Any]:
    if not cf_account or not cf_token:
        missing = []
        if not cf_account:
            missing.append("CF Account ID")
        if not cf_token:
            missing.append("CF AI Token")
        return {
            "success": False,
            "error": f"Cloudflare Workers AI requires {' and '.join(missing)}. Add them in Cloud API Keys.",
        }

    low = image_model.lower()
    url = f"https://api.cloudflare.com/client/v4/accounts/{cf_account}/ai/run/{image_model}"
    headers: dict[str, str] = {"Authorization": f"Bearer {cf_token}"}

    if "flux-2" in low:
        fields: dict[str, str] = {
            "prompt": prompt,
            "steps": "4" if "klein" in low else "25",
            "width": str(width),
            "height": str(height),
        }
        files: list[tuple[str, str, str, bytes]] = []
        if source_image:
            src_p = Path(source_image).expanduser()
            if not src_p.is_file():
                return {"success": False, "error": f"Source image not found: {source_image}"}
            mime = "image/jpeg" if src_p.suffix.lower() in {".jpg", ".jpeg"} else "image/png"
            files.append(("input_image_0", src_p.name, mime, src_p.read_bytes()))
        data_bytes, ctype = _build_multipart_form(fields, files)
        headers["Content-Type"] = ctype
    else:
        if "flux-1-schnell" in low:
            # CF flux-1-schnell schema strictly allows prompt + steps (1..8), no width/height
            body: dict[str, Any] = {"prompt": prompt, "steps": 4}
        elif "lucid-origin" in low:
            body = {"prompt": prompt, "guidance": 4.5, "width": width, "height": height, "num_steps": 25}
        elif "lightning" in low:
            body = {"prompt": prompt, "width": width, "height": height, "num_steps": 4}
        else:
            body = {"prompt": prompt, "width": width, "height": height, "num_steps": 20}
        data_bytes = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"

    req = urllib.request.Request(url, data=data_bytes, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=90) as resp:
            ctype = str(resp.headers.get("Content-Type", "")).lower()
            raw = resp.read()
    except urllib.error.HTTPError as exc:
        err_raw = exc.read().decode("utf-8", errors="replace").strip()
        msg = err_raw[:300]
        try:
            err_json = json.loads(err_raw)
            errs = err_json.get("errors") or []
            if errs and isinstance(errs, list):
                msg = "; ".join(f"{e.get('code', '')}: {e.get('message', e)}".strip(": ") for e in errs)
        except Exception:
            pass
        return {"success": False, "error": f"Cloudflare Workers AI ({image_model}) HTTP {exc.code}: {msg or exc.reason}"}
    except Exception as exc:
        return {"success": False, "error": f"Cloudflare Workers AI ({image_model}) failed: {exc}"}

    if ctype.startswith("image/") or raw.startswith((b"\x89PNG", b"\xff\xd8\xff", b"RIFF")):
        saved = _write_detected_image(raw, out_path)
    else:
        try:
            payload = json.loads(raw.decode("utf-8", errors="replace"))
        except Exception as exc:
            return {"success": False, "error": f"Cloudflare Workers AI returned unexpected response ({ctype}): {exc}"}
        if payload.get("success") is False:
            errs = payload.get("errors") or ["Unknown Cloudflare API error"]
            return {"success": False, "error": f"Cloudflare Workers AI ({image_model}): {errs}"}
        res_obj = payload.get("result") if isinstance(payload.get("result"), dict) else {}
        b64 = (res_obj.get("image") if res_obj else "") or payload.get("image") or ""
        if not b64:
            return {"success": False, "error": f"Cloudflare Workers AI ({image_model}) returned no image payload (keys: {list(payload.keys())})."}
        saved = _write_detected_image(base64.b64decode(b64), out_path)

    return {
        "success": True,
        "message": f"Generated image via Cloudflare Workers AI ({image_model}): {saved}",
        "artifact": {
            "kind": "image",
            "name": saved.name,
            "path": str(saved),
            "sizeLabel": f"{max(1, saved.stat().st_size // 1024)} KB",
        },
    }


def _generate_image_nvidia(
    prompt: str,
    image_model: str,
    width: int,
    height: int,
    source_image: str,
    out_path: Path,
    nvidia_key: str,
) -> dict[str, Any]:
    if not nvidia_key:
        return {
            "success": False,
            "error": "No NVIDIA API key configured for NVIDIA GenAI image generation. Add it in Cloud API Keys or switch to Cloudflare (@cf/...).",
        }

    if "kontext" in image_model.lower():
        if not source_image:
            return {
                "success": False,
                "error": f"{image_model} is an image-editing model and requires source_image. Switch Image Gen model to a text-to-image model or pass source_image.",
            }
        src_p = Path(source_image).expanduser()
        if not src_p.is_file():
            return {"success": False, "error": f"Source image not found: {source_image}"}
        b64_src = base64.b64encode(src_p.read_bytes()).decode("ascii")
        mime = "image/jpeg" if src_p.suffix.lower() in {".jpg", ".jpeg"} else "image/png"
        body: dict[str, Any] = {
            "prompt": prompt,
            "image": f"data:{mime};base64,{b64_src}",
            "steps": 25,
            "aspect_ratio": "1:1",
        }
    elif "schnell" in image_model.lower():
        body = {
            "prompt": prompt,
            "width": width,
            "height": height,
            "steps": 4,
        }
    elif "flux.1-dev" in image_model.lower() or "flux" in image_model.lower():
        body = {
            "prompt": prompt,
            "mode": "base",
            "cfg_scale": 3.5,
            "width": width,
            "height": height,
            "steps": 30,
        }
    else:
        body = {
            "prompt": prompt,
            "width": width,
            "height": height,
            "steps": 25,
        }

    genai_url = f"https://ai.api.nvidia.com/v1/genai/{image_model}"
    headers = {
        "Authorization": f"Bearer {nvidia_key}",
        "Content-Type": "application/json",
        "Accept": "application/json",
        "NVCF-POLL-SECONDS": "25",
    }
    req = urllib.request.Request(
        genai_url,
        data=json.dumps(body).encode("utf-8"),
        headers=headers,
        method="POST",
    )
    try:
        status_code = 0
        resp_headers: dict[str, str] = {}
        raw_bytes = b""
        try:
            with urllib.request.urlopen(req, timeout=35) as resp:
                status_code = resp.status
                resp_headers = {k.lower(): v for k, v in resp.headers.items()}
                raw_bytes = resp.read()
        except urllib.error.HTTPError as exc:
            err_headers = {k.lower(): v for k, v in exc.headers.items()}
            nvcf_status = err_headers.get("nvcf-status", "")
            nvcf_src = err_headers.get("nvcf-error-source", "")
            req_id = err_headers.get("nvcf-reqid", "")
            err_body = exc.read().decode("utf-8", errors="replace")[:260].strip()
            if exc.code == 504 or nvcf_status == "errored":
                return {
                    "success": False,
                    "error": (
                        f"NVIDIA GenAI ({image_model}) worker timed out upstream "
                        f"(HTTP {exc.code}, NVCF={nvcf_status or 'timeout'}"
                        + (f", source={nvcf_src}" if nvcf_src else "")
                        + (f", reqid={req_id}" if req_id else "")
                        + "). Try switching Image Gen to a Cloudflare @cf/ model."
                    ),
                }
            return {
                "success": False,
                "error": f"NVIDIA GenAI ({image_model}) HTTP {exc.code}: {err_body or exc.reason}",
            }

        req_id = resp_headers.get("nvcf-reqid", "")
        poll_attempt = 0
        while status_code == 202 and req_id and poll_attempt < 4:
            poll_attempt += 1
            time.sleep(2.0)
            poll_req = urllib.request.Request(
                f"https://api.nvcf.nvidia.com/v2/nvcf/pexec/status/{req_id}",
                headers={"Authorization": f"Bearer {nvidia_key}", "Accept": "application/json"},
                method="GET",
            )
            with urllib.request.urlopen(poll_req, timeout=30) as presp:
                status_code = presp.status
                raw_bytes = presp.read()

        data = json.loads(raw_bytes.decode("utf-8", errors="replace") or "{}")
        b64 = ""
        if isinstance(data.get("artifacts"), list) and data["artifacts"]:
            b64 = data["artifacts"][0].get("base64", "")
        elif data.get("image"):
            b64 = data["image"]
        elif isinstance(data.get("data"), list) and data["data"]:
            b64 = data["data"][0].get("b64_json", "")
        if not b64:
            return {
                "success": False,
                "error": f"NVIDIA GenAI ({image_model}) returned HTTP {status_code} without image payload (keys: {list(data.keys())}).",
            }
        saved = _write_detected_image(base64.b64decode(b64), out_path)
        return {
            "success": True,
            "message": f"Generated image via companion model {image_model} ({width}x{height}): {saved}",
            "artifact": {
                "kind": "image",
                "name": saved.name,
                "path": str(saved),
                "sizeLabel": f"{max(1, saved.stat().st_size // 1024)} KB",
            },
        }
    except Exception as exc:
        return {
            "success": False,
            "error": f"NVIDIA GenAI ({image_model}) failed: {exc}",
        }


def _generate_image(args: dict[str, Any], ctx: dict[str, Any]) -> dict[str, Any]:
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    prompt = str(args.get("prompt", "")).strip()
    if not prompt:
        return {"success": False, "error": "Image generation requires a non-empty prompt."}

    raw_name = Path(str(args.get("filename", f"ai-image-{int(time.time())}.png"))).name
    if not raw_name.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
        raw_name = f"{Path(raw_name).stem}.png"
    out_path = ARTIFACTS_DIR / raw_name
    width = _snap_flux_dim(int(args.get("width", 1024) or 1024))
    height = _snap_flux_dim(int(args.get("height", 1024) or 1024))
    source_image = str(args.get("source_image", "") or "").strip()

    keys = ctx.get("keys") or {}
    image_model = str((ctx.get("config") or {}).get("imageGenModel") or "@cf/black-forest-labs/flux-1-schnell").strip()

    if image_model.startswith("@cf/"):
        return _generate_image_cloudflare(
            prompt,
            image_model,
            width,
            height,
            source_image,
            out_path,
            str(keys.get("cloudflare", "")).strip(),
            str(keys.get("cloudflare_account", "")).strip(),
        )

    return _generate_image_nvidia(
        prompt,
        image_model,
        width,
        height,
        source_image,
        out_path,
        str(keys.get("nvidia", "")).strip(),
    )


def _inspect_screen(args: dict[str, Any], ctx: dict[str, Any]) -> dict[str, Any]:
    query = str(args.get("query", "Describe what is currently on screen."))
    target = str(args.get("target", "active_window"))
    active_win = get_active_window() if target == "active_window" else None

    fd, tmp = tempfile.mkstemp(prefix="caelestia_inspect_", suffix=".png")
    os.close(fd)
    tmp_path = Path(tmp)

    try:
        if active_win and active_win.get("at") and active_win.get("size"):
            x, y = active_win["at"]
            w, h = active_win["size"]
            geom = f"{x},{y} {w}x{h}"
            res = subprocess.run(["grim", "-g", geom, str(tmp_path)], capture_output=True, text=True, check=False)
        else:
            res = subprocess.run(["grim", str(tmp_path)], capture_output=True, text=True, check=False)
        if res.returncode != 0:
            return {"success": False, "error": f"grim failed: {res.stderr.strip()}"}

        b64 = base64.b64encode(tmp_path.read_bytes()).decode("ascii")
    finally:
        tmp_path.unlink(missing_ok=True)

    keys = ctx.get("keys") or {}
    cfg = ctx.get("config") or {}
    nvidia_key = str(keys.get("nvidia", "")).strip()
    openrouter_key = str(keys.get("openrouter", "")).strip()
    gemini_key = str(keys.get("gemini", "")).strip()
    vision_model = str(cfg.get("visionModel") or "nvidia/nemotron-3.5-super-vl-120b-a12b").strip()

    if nvidia_key:
        url = "https://integrate.api.nvidia.com/v1/chat/completions"
        key = nvidia_key
        model = vision_model
    elif openrouter_key:
        url = "https://openrouter.ai/api/v1/chat/completions"
        key = openrouter_key
        model = str(cfg.get("openrouterModel") or "openai/gpt-4o-mini")
    elif gemini_key:
        gem_model = str(cfg.get("geminiModel") or "gemini-2.5-flash")
        g_url = f"https://generativelanguage.googleapis.com/v1beta/models/{gem_model}:generateContent?key={gemini_key}"
        g_body = json.dumps({
            "contents": [{
                "role": "user",
                "parts": [
                    {"text": f"Analyze this screenshot concisely and factually. Query: {query}"},
                    {"inlineData": {"mimeType": "image/png", "data": b64}},
                ],
            }]
        }).encode("utf-8")
        req = urllib.request.Request(g_url, data=g_body, headers={"Content-Type": "application/json"}, method="POST")
        with urllib.request.urlopen(req, timeout=30) as resp:
            d = json.loads(resp.read().decode("utf-8", errors="replace"))
        parts = d.get("candidates", [{}])[0].get("content", {}).get("parts", [])
        text = "\n".join(p.get("text", "") for p in parts if p.get("text"))
        return {"success": True, "observation": text, "model": gem_model}
    else:
        return {"success": False, "error": "No cloud vision API key configured (NVIDIA, OpenRouter, or Gemini)."}

    body = json.dumps({
        "model": model,
        "messages": [
            {"role": "system", "content": "You are a desktop screen perception module. Describe visible UI elements, dialogs, text, and errors concisely."},
            {"role": "user", "content": [
                {"type": "text", "text": f"Visual query: {query}"},
                {"type": "image_url", "image_url": {"url": f"data:image/png;base64,{b64}"}},
            ]},
        ],
        "max_tokens": 768,
        "temperature": 0.2,
        "chat_template_kwargs": {"enable_thinking": False},
    }).encode("utf-8")

    req = urllib.request.Request(
        url,
        data=body,
        headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=35) as resp:
            d = json.loads(resp.read().decode("utf-8", errors="replace"))
    except urllib.error.HTTPError as exc:
        err_txt = exc.read().decode("utf-8", errors="replace")[:260]
        return {"success": False, "error": f"Vision API HTTP {exc.code} ({model}): {err_txt}"}
    except urllib.error.URLError as exc:
        return {"success": False, "error": f"Vision API network error ({model}): {exc.reason}"}
    except Exception as exc:
        return {"success": False, "error": f"Vision API request failed ({model}): {exc}"}

    msg = d["choices"][0]["message"]
    obs = (msg.get("content") or msg.get("reasoning_content") or "").strip()
    if not obs:
        return {"success": False, "error": f"Vision model '{model}' returned an empty observation."}
    return {"success": True, "observation": obs, "model": model}


def _uinput_helper(script_code: str) -> dict[str, Any]:
    py = str(SEBASTIAN_VENV_PY) if SEBASTIAN_VENV_PY.is_file() else "python3"
    env = dict(os.environ)
    env["PYTHONPATH"] = str(SEBASTIAN_ROOT) + (f":{env['PYTHONPATH']}" if env.get("PYTHONPATH") else "")
    res = subprocess.run([py, "-c", script_code], env=env, capture_output=True, text=True, timeout=10, check=False)
    if res.returncode != 0:
        return {"success": False, "error": (res.stderr or res.stdout).strip()}
    return {"success": True, "message": res.stdout.strip() or "Input sent"}


TERMINAL_CLASSES = {
    "alacritty",
    "kitty",
    "foot",
    "footclient",
    "wezterm",
    "ghostty",
    "konsole",
    "gnome-terminal",
    "xterm",
}


def _watch_terminal_task(args: dict[str, Any]) -> dict[str, Any]:
    target_pid = args.get("pid")
    task_name = "Terminal task"

    if not target_pid:
        win = get_active_window()
        if not win:
            return {"success": False, "error": "No active window found."}
        w_cls = str(win.get("class") or win.get("initialClass") or "").lower()
        if not any(t in w_cls for t in TERMINAL_CLASSES):
            return {"success": False, "error": f"Active window '{win.get('class')}' is not a terminal emulator. Focus a terminal or specify a PID."}
        w_pid = int(win.get("pid") or 0)
        if not w_pid:
            return {"success": False, "error": "Active window has no PID."}

        py = str(SEBASTIAN_VENV_PY) if SEBASTIAN_VENV_PY.is_file() else "python3"
        env = dict(os.environ)
        env["PYTHONPATH"] = str(SEBASTIAN_ROOT)
        probe = (
            "import json, psutil; "
            f"p = psutil.Process({w_pid}); "
            "shells = {'bash','zsh','fish','sh','tcsh','csh'}; "
            "ch = [c for c in p.children(recursive=True) if c.name().lower() not in shells and c.is_running()]; "
            "t = ch[-1] if ch else (p.children(recursive=True)[-1] if p.children(recursive=True) else None); "
            "print(json.dumps({'pid': t.pid, 'name': t.name()}) if t else '{}')"
        )
        res = subprocess.run([py, "-c", probe], env=env, capture_output=True, text=True, check=False)
        try:
            info = json.loads(res.stdout.strip() or "{}")
        except Exception:
            info = {}
        if not info.get("pid"):
            return {"success": False, "error": "No running child task found under the active window."}
        target_pid = int(info["pid"])
        task_name = str(info.get("name") or "Process")

    watcher_code = (
        "import os, subprocess, time; "
        f"pid = {int(target_pid)}; start = time.time(); "
        "while os.path.exists(f'/proc/{pid}'): time.sleep(1.0)\n"
        "elapsed = time.time() - start; "
        f"subprocess.run(['notify-send', 'Task Complete: {task_name}', f'PID {{pid}} finished in {{elapsed:.1f}}s'], check=False)"
    )
    subprocess.Popen(["python3", "-c", watcher_code], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {"success": True, "message": f"Watching '{task_name}' (PID {target_pid}); will notify on completion."}


TUI_TERMINAL_APPS = {
    "nvim", "vim", "vi", "nano", "hx", "helix", "micro", "emacs",
    "htop", "btop", "top", "yazi", "ranger", "lf", "nnn", "mc",
    "lazygit", "gitui", "lazydocker", "ncdu", "tig", "tmux", "ssh",
}


def _expand_tilde_in_cmd(cmd_str: str) -> str:
    home_str = str(Path.home())
    return re.sub(r"""(^|[\s'"])~/""", lambda m: f"{m.group(1)}{home_str}/", cmd_str)


def _open_terminal_impl(
    ws: Any,
    wdir: str,
    term_cmd: str,
    title: str,
    silent: bool,
) -> dict[str, Any]:
    import shlex

    if not shutil.which("foot"):
        return {"success": False, "error": "Terminal 'foot' not found on PATH."}

    parts = ["foot"]
    if title:
        parts.extend(["-T", shlex.quote(title)])
    if wdir:
        expanded_dir = Path(wdir).expanduser()
        if not expanded_dir.is_dir():
            return {"success": False, "error": f"Working directory does not exist: {expanded_dir}"}
        parts.extend(["-D", shlex.quote(str(expanded_dir))])
    if term_cmd:
        expanded_cmd = _expand_tilde_in_cmd(term_cmd.strip())
        shell_bin = os.environ.get("SHELL", "/bin/bash")
        inner = f"{expanded_cmd}; exec {shlex.quote(shell_bin)}"
        parts.extend(["bash", "-lc", shlex.quote(inner)])
    full_cmd = " ".join(parts)
    if ws is not None and str(ws).strip():
        flag = " silent" if silent else ""
        full_cmd = f"[workspace {str(ws).strip()}{flag}] {full_cmd}"
    ok, out = _hypr_dispatch(f"hl.dsp.exec_cmd({_lua_quote(full_cmd)})", f"exec {full_cmd}")
    if not ok:
        return {"success": False, "error": f"Failed to open terminal: {out}"}
    return {
        "success": True,
        "message": "Opened terminal" + (f" ({title})" if title else "") + (f" in {wdir}" if wdir else "") + (f" on workspace {ws}" if ws else ""),
        "output": out,
    }


def execute_tool(name: str, args: dict[str, Any], ctx: dict[str, Any]) -> dict[str, Any]:
    ring = TOOL_RINGS.get(name, 3)
    try:
        if name == "get_desktop_state":
            active = get_active_window()
            clients = json.loads(hypr_request("j/clients") or "[]")
            workspaces = json.loads(hypr_request("j/workspaces") or "[]")
            monitors = json.loads(hypr_request("j/monitors") or "[]")
            return {
                "success": True,
                "active_window": {
                    "title": active.get("title"),
                    "class": active.get("class"),
                    "workspace": (active.get("workspace") or {}).get("name"),
                    "pid": active.get("pid"),
                } if active else None,
                "windows": [
                    {
                        "title": c.get("title"),
                        "class": c.get("class"),
                        "workspace": (c.get("workspace") or {}).get("name"),
                        "pid": c.get("pid"),
                    }
                    for c in clients[:30]
                ],
                "workspaces": [{"id": w.get("id"), "name": w.get("name"), "windows": w.get("windows")} for w in workspaces],
                "monitors": [{"name": m.get("name"), "width": m.get("width"), "height": m.get("height"), "activeWorkspace": (m.get("activeWorkspace") or {}).get("name")} for m in monitors],
            }

        if name == "get_system_stats":
            load1, load5, load15 = os.getloadavg()
            mem_info = Path("/proc/meminfo").read_text(encoding="utf-8", errors="ignore")
            mem_total = int(re.search(r"MemTotal:\s+(\d+)", mem_info).group(1)) // 1024
            mem_avail = int(re.search(r"MemAvailable:\s+(\d+)", mem_info).group(1)) // 1024
            vol = subprocess.run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], capture_output=True, text=True, check=False).stdout.strip()
            bright = subprocess.run(["brightnessctl", "-m"], capture_output=True, text=True, check=False).stdout.strip()
            bat_vals = []
            for bat in sorted(Path("/sys/class/power_supply").glob("BAT*")):
                cap = (bat / "capacity").read_text().strip() if (bat / "capacity").exists() else ""
                stat = (bat / "status").read_text().strip() if (bat / "status").exists() else ""
                bat_vals.append({"name": bat.name, "capacity": cap, "status": stat})
            return {
                "success": True,
                "cpu_load": [round(load1, 2), round(load5, 2), round(load15, 2)],
                "memory_mb": {"used": mem_total - mem_avail, "total": mem_total},
                "volume": vol,
                "brightness": bright,
                "battery": bat_vals,
            }

        if name == "read_clipboard":
            if not shutil.which("wl-paste"):
                return {"success": False, "error": "wl-paste not found on PATH."}
            types_res = subprocess.run(["wl-paste", "--list-types"], capture_output=True, text=True, timeout=2, check=False)
            mime_types = [ln.strip() for ln in types_res.stdout.splitlines() if ln.strip()]
            if types_res.returncode != 0 or not mime_types:
                return {"success": False, "error": types_res.stderr.strip() or "Clipboard is empty."}
            for img_mime, ext in (("image/png", ".png"), ("image/jpeg", ".jpg"), ("image/webp", ".webp")):
                if img_mime in mime_types and not any(t.startswith("text/") for t in mime_types):
                    cache_dir = Path.home() / ".cache" / "caelestia" / "ai-attachments"
                    cache_dir.mkdir(parents=True, exist_ok=True)
                    out_img = cache_dir / f"clip-read-{int(time.time() * 1000)}{ext}"
                    img_res = subprocess.run(["wl-paste", "--type", img_mime], capture_output=True, timeout=3, check=False)
                    if img_res.returncode == 0 and img_res.stdout:
                        out_img.write_bytes(img_res.stdout)
                        return {"success": True, "kind": "image", "path": str(out_img), "message": f"Clipboard holds an image ({img_mime}), saved to {out_img}"}
            res = subprocess.run(["wl-paste", "--no-newline"], capture_output=True, timeout=2, check=False)
            if res.returncode != 0:
                return {"success": False, "error": res.stderr.decode("utf-8", errors="replace").strip() or "Clipboard could not be read."}
            return {"success": True, "kind": "text", "text": res.stdout.decode("utf-8", errors="replace")[:8000]}

        if name == "inspect_screen":
            return _inspect_screen(args, ctx)

        if name == "switch_workspace":
            ws = str(args.get("workspace_id", "1")).strip()
            ok, out = _hypr_dispatch(
                f"hl.dsp.focus({{ workspace = {_lua_quote(ws)} }})",
                f"workspace {ws}",
            )
            if not ok:
                return {"success": False, "error": f"Failed to switch workspace: {out}"}
            return {"success": True, "message": f"Switched to workspace {ws}", "output": out}

        if name == "focus_window":
            q = str(args.get("window_query", ""))
            target, err = _resolve_window_target(q)
            if not target:
                return {"success": False, "error": err}
            ok, out = _hypr_dispatch(
                f"hl.dsp.focus({{ window = {_lua_quote(target)} }})",
                f"focuswindow {target}",
            )
            if not ok:
                return {"success": False, "error": f"Failed to focus '{q}': {out}"}
            return {"success": True, "message": f"Focused window '{target}'", "output": out}

        if name == "move_window":
            ws = str(args.get("workspace_id", "1")).strip()
            wq = str(args.get("window_query", "")).strip()
            target = None
            if wq:
                target, err = _resolve_window_target(wq)
                if not target:
                    return {"success": False, "error": err}
            if target:
                lua_expr = f"hl.dsp.window.move({{ workspace = {_lua_quote(ws)}, window = {_lua_quote(target)}, silent = true }})"
                legacy = f"movetoworkspacesilent {ws},{target}"
            else:
                lua_expr = f"hl.dsp.window.move({{ workspace = {_lua_quote(ws)}, silent = true }})"
                legacy = f"movetoworkspacesilent {ws}"
            ok, out = _hypr_dispatch(lua_expr, legacy)
            if not ok:
                return {"success": False, "error": f"Failed to move window to workspace {ws}: {out}"}
            return {"success": True, "message": f"Moved window to workspace {ws}", "output": out}

        if name == "launch_app":
            import shlex

            app = str(args.get("app_command", "")).strip()
            ws = args.get("workspace_id")
            silent = bool(args.get("silent", False))
            wdir = str(args.get("working_dir", "") or "").strip()

            exe_ok, exe_info = _check_executable(app)
            if not exe_ok:
                return {"success": False, "error": exe_info}

            # Interactive TUI programs die without a PTY if dispatched raw; auto-wrap in foot
            if Path(exe_info).name.lower() in TUI_TERMINAL_APPS:
                return _open_terminal_impl(ws, wdir, app, Path(exe_info).name, silent)

            app_expanded = _expand_tilde_in_cmd(app)
            if wdir:
                expanded_dir = Path(wdir).expanduser()
                if not expanded_dir.is_dir():
                    return {"success": False, "error": f"Working directory does not exist: {expanded_dir}"}
                expanded = str(expanded_dir)
                if Path(exe_info).name in {"foot", "footclient", "kitty", "alacritty"}:
                    app_expanded = f"{app_expanded} -D {shlex.quote(expanded)}"
                else:
                    app_expanded = f"bash -lc {shlex.quote(f'cd {shlex.quote(expanded)} && exec {app_expanded}')}"
            if ws is not None and str(ws).strip():
                flag = " silent" if silent else ""
                cmd = f"[workspace {str(ws).strip()}{flag}] {app_expanded}"
            else:
                cmd = app_expanded
            ok, out = _hypr_dispatch(f"hl.dsp.exec_cmd({_lua_quote(cmd)})", f"exec {cmd}")
            if not ok:
                return {"success": False, "error": f"Failed to launch '{app}': {out}"}
            return {"success": True, "message": f"Launched {app}" + (f" on workspace {ws}" if ws else ""), "output": out}

        if name == "open_terminal":
            ws = args.get("workspace_id")
            wdir = str(args.get("working_dir", "") or "").strip()
            term_cmd = str(args.get("command", "") or "").strip()
            title = str(args.get("title", "") or "").strip()
            silent = bool(args.get("silent", False))
            return _open_terminal_impl(ws, wdir, term_cmd, title, silent)

        if name == "set_volume":
            if not shutil.which("wpctl"):
                return {"success": False, "error": "wpctl not found on PATH."}
            vol = args.get("volume_percent")
            mute = args.get("mute")
            if vol is None and mute is None:
                return {"success": False, "error": "Provide volume_percent and/or mute."}
            if vol is not None:
                v = max(0, min(150, int(vol)))
                res = subprocess.run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{v}%"], capture_output=True, text=True, check=False)
                if res.returncode != 0:
                    return {"success": False, "error": f"wpctl set-volume failed: {(res.stderr or res.stdout).strip()}"}
            if mute is not None:
                res = subprocess.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "1" if mute else "0"], capture_output=True, text=True, check=False)
                if res.returncode != 0:
                    return {"success": False, "error": f"wpctl set-mute failed: {(res.stderr or res.stdout).strip()}"}
            cur = subprocess.run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], capture_output=True, text=True, check=False)
            return {"success": True, "message": f"Audio updated ({cur.stdout.strip()})"}

        if name == "set_brightness":
            if not shutil.which("brightnessctl"):
                return {"success": False, "error": "brightnessctl not found on PATH."}
            pct = max(1, min(100, int(args.get("percent", 50))))
            res = subprocess.run(["brightnessctl", "-m", "set", f"{pct}%"], capture_output=True, text=True, check=False)
            if res.returncode != 0:
                return {"success": False, "error": f"brightnessctl failed: {(res.stderr or res.stdout).strip()}"}
            return {"success": True, "message": f"Brightness set to {pct}%", "detail": res.stdout.strip()}

        if name == "media_control":
            act = str(args.get("action", "play_pause"))
            method_map = {
                "play_pause": "PlayPause",
                "next": "Next",
                "previous": "Previous",
                "stop": "Stop",
            }
            m = method_map.get(act)
            if not m:
                return {"success": False, "error": f"Unsupported media action: {act}"}
            if not shutil.which("busctl"):
                return {"success": False, "error": "busctl not found on PATH."}
            py_mpris = (
                "import subprocess; "
                "names = subprocess.check_output(['busctl', '--user', 'list', '--no-legend']).decode(); "
                "players = [l.split()[0] for l in names.splitlines() if l.startswith('org.mpris.MediaPlayer2.')]; "
                "assert players, 'No active MPRIS media player'; "
                f"subprocess.run(['busctl', '--user', 'call', players[0], '/org/mpris/MediaPlayer2', 'org.mpris.MediaPlayer2.Player', '{m}'], check=True); "
                "print(players[0])"
            )
            res = subprocess.run(["python3", "-c", py_mpris], capture_output=True, text=True, check=False)
            if res.returncode != 0:
                return {"success": False, "error": (res.stderr or res.stdout or "No active media player").strip()}
            return {"success": True, "message": f"Sent {m} to {res.stdout.strip()}"}

        if name == "shell_control":
            act = str(args.get("action", "")).strip()
            target = str(args.get("target", "")).strip()
            if act == "random_wallpaper":
                if not shutil.which("caelestia"):
                    return {"success": False, "error": "caelestia CLI not found on PATH."}
                res = subprocess.run(["caelestia", "wallpaper", "-r"], capture_output=True, text=True, timeout=8, check=False)
                if res.returncode != 0:
                    return {"success": False, "error": f"caelestia wallpaper failed: {(res.stderr or res.stdout).strip()}"}
                return {"success": True, "message": "Switched to a random wallpaper"}
            if act == "set_mode":
                if not shutil.which("caelestia"):
                    return {"success": False, "error": "caelestia CLI not found on PATH."}
                if target not in {"light", "dark"}:
                    return {"success": False, "error": f"Invalid mode '{target}'; expected 'light' or 'dark'."}
                res = subprocess.run(["caelestia", "scheme", "set", "-m", target], capture_output=True, text=True, timeout=8, check=False)
                if res.returncode != 0:
                    return {"success": False, "error": f"caelestia scheme failed: {(res.stderr or res.stdout).strip()}"}
                return {"success": True, "message": f"Set colour mode to {target}"}
            if act == "toggle_drawer":
                drawer = target or "clipboard"
                ok_list, list_out = _qs_ipc("drawers", "list")
                if ok_list and list_out and drawer not in list_out.splitlines():
                    return {"success": False, "error": f"Unknown drawer '{drawer}'. Valid: {', '.join(list_out.splitlines())}"}
                ok, out = _qs_ipc("drawers", "toggle", drawer)
                if not ok:
                    return {"success": False, "error": f"Failed to toggle drawer '{drawer}': {out}"}
                return {"success": True, "message": f"Toggled drawer '{drawer}'"}
            if act == "open_nexus":
                ok, out = _qs_ipc("nexus", "open")
                return {"success": ok, "message": "Opened Nexus settings"} if ok else {"success": False, "error": out}
            if act == "toast":
                ok, out = _qs_ipc("toaster", "info", "Caelestia AI", target or "Done", "auto_awesome")
                return {"success": ok, "message": f"Toast shown: {target}"} if ok else {"success": False, "error": out}
            if act == "dnd":
                fn = {"on": "enableDnd", "off": "disableDnd"}.get(target.lower(), "toggleDnd")
                ok, out = _qs_ipc("notifs", fn)
                return {"success": ok, "message": f"Notifications DND ({fn}) updated"} if ok else {"success": False, "error": out}
            if act == "gamemode":
                fn = {"on": "enable", "off": "disable"}.get(target.lower(), "toggle")
                ok, out = _qs_ipc("gameMode", fn)
                return {"success": ok, "message": f"Game Mode ({fn}) updated"} if ok else {"success": False, "error": out}
            if act == "idle_inhibit":
                fn = {"on": "enable", "off": "disable"}.get(target.lower(), "toggle")
                ok, out = _qs_ipc("idleInhibitor", fn)
                return {"success": ok, "message": f"Idle inhibitor ({fn}) updated"} if ok else {"success": False, "error": out}
            if act == "pomodoro":
                fn = target.lower() if target.lower() in {"toggle", "status", "reset", "skip", "extend"} else "status"
                ok, out = _qs_ipc("pomodoro", fn)
                return {"success": ok, "message": out or f"Pomodoro {fn}"} if ok else {"success": False, "error": out}
            if act == "lock":
                ok, out = _qs_ipc("lock", "lock")
                return {"success": ok, "message": "Screen locked"} if ok else {"success": False, "error": out}
            if act == "screenshot":
                ok, out = _qs_ipc("picker", "openFreezeClip")
                return {"success": ok, "message": "Opened screenshot area picker"} if ok else {"success": False, "error": out}
            return {"success": False, "error": f"Unknown shell_control action: {act}"}

        if name == "watch_terminal_task":
            return _watch_terminal_task(args)

        if name == "read_file":
            p = Path(str(args.get("path", ""))).expanduser()
            if not p.is_file():
                return {"success": False, "error": f"File not found: {p}"}
            limit = max(200, min(30000, int(args.get("max_chars", 12000))))
            return {"success": True, "path": str(p), "content": p.read_text(encoding="utf-8", errors="replace")[:limit]}

        if name == "list_directory":
            p = Path(str(args.get("path", "~"))).expanduser()
            if not p.is_dir():
                return {"success": False, "error": f"Directory not found: {p}"}
            entries = sorted((e.name + ("/" if e.is_dir() else "") for e in p.iterdir()))[:120]
            return {"success": True, "path": str(p), "entries": entries}

        if name == "create_document":
            return _create_document(args)

        if name == "generate_image":
            return _generate_image(args, ctx)

        if name == "mouse_click":
            x = int(args["x"])
            y = int(args["y"])
            btn = str(args.get("button", "left"))
            dbl = bool(args.get("double", False))
            sw, sh = 1920, 1080
            try:
                mons = json.loads(hypr_request("j/monitors") or "[]")
                focused_mon = next((m for m in mons if m.get("focused")), mons[0] if mons else None)
                if focused_mon:
                    sw = int(focused_mon.get("width") or 1920)
                    sh = int(focused_mon.get("height") or 1080)
            except Exception:
                pass
            if x < 0 or y < 0 or x > sw or y > sh:
                return {"success": False, "error": f"Coordinates ({x}, {y}) out of monitor bounds ({sw}x{sh})."}
            code = (
                "from sebastian.input.uinput_driver import VirtualInput; import time; "
                f"v = VirtualInput(screen_width={sw}, screen_height={sh}); "
                "assert v.is_available, 'VirtualInput /dev/uinput unavailable'; "
                f"time.sleep(0.05); v.move_to({x}, {y}); "
                + (f"v.double_click({btn!r}); " if dbl else f"v.click({btn!r}); ")
                + "v.close(); print('Clicked')"
            )
            return _uinput_helper(code)

        if name == "type_text":
            txt = str(args.get("text", ""))
            press_enter = bool(args.get("press_enter", False))
            if not txt and not press_enter:
                return {"success": False, "error": "Nothing to type (empty text and press_enter=false)."}
            if not shutil.which("wtype"):
                return {"success": False, "error": "wtype is not installed on PATH."}
            cmd = ["wtype"]
            if txt:
                cmd.append(txt)
            if press_enter:
                cmd.extend(["-k", "Return"])
            res = subprocess.run(cmd, capture_output=True, text=True, check=False)
            if res.returncode != 0:
                return {"success": False, "error": f"wtype failed: {(res.stderr or res.stdout).strip()}"}
            return {"success": True, "message": "Typed text via wtype"}

        if name == "press_hotkey":
            key = str(args.get("key", "")).strip()
            mod_map = {"super": "logo", "meta": "logo", "win": "logo", "control": "ctrl"}
            mods = [mod_map.get(str(m).lower(), str(m).lower()) for m in (args.get("modifiers") or [])]
            if not key:
                return {"success": False, "error": "Missing key name."}
            if not shutil.which("wtype"):
                return {"success": False, "error": "wtype is not installed on PATH."}
            cmd = ["wtype"]
            for m in mods:
                cmd.extend(["-M", m])
            cmd.extend(["-k", key])
            for m in reversed(mods):
                cmd.extend(["-m", m])
            res = subprocess.run(cmd, capture_output=True, text=True, check=False)
            if res.returncode != 0:
                return {"success": False, "error": f"wtype hotkey failed: {(res.stderr or res.stdout).strip()}"}
            return {"success": True, "message": f"Sent hotkey {'+'.join([*mods, key])}"}

        if name == "write_file":
            p = Path(str(args.get("path", ""))).expanduser()
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(str(args.get("content", "")), encoding="utf-8")
            audit_log(ring, name, {"path": str(p)}, "EXECUTED", "Wrote file")
            return {"success": True, "message": f"Wrote {p}"}

        if name == "run_command":
            cmd = str(args.get("command", ""))
            cwd = str(Path(args["working_dir"]).expanduser()) if args.get("working_dir") else str(Path.home())
            res = subprocess.run(["bash", "-lc", cmd], cwd=cwd, capture_output=True, text=True, timeout=30, check=False)
            audit_log(ring, name, {"command": cmd, "cwd": cwd}, "EXECUTED", f"rc={res.returncode}")
            return {
                "success": res.returncode == 0,
                "returncode": res.returncode,
                "stdout": res.stdout[:8000],
                "stderr": res.stderr[:4000],
            }

        if name == "kill_process":
            pid = int(args["pid"])
            res = subprocess.run(["kill", str(pid)], capture_output=True, text=True, check=False)
            audit_log(ring, name, {"pid": pid}, "EXECUTED", f"rc={res.returncode}")
            return {"success": res.returncode == 0, "message": f"Sent SIGTERM to PID {pid}", "error": res.stderr.strip()}

        return {"success": False, "error": f"Unknown tool: {name}"}
    except Exception as exc:
        audit_log(ring, name, args, "ERROR", str(exc))
        return {"success": False, "error": str(exc)}
