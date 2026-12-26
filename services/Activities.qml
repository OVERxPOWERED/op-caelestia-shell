pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components.misc
import qs.services
import qs.utils

// Things in progress that the bar shows: voice typing, downloads, screen recordings, the focus timer,
// long terminal commands and coding agents. docs/activities.md describes the kinds and the setup.
//
// Commands come from assets/fish/caelestia-activity.fish, which only creates and renames empty files:
//   <pid>.<start time>.<program>             while it runs
//   <pid>.<start time>.<program>.done.<code> once it has ended
// Claude Code, Codex and Antigravity come from assets/agents/caelestia-activity.py in the same way:
//   <claude|codex|agy>-<session>.<pid>.<start time>.<working|ask|done|failed>.<tool>.<project>
Singleton {
    id: root

    readonly property var agents: ({
            claude: "Claude",
            codex: "Codex",
            agy: "Antigravity"
        })
    // Shorter commands never appear
    readonly property int commandAfter: 2
    // How long a finished activity stays, in seconds
    readonly property real linger: 0.8
    readonly property real lingerFailed: 2.5

    readonly property string commandDir: `${Quickshell.env("XDG_RUNTIME_DIR")}/caelestia-activity`
    readonly property string downloadDir: Quickshell.env("XDG_DOWNLOAD_DIR") || `${Paths.home}/Downloads`

    readonly property bool enabled: Features.liveActivities
    readonly property real now: enabled && busy ? Time.date.getTime() / 1000 : 0
    readonly property bool busy: VoiceTyping.inBar || Recorder.running || capture || FocusTimer.active || partials.entries.length > 0 || commands.entries.length > 0 || Object.keys(finished).length > 0

    // key -> { bytes, speed, first }
    property var sizes: ({})
    // key -> finished download, kept for `linger` seconds
    property var finished: ({})

    // Command files whose program has taken over the terminal, such as an editor or Claude: nothing to wait for
    property var fullscreen: ({})
    // The same, but remembered after the program has ended
    readonly property var tookOver: ({})
    // Files of ended activities that are being deleted, so they can go before the disk has caught up
    property var dismissed: ({})
    // A recording made with wf-recorder, which the shell does not control: { start }
    property var capture: null

    // Partial file -> full size, as far as the browser wrote it down
    property var totals: ({})

    // key -> { kind, icon, title, detail, label, progress, tone, pid, file }
    // kind:
    //   known    the end is known: progress 0-1, label says what is left
    //   unknown  works towards an end nobody knows
    //   open     runs until the user stops it: label is the time so far
    //   ask      waits for the user
    //   voice    voice typing, which draws its own levels
    //   ended    finished or failed, goes away by itself
    readonly property var items: {
        const asks = {};
        const out = {};
        if (!enabled)
            return out;

        if (VoiceTyping.inBar)
            out.voice = {
                kind: VoiceTyping.isDone ? "ended" : VoiceTyping.isTranscribing ? "unknown" : "voice",
                icon: VoiceTyping.isDone ? "check" : "mic",
                title: VoiceTyping.statusText,
                detail: VoiceTyping.transcriptionPreview ? VoiceTyping.previewTranscript : "",
                paused: VoiceTyping.isPaused
            };

        if (Recorder.running)
            out.recording = {
                kind: "open",
                icon: "videocam",
                title: Recorder.paused ? Tr.tr("Recording paused") : Tr.tr("Recording the screen"),
                detail: duration(Recorder.elapsed),
                label: duration(Recorder.elapsed),
                paused: Recorder.paused,
                tone: "error"
            };

        if (capture)
            out.capture = {
                kind: "open",
                icon: "videocam",
                title: Tr.tr("Recording the screen"),
                detail: Tr.tr("%1 with wf-recorder").arg(duration(now - capture.start)),
                label: duration(now - capture.start),
                tone: "error"
            };

        if (FocusTimer.active) {
            const detail = FocusTimer.isStopwatch ? FocusTimer.display : Tr.tr("%1 left").arg(FocusTimer.display);
            out.focus = {
                kind: FocusTimer.isStopwatch ? "open" : "known",
                icon: FocusTimer.phaseIcon,
                title: FocusTimer.phaseLabel,
                detail: FocusTimer.subject ? `${detail} · ${FocusTimer.subject}` : detail,
                label: FocusTimer.isStopwatch ? duration(FocusTimer.elapsed) : brief(FocusTimer.remaining),
                paused: !FocusTimer.running,
                progress: FocusTimer.progress
            };
        }

        for (const f of partials.entries) {
            const s = sizes[f.path];
            const total = totals[f.path] ?? 0;
            const known = s && total >= s.bytes && total > 0;
            const parts = !s ? [Tr.tr("Starting…")] : [known ? Tr.tr("%1 of %2").arg(bytes(s.bytes)).arg(bytes(total)) : Tr.tr("%1 so far").arg(bytes(s.bytes))];
            if (s?.speed > 0) {
                parts.push(Tr.tr("%1/s").arg(bytes(s.speed)));
                if (known)
                    parts.push(Tr.tr("%1 left").arg(brief((total - s.bytes) / s.speed)));
            }
            out[`download:${f.path}`] = {
                kind: known ? "known" : "unknown",
                icon: "download",
                title: finalName(f.name),
                detail: parts.join(" · "),
                label: known ? `${Math.floor(s.bytes / total * 100)}%` : "",
                progress: known ? s.bytes / total : 0
            };
        }
        for (const key in finished)
            if (!out[key])
                out[key] = finished[key];

        for (const f of commands.entries) {
            if (dismissed[f.path])
                continue;
            const agent = agents[f.name.split("-")[0]];
            if (agent) {
                const [session, pid, start, state, tool, project] = f.name.split(".");
                const key = `agent:${session}`;
                const age = now - Number(start);
                const base = {
                    detail: project,
                    pid: pid,
                    file: f.path
                };
                if (state === "ask")
                    asks[key] = Object.assign(base, {
                        kind: "ask",
                        icon: tool === "ExitPlanMode" || isQuestion(tool) ? "question_mark" : "front_hand",
                        title: tool === "ExitPlanMode" ? Tr.tr("%1 has a plan to approve").arg(agent) : isQuestion(tool) ? Tr.tr("%1 has a question").arg(agent) : Tr.tr("%1 needs permission").arg(agent),
                        detail: !tool || isQuestion(tool) || tool === "ExitPlanMode" ? project : `${tool} · ${project}`
                    });
                else if (state === "working" && age >= commandAfter)
                    out[key] = Object.assign(base, {
                        kind: "unknown",
                        icon: "smart_toy",
                        title: Tr.tr("%1 is working").arg(agent),
                        detail: `${duration(age)} · ${project}`
                    });
                else if (state === "done" || state === "failed")
                    out[key] = Object.assign(base, {
                        kind: "ended",
                        icon: state === "done" ? "check" : "priority_high",
                        title: state === "done" ? Tr.tr("%1 is done").arg(agent) : Tr.tr("%1 stopped with an error").arg(agent),
                        tone: state === "done" ? "" : "error"
                    });
                continue;
            }

            const [pid, start, program, done, code] = f.name.split(".");
            if (!program)
                continue;
            if (done && tookOver[f.path.replace(/\.done\.\d+$/, "")])
                continue;
            const age = now - Number(start);
            if (done)
                out[`command:${pid}.${start}`] = {
                    kind: "ended",
                    icon: code === "0" ? "check" : "priority_high",
                    title: code === "0" ? Tr.tr("%1 finished").arg(program) : Tr.tr("%1 failed").arg(program),
                    detail: code === "0" ? "" : Tr.tr("Exit code %1").arg(code),
                    tone: code === "0" ? "" : "error",
                    pid: pid,
                    file: f.path
                };
            else if (age >= commandAfter && fullscreen[f.path] === false)
                out[`command:${pid}.${start}`] = {
                    kind: "unknown",
                    icon: "terminal",
                    title: program,
                    detail: Tr.tr("Running for %1").arg(duration(age)),
                    pid: pid,
                    file: f.path
                };
        }
        // Whatever waits for the user comes first
        return Object.assign(asks, out);
    }
    readonly property list<string> keys: Object.keys(items)

    // Not from the theme, where red and green can be any colour
    readonly property color askColour: Colours.light ? "#9a5200" : "#ffb74d"
    readonly property color errorColour: Colours.light ? "#ba1a1a" : "#ff8a80"
    readonly property color errorInkColour: Colours.light ? "#ffffff" : "#690005"
    readonly property color doneColour: Colours.light ? "#2e7d32" : "#81c995"

    // 24 steps are one turn of the arc. Every step redraws the whole panel, so an
    // animation at the full frame rate would cost about 9% of a processor core for as long as it runs.
    property int step

    function duration(secs: real): string {
        const s = Math.max(0, Math.floor(secs));
        const p = n => `${n}`.padStart(2, "0");
        return s >= 3600 ? `${Math.floor(s / 3600)}:${p(Math.floor(s / 60) % 60)}:${p(s % 60)}` : `${Math.floor(s / 60)}:${p(s % 60)}`;
    }

    // Room for about four characters
    function brief(secs: real): string {
        const s = Math.max(0, Math.ceil(secs));
        return s < 60 ? `${s}s` : s < 3600 ? `${Math.ceil(s / 60)}m` : `${Math.floor(s / 3600)}h${`${Math.floor(s / 60) % 60}`.padStart(2, "0")}`;
    }

    function isQuestion(tool: string): bool {
        return tool === "AskUserQuestion" || tool === "Elicitation";
    }

    // Brings up the terminal an activity runs in
    function show(key: string): void {
        const pid = items[key]?.pid;
        if (!pid)
            return;
        windowProc.command = ["sh", "-c", 'p=$1; while [ "${p:-0}" -gt 1 ]; do echo "$p"; p=$(sed "s/.*) . //;s/ .*//" "/proc/$p/stat" 2>/dev/null); done', "sh", pid];
        windowProc.running = true;
    }

    function bytes(n: real): string {
        for (const unit of ["B", "KB", "MB"]) {
            if (n < 1000)
                return `${n < 10 && unit !== "B" ? n.toFixed(1) : Math.round(n)} ${unit}`;
            n /= 1000;
        }
        return `${n.toFixed(1)} GB`;
    }

    // Firefox writes "name.<8 random characters>.ext.part", Chrome "name.ext.crdownload"
    function finalName(name: string): string {
        return name.replace(/\.(part|crdownload)$/, "").replace(/\.[\w-]{8}(\.[^.]+)$/, "$1");
    }

    function dismiss(key: string): void {
        if (key === "voice") {
            VoiceTyping.dismissDone();
            return;
        }
        const file = items[key]?.file;
        if (file) {
            const live = commands.entries.map(e => e.path);
            const next = {
                [file]: true
            };
            for (const old in dismissed)
                if (live.includes(old))
                    next[old] = true;
            dismissed = next;
            Quickshell.execDetached(["rm", "-f", "--", file]);
        } else if (finished[key]) {
            const next = Object.assign({}, finished);
            delete next[key];
            finished = next;
        }
    }

    // Zen and Firefox write unfinished downloads to their profile, with the full size if the server sent it
    function readTotals(json: string, totals: var): void {
        try {
            for (const d of JSON.parse(json).list ?? [])
                if (d.target?.partFilePath && d.totalBytes > 0)
                    totals[d.target.partFilePath] = d.totalBytes;
        } catch (e) {
            // Caught in the middle of being written; the next look is a second away
        }
    }

    // The window belongs to the nearest ancestor that has one
    Process {
        id: windowProc

        stdout: StdioCollector {
            onStreamFinished: {
                for (const pid of text.trim().split("\n")) {
                    const win = Hypr.toplevels.values.find(t => `${t.lastIpcObject?.pid}` === pid);
                    if (win) {
                        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ window = "address:0x${win.address}" })` : `focuswindow address:0x${win.address}`);
                        return;
                    }
                }
            }
        }
    }

    // The folder has to exist before it can be watched
    Process {
        id: makeDir

        property bool done

        running: true
        command: ["mkdir", "-p", root.commandDir]
        onExited: done = true // qmllint disable signal-handler-parameters
    }

    FileSystemModel {
        id: partials

        path: root.enabled ? root.downloadDir : ""
        filter: FileSystemModel.Files
        nameFilters: ["*.part", "*.crdownload"]
        watchChanges: true
    }

    FileSystemModel {
        id: commands

        path: root.enabled && makeDir.done ? root.commandDir : ""
        filter: FileSystemModel.Files
        watchChanges: true
    }

    Timer {
        interval: 80
        running: root.keys.some(k => ["unknown", "voice"].includes(root.items[k].kind))
        repeat: true
        onTriggered: root.step = (root.step + 1) % 24
    }

    // Recordings can also be started and stopped by a keybind, so the state has to be checked
    Timer {
        interval: Recorder.running ? 1000 : 5000
        running: root.enabled
        repeat: true
        onTriggered: {
            Recorder.check();
            captureProc.running = true;
        }
    }

    // Hyprland says so when a program starts or stops filming the screen
    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "screencast")
                captureProc.running = true;
        }

        target: Hyprland
        enabled: root.enabled
    }

    Process {
        id: captureProc

        command: ["sh", "-c", 'p=$(pidof -s wf-recorder) && ps -o etimes= -p "$p"']
        stdout: StdioCollector {
            onStreamFinished: {
                const age = text.trim();
                if (!age)
                    root.capture = null;
                else if (!root.capture)
                    root.capture = {
                        start: Date.now() / 1000 - Number(age)
                    };
            }
        }
    }

    // Programs that take over the terminal switch it to raw input. Builds and the like do not
    Timer {
        interval: 1000
        running: root.enabled && commands.entries.some(e => /^\d+\.\d+\.[^.]+$/.test(e.name))
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!rawProc.running)
                rawProc.running = true;
        }
    }

    Process {
        id: rawProc

        // Fish has raw input too while it is in front itself, just before and after a program: skip those moments
        command: ["sh", "-c", `cd "$1" || exit; for f in [0-9]*; do
            case $f in *.done.*|"[0-9]*") continue;; esac
            tty=$(readlink "/proc/\${f%%.*}/fd/0") || continue
            modes=$(stty -F "$tty" -a 2>/dev/null) || continue
            read -r stat < "/proc/\${f%%.*}/stat" || continue
            set -- \${stat##*) }
            [ "$3" = "$6" ] && continue
            case " $modes " in *" -icanon "*) echo "R $f";; *) echo "C $f";; esac; done`, "sh", root.commandDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const next = Object.assign({}, root.fullscreen);
                for (const path in next)
                    if (!commands.entries.some(e => e.path === path))
                        delete next[path];
                for (const line of text.trim().split("\n")) {
                    if (!line)
                        continue;
                    const path = `${root.commandDir}/${line.slice(2)}`;
                    next[path] = line[0] === "R";
                    root.tookOver[path] = next[path];
                }
                root.fullscreen = next;
            }
        }
    }

    Timer {
        id: expiry

        readonly property var due: ({})

        interval: 200
        running: root.keys.some(k => root.items[k].kind === "ended")
        repeat: true
        onTriggered: {
            const now = Date.now() / 1000;
            for (const key of root.keys) {
                const item = root.items[key];
                if (item.kind !== "ended")
                    continue;
                // The same Claude session can end several times, each with its own file
                const id = item.file ?? key;
                if (!due[id]) {
                    due[id] = now + (item.tone === "error" ? root.lingerFailed : root.linger);
                } else if (now >= due[id]) {
                    delete due[id];
                    root.dismiss(key);
                }
            }
        }
    }

    // Sizes of running downloads; also notices when one has ended
    Timer {
        interval: 1000
        running: root.enabled && (partials.entries.length > 0 || Object.keys(root.sizes).length > 0)
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (sizeProc.running)
                return;
            const paths = [...new Set([...partials.entries.map(e => e.path), ...Object.keys(root.sizes)])];
            // For each partial file: its size, or the size of the finished file once it is gone
            sizeProc.command = ["sh", "-c", `while [ $# -gt 0 ]; do
                    if s=$(stat -c %s -- "$1" 2>/dev/null); then echo "P $s"; elif s=$(stat -c %s -- "$2" 2>/dev/null); then echo "D $s"; else echo "G 0"; fi
                    shift 2; done
                for f in ~/.zen/*/downloads.json ~/.config/zen/*/downloads.json ~/.mozilla/firefox/*/downloads.json ~/.config/mozilla/firefox/*/downloads.json; do [ -s "$f" ] && { printf 'J '; tr -d '\\n' < "$f"; echo; }; done; true`, "sh", ...paths.reduce((all, p) => all.concat(p, `${root.downloadDir}/${root.finalName(p.split("/").pop())}`), [])];
            sizeProc.paths = paths;
            sizeProc.running = true;
        }
    }

    Process {
        id: sizeProc

        property list<string> paths

        stdout: StdioCollector {
            onStreamFinished: {
                const next = {};
                const totals = {};
                const ended = Object.assign({}, root.finished);
                text.trim().split("\n").forEach((line, i) => {
                    if (line.startsWith("J ")) {
                        root.readTotals(line.slice(2), totals);
                        return;
                    }
                    const [tag, n] = line.split(" ");
                    const path = sizeProc.paths[i];
                    const last = root.sizes[path];
                    if (tag === "P")
                        next[path] = {
                            bytes: Number(n),
                            // Smoothed, or the number jumps around too much to read
                            speed: last ? Math.max(0, last.speed * 0.6 + (Number(n) - last.bytes) * 0.4) : 0
                        };
                    else if (tag === "D" && Number(n) > 0)
                        ended[`download:${path}`] = {
                            icon: "check",
                            title: root.finalName(path.split("/").pop()),
                            detail: Tr.tr("Downloaded, %1").arg(root.bytes(Number(n))),
                            kind: "ended",
                            path: `${root.downloadDir}/${root.finalName(path.split("/").pop())}`
                        };
                });
                root.totals = totals;
                root.sizes = next;
                if (Object.keys(ended).length !== Object.keys(root.finished).length)
                    root.finished = ended;
            }
        }
    }

    // Claude Code and Codex do not report that a permission was granted until the tool has finished. A command
    // it starts after asking gives it away.
    Timer {
        interval: 1000
        running: root.keys.some(k => root.items[k].kind === "ask")
        repeat: true
        onTriggered: Quickshell.execDetached(["sh", "-c", `cd "$1" || exit
            for f in *-*.ask.Bash.*; do
                [ -e "$f" ] || continue
                rest=\${f#*.}; pid=\${rest%%.*}
                asked=$(( $(date +%s) - $(stat -c %Y -- "$f") ))
                for age in $(ps -o etimes= --ppid "$pid"); do
                    [ "$age" -ge 1 ] && [ "$age" -lt "$asked" ] && { mv -- "$f" "\${f%%.ask.*}.working..\${f##*.}"; break; }
                done
            done`, "sh", root.commandDir])
    }

    // A terminal closed in the middle of a command leaves its file behind
    Timer {
        interval: 15000
        running: root.enabled && commands.entries.length > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: Quickshell.execDetached(["sh", "-c", 'cd "$1" || exit; for f in *; do [ -e "$f" ] || continue; case $f in *.done.*) ;; *) p=$f; case $f in claude-*|codex-*|agy-*) p=${f#*.};; esac; [ -d "/proc/${p%%.*}" ] || rm -f -- "$f";; esac; done; find . -name "*.done.*" -mmin +1 -delete', "sh", root.commandDir])
    }
}
