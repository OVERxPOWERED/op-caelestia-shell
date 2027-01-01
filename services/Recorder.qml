pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root

    readonly property alias running: props.running
    readonly property alias paused: props.paused
    readonly property alias elapsed: props.elapsed
    readonly property alias backend: props.backend
    readonly property bool canPause: props.backend !== "wf-recorder"
    property int refCount: 0
    property bool needsStart
    property list<string> startArgs
    property bool needsStop
    property bool needsPause
    property string pendingAction: ""
    property bool recheckPending

    // gpu-screen-recorder inherits the CLI's stdout/stderr. If those are pipes owned by
    // Quickshell, the recorder dies on its next log write once the CLI exits and the pipes
    // close, so redirect them away from the process.
    function runCli(args: list<string>): void {
        commandProc.exec(["sh", "-c", 'exec caelestia record "$@" </dev/null >/dev/null 2>&1', "sh", ...args]);
    }

    // Region captures without an explicit geometry block on slurp before starting the recorder
    function isRegionStart(args: list<string>): bool {
        for (let i = 0; i < args.length; i++) {
            const arg = args[i];
            if (arg === "--region=slurp")
                return true;
            if (arg === "--region" || /^-[a-zA-Z]*r$/.test(arg)) {
                const next = args[i + 1];
                if (!next || next.startsWith("-") || next === "slurp")
                    return true;
            }
        }
        return false;
    }

    // Looks whether a recording was started or stopped outside the shell
    function check(): void {
        if (!checkProc.running && (!commandProc.running || root.pendingAction === "start"))
            checkProc.running = true;
    }

    function start(extraArgs = []): void {
        if (commandProc.running)
            return;
        needsStart = true;
        startArgs = extraArgs;
        checkProc.running = true;
    }

    function stop(): void {
        needsStop = true;
        checkProc.running = true;
    }

    function togglePause(): void {
        needsPause = true;
        checkProc.running = true;
    }

    PersistentProperties {
        id: props

        property bool running: false
        property bool paused: false
        property real elapsed: 0 // Might get too large for int
        property string backend: "" // "", "gsr", or "wf-recorder"

        reloadableId: "recorder"
    }

    Process {
        id: checkProc

        running: true
        command: ["sh", "-c", 'if p=$(pidof -s gpu-screen-recorder); then printf "gsr %s\\n" "$(ps -o etimes= -p "$p" 2>/dev/null)"; elif p=$(pidof -s wf-recorder); then printf "wf-recorder %s\\n" "$(ps -o etimes= -p "$p" 2>/dev/null)"; fi']
        onExited: { // qmllint disable signal-handler-parameters
            if (root.recheckPending) {
                root.recheckPending = false;
                checkProc.running = true;
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = text.trim();
                const parts = raw ? raw.split(/\s+/) : [];
                const detected = parts[0] ?? "";
                const running = detected.length > 0;
                const etimes = Number(parts[1]) || 0;

                if (running && root.needsStop) {
                    root.pendingAction = "stop";
                    if (detected === "wf-recorder")
                        commandProc.exec(["pkill", "-INT", "-x", "wf-recorder"]);
                    else
                        root.runCli([]);
                    props.running = false;
                    props.paused = false;
                    props.backend = "";
                } else if (running && root.needsPause) {
                    if (detected === "gsr") {
                        root.pendingAction = "pause";
                        root.runCli(["-p"]);
                        props.paused = !props.paused;
                    }
                } else if (!running && root.needsStart && !commandProc.running) {
                    root.pendingAction = "start";
                    root.runCli(root.startArgs);
                    if (!root.isRegionStart(root.startArgs)) {
                        props.running = true;
                        props.paused = false;
                        props.elapsed = 0;
                        props.backend = "gsr";
                    }
                } else if ((running !== props.running || detected !== props.backend) && (!commandProc.running || (root.pendingAction === "start" && running))) {
                    // The recording was started/stopped outside the shell (e.g. via
                    // keybind), or our command finished without reaching the optimistic state.
                    // While a start command is running (e.g. waiting on slurp), only accept
                    // a confirmed running process.
                    props.running = running;
                    props.paused = false;
                    props.elapsed = running ? etimes : 0;
                    props.backend = detected;
                }

                root.needsStart = false;
                root.needsStop = false;
                root.needsPause = false;
            }
        }
    }

    Process {
        id: commandProc

        // The command owns the transition: `caelestia record` blocks on slurp for
        // region captures, and waits for the recorder to finalise the file when
        // stopping. Reconcile once it has actually finished.
        onExited: { // qmllint disable signal-handler-parameters
            root.pendingAction = "";
            if (checkProc.running)
                root.recheckPending = true;
            else
                checkProc.running = true;
        }
    }

    // Hyprland announces when a program starts or stops capturing the screen
    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "screencast")
                root.check();
        }

        target: Hyprland
    }

    // Only poll while something is showing the state, i.e. the utilities drawer is open
    Timer {
        interval: 1000
        running: root.refCount > 0
        repeat: true
        triggeredOnStart: true

        onTriggered: root.check()
    }

    Connections {
        function onSecondsChanged(): void {
            props.elapsed++;
        }

        enabled: props.running && !props.paused
        target: Time // qmllint disable incompatible-type
    }
}
