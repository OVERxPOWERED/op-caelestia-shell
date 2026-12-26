#!/usr/bin/env python3
"""Lets the Caelestia bar show when Claude Code, Codex or Antigravity is working or needs an answer.

    caelestia-activity.py [claude|codex|agy]

It is a hook for Claude Code and Codex, and a status line command for Antigravity (agy), whose hooks
do not report questions. Setup is described in docs/activities.md. It always exits with 0 and says
nothing that could influence the agent. It leaves one empty file per session in the runtime folder;
its name holds the state, the tool being asked about and the project folder's name, nothing else:
    <agent>-<session>.<pid>.<start time>.<working|ask|done|failed>.<tool>.<project>
"""

import json
import os
import re
import sys
import time

# Shorter turns end without a tick, like short terminal commands
MIN_SECS = 10
QUESTIONS = ("AskUserQuestion", "ExitPlanMode")
AGENT = sys.argv[1] if len(sys.argv) > 1 else "claude"


def clean(text: str) -> str:
    return re.sub(r"[^\w-]", "-", text)[:40]


def agent_pid() -> int:
    """The agent's process: the nearest ancestor that is not a shell."""
    pid = os.getppid()
    for _ in range(4):
        with open(f"/proc/{pid}/comm") as f:
            if f.read().strip() not in ("sh", "bash", "dash", "zsh", "fish"):
                break
        with open(f"/proc/{pid}/stat") as f:
            pid = int(f.read().rsplit(")", 1)[1].split()[1])
    return pid


def agy_event(data: dict, state: str) -> tuple[str, str]:
    """What the hook event would have been, from the state agy hands to its status line."""
    now = data.get("agent_state")
    if data.get("tool_confirmation_pending"):
        return "PermissionRequest", ""
    if now == "tool_use":
        # Despite its name only seen while a question is on the screen
        return "PermissionRequest", "AskUserQuestion"
    if now == "working":
        return ("ElicitationResult" if state == "ask" else "" if state == "working" else "UserPromptSubmit"), ""
    if state in ("working", "ask"):
        return {"idle": "Stop", "error": "StopFailure"}.get(now, ""), ""
    return "", ""


def main() -> None:
    data = json.load(sys.stdin)
    if AGENT == "codex" and data["hook_event_name"] == "Stop":
        # Codex wants an answer in JSON to this one; an empty object changes nothing
        print("{}")
    folder = os.path.join(os.environ["XDG_RUNTIME_DIR"], "caelestia-activity")
    if not os.path.isdir(folder):
        return
    # The end of a session id, as Codex starts them with the time. One agy window has one status line.
    session = f"{AGENT}-{agent_pid() if AGENT == 'agy' else clean(data['session_id'][-8:])}"

    old = next((n for n in os.listdir(folder) if n.startswith(session + ".")), None)
    _, pid, start, state, asked, project = old.split(".") if old else ("", "", "", "", "", "")

    if AGENT == "agy":
        event, tool = agy_event(data, state)
        if not event:
            return
    else:
        event = data["hook_event_name"]
        tool = clean(data.get("tool_name") or "")

    if event == "UserPromptSubmit":
        new = "working"
        start = ""
    elif event == "PermissionRequest" or (event == "PreToolUse" and tool in QUESTIONS):
        new = "ask"
    elif event == "Elicitation":
        new, tool = "ask", "Elicitation"
    elif event in ("PostToolUse", "PostToolUseFailure"):
        # Another tool finishing does not mean the question was answered
        if state != "ask" or asked != tool:
            return
        new = "working"
    elif event in ("ElicitationResult", "PostToolBatch"):
        if state != "ask":
            return
        new = "working"
    elif event == "Stop":
        # Claude Code carries on by itself once its subagents are done
        busy = any(t.get("type") == "subagent" for t in data.get("background_tasks") or [])
        new = "working" if busy else "done"
    elif event == "StopFailure":
        new = "failed"
    else:  # Interrupt, SessionEnd
        new = ""

    if new == "done" and (not start or time.time() - int(start) < MIN_SECS):
        new = ""
    if not new:
        if old:
            os.unlink(os.path.join(folder, old))
        return
    if new == state and asked == (tool if new == "ask" else ""):
        return

    name = ".".join(
        (
            session,
            pid or str(agent_pid()),
            start or str(int(time.time())),
            new,
            tool if new == "ask" else "",
            project or clean(os.path.basename(data.get("cwd") or "")),
        )
    )
    path = os.path.join(folder, name)
    if old:
        # The file's time tells the shell since when Claude has been waiting
        os.utime(os.path.join(folder, old))
        os.rename(os.path.join(folder, old), path)
    else:
        open(path, "w").close()


try:
    main()
except Exception:
    pass
