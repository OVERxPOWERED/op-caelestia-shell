pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Theme changes spread across the screen from the cursor. The old look is frozen on top
// (modules/ThemeSpreadOverlay.qml), the theme is applied underneath, and once the new colours have
// arrived a circle opens up from the cursor. Every step has a time limit, so the frozen picture
// can never stay.
Singleton {
    id: root

    // idle -> capturing -> frozen -> spreading -> idle
    property string stage: "idle"
    readonly property bool active: stage !== "idle"

    // In compositor coordinates, across all screens
    property point origin

    property var pending: null
    property var captured: ({})
    property real appliedAt

    readonly property int duration: 950

    // Runs `change`, which applies the theme. `delay` waits for a panel that is closing.
    function apply(change: var, delay = 0): void {
        if (!Features.themeSpread || GameMode.enabled || active) {
            change();
            return;
        }
        pending = change;
        captured = {};
        cursorProc.running = true;
        begin.interval = Math.max(1, delay);
        begin.start();
        failsafe.interval = delay + 6000;
        failsafe.restart();
    }

    function screenCaptured(name: string): void {
        captured[name] = true;
        if (stage !== "capturing")
            return;
        if (Screens.screens.every(s => captured[s.name])) {
            freeze();
        } else {
            // A screen that is asleep never delivers a picture, so do not wait long for the rest
            captureLimit.interval = 180;
            captureLimit.restart();
        }
    }

    function freeze(): void {
        captureLimit.stop();
        stage = "frozen";
        // Let the frozen picture reach the screen before anything changes under it
        applyLater.start();
    }

    function runPending(): void {
        const change = pending;
        pending = null;
        if (change)
            change();
    }

    // The colours can arrive long before a large wallpaper has loaded and faded in
    function waitForSettle(): void {
        settle.interval = Math.max(420, appliedAt + 1000 - Date.now());
        settle.restart();
    }

    function finish(): void {
        for (const t of [begin, captureLimit, applyLater, settle, coloursLimit, spreadEnd, failsafe])
            t.stop();
        stage = "idle";
        runPending();
    }

    Timer {
        id: begin

        onTriggered: {
            root.stage = "capturing";
            captureLimit.interval = 700;
            captureLimit.start();
        }
    }

    // No picture at all (e.g. capture refused): apply without the effect
    Timer {
        id: captureLimit

        onTriggered: Object.keys(root.captured).length > 0 ? root.freeze() : root.finish()
    }

    Timer {
        id: applyLater

        interval: 60
        onTriggered: {
            root.appliedAt = Date.now();
            root.runPending();
            coloursLimit.start();
        }
    }

    // The palette changes in one go; its fades and the wallpaper need a moment after that
    Connections {
        function onM3surfaceChanged(): void {
            root.waitForSettle();
        }

        function onM3primaryChanged(): void {
            root.waitForSettle();
        }

        enabled: root.stage === "frozen"
        target: Colours.current
    }

    Timer {
        id: coloursLimit

        // Reached when the new theme has the same colours
        interval: 1500
        onTriggered: root.waitForSettle()
    }

    Timer {
        id: settle

        onTriggered: {
            if (root.stage !== "frozen")
                return;
            coloursLimit.stop();
            root.stage = "spreading";
            spreadEnd.start();
        }
    }

    Timer {
        id: spreadEnd

        interval: root.duration + 60
        onTriggered: root.finish()
    }

    Timer {
        id: failsafe

        onTriggered: root.finish()
    }

    Process {
        id: cursorProc

        command: ["hyprctl", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [x, y] = text.split(",").map(Number);
                if (!isNaN(x) && !isNaN(y))
                    root.origin = Qt.point(x, y);
            }
        }
    }
}
