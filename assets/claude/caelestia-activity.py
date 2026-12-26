#!/usr/bin/env python3
"""Claude Code hook: lets the Caelestia bar show when Claude is working or needs an answer.

Setup is described in docs/activities.md. It never prints anything and always exits with 0, so it
cannot influence Claude. It leaves one empty file per session in the runtime folder; its name holds
the state, the tool being asked about and the project folder's name, nothing else:
    claude-<session>.<pid>.<start time>.<working|ask|done|failed>.<tool>.<project>
"""

import json
import os
import re
import sys
import time

# Shorter turns end without a tick, like short terminal commands
MIN_SECS = 10
QUESTIONS = ("AskUserQuestion", "ExitPlanMode")


def clean(text: str) -> str:
    return re.sub(r"[^\w-]", "-", text)[:40]


def claude_pid() -> int:
    """The Claude process: the nearest ancestor that is not a shell."""
    pid = os.getppid()
    for _ in range(4):
        with open(f"/proc/{pid}/comm") as f:
            if f.read().strip() not in ("sh", "bash", "dash", "zsh", "fish"):
                break
        with open(f"/proc/{pid}/stat") as f:
            pid = int(f.read().rsplit(")", 1)[1].split()[1])
    return pid


def main() -> None:
    folder = os.path.join(os.environ["XDG_RUNTIME_DIR"], "caelestia-activity")
    if not os.path.isdir(folder):
        return
    data = json.load(sys.stdin)
    event = data["hook_event_name"]
    tool = clean(data.get("tool_name") or "")
    session = f"claude-{clean(data['session_id'])[:8]}"

    old = next((n for n in os.listdir(folder) if n.startswith(session + ".")), None)
    _, pid, start, state, asked, project = old.split(".") if old else ("", "", "", "", "", "")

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
        # Claude carries on by itself once its subagents are done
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
            pid or str(claude_pid()),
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
