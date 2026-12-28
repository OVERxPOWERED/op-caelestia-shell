# Live activities

The bar shows what is in progress, just above its lower group. Hover it for details. It can be switched off
in Nexus > Look & feel > Extras.

| Kind | Examples | Look |
| --- | --- | --- |
| Known end | focus timer, downloads whose size is known | ring that fills, with the time or percentage below |
| Unknown end | long commands, a coding agent working, other downloads | short arc that keeps going round |
| Runs until you stop it | recording (also with wf-recorder), stopwatch | shape that changes every few seconds, with the time so far |
| Voice typing | dictating | microphone with a level meter; click it to finish |
| Needs you | a coding agent asks for permission or has a question | solid badge that stays; click it to go to the terminal |
| Ended | finished or failed | tick for a second, or an exclamation mark for a little longer |

Downloads are found by their `.part` and `.crdownload` files. Only Zen and Firefox write down the full size, and
only if the server sent it. If a download fails (detected from the browser's `downloads.json`/`places.sqlite`, or
when the partial file disappears without finishing), the activity turns red and shows **Failed** instead of staying
stuck on its last percentage. Paused downloads show **Paused**, and downloads that stop growing without a browser
state show **Stalled**.

## Terminal commands (fish)

Commands appear after 2 seconds, and get a tick at the end if they took 10 or more. Programs that take over the
terminal, such as editors, never appear. Copy the hook, then open a new terminal:

```sh
cp assets/fish/caelestia-activity.fish ~/.config/fish/conf.d/
```

## Coding agents

Claude Code, Codex and Antigravity share one script:

```sh
mkdir -p ~/.claude/hooks && cp assets/agents/caelestia-activity.py ~/.claude/hooks/
```

It only creates, renames and removes empty files in `$XDG_RUNTIME_DIR/caelestia-activity`, like the hook for fish.
The names hold the program, or the tool and project folder, but never arguments or prompts. Keep the `|| true` in
the commands below: without it, a missing script would make Claude Code refuse every prompt. To remove the script,
delete the entries from the settings first and the file afterwards.

### Claude Code

Needs version 2.1.335 or later. Add the script to `"hooks"` in `~/.claude/settings.json` for these events:
`UserPromptSubmit`, `PermissionRequest`, `PreToolUse` (with `"matcher": "AskUserQuestion|ExitPlanMode"`),
`PostToolUse`, `PostToolUseFailure`, `PostToolBatch`, `Elicitation`, `ElicitationResult`, `Stop`, `StopFailure`,
`Interrupt` and `SessionEnd`. Each entry looks like this:

```json
"Stop": [{ "hooks": [{ "type": "command", "command": "python3 -S ~/.claude/hooks/caelestia-activity.py claude 2>/dev/null || true", "timeout": 5 }] }]
```

### Codex

Add the same entries to `"hooks"` in `~/.codex/hooks.json`, with `codex` instead of `claude` and a timeout of 3, for
`UserPromptSubmit`, `PermissionRequest`, `PostToolUse`, `Stop`, `Interrupt` and `SessionEnd`. Codex ignores new hooks
until you have approved them once: start it and type `/hooks`.

### Antigravity (agy)

Its hooks do not report questions, but its status line does. Add this to `~/.gemini/antigravity-cli/settings.json`;
the normal status line stays:

```json
"statusLine": { "type": "command", "command": "python3 -S ~/.claude/hooks/caelestia-activity.py agy 2>/dev/null || true", "stack_with_default": true }
```

A turn you interrupt looks like a finished one there.

### When the badge goes away

Claude Code and Codex send nothing when you approve something, so the badge goes away once the tool has finished. For
terminal commands the shell notices the approval by the command starting.
