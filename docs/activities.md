# Live activities

The bar shows what is in progress, just above its lower group. Hover it for details. It can be switched off
in Nexus > Look & feel > Extras.

| Kind | Examples | Look |
| --- | --- | --- |
| Known end | focus timer, downloads whose size is known | ring that fills, with the time or percentage below |
| Unknown end | long commands, Claude working, other downloads | short arc that keeps going round |
| Runs until you stop it | recording (also with wf-recorder), stopwatch | pulsing dot with the time so far |
| Needs you | Claude asks for permission or has a question | solid badge that stays; click it to go to the terminal |
| Ended | finished or failed | tick for a second, or an exclamation mark for a little longer |

Downloads are found by their `.part` and `.crdownload` files. Only Zen and Firefox write down the full size, and
only if the server sent it.

## Terminal commands (fish)

Commands appear after 2 seconds, and get a tick at the end if they took 10 or more. Programs that take over the
terminal, such as editors, never appear. Copy the hook, then open a new terminal:

```sh
cp assets/fish/caelestia-activity.fish ~/.config/fish/conf.d/
```

## Claude Code

Needs Claude Code 2.1.335 or later. Copy the hook:

```sh
mkdir -p ~/.claude/hooks && cp assets/claude/caelestia-activity.py ~/.claude/hooks/
```

Then add it to `"hooks"` in `~/.claude/settings.json` for these events: `UserPromptSubmit`, `PermissionRequest`,
`PreToolUse` (with `"matcher": "AskUserQuestion|ExitPlanMode"`), `PostToolUse`, `PostToolUseFailure`,
`PostToolBatch`, `Elicitation`, `ElicitationResult`, `Stop`, `StopFailure`, `Interrupt` and `SessionEnd`. Each entry
looks like this:

```json
"Stop": [{ "hooks": [{ "type": "command", "command": "python3 -S ~/.claude/hooks/caelestia-activity.py 2>/dev/null || true", "timeout": 5 }] }]
```

Keep the `|| true`: without it, a missing script would make Claude Code refuse every prompt. To remove the hook,
delete the entries from the settings first and the file afterwards.

The badge goes away once the tool has finished, since Claude Code sends nothing when you approve it. For terminal
commands the shell notices the approval by the command starting.

Both hooks only create, rename and remove empty files in `$XDG_RUNTIME_DIR/caelestia-activity`. The names hold the
program, or the tool and project folder, but never arguments or prompts.
