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
    // Screen name -> wallpaper that has been loaded there
    property var shown: ({})
    property bool coloursArrived

    readonly property int duration: 600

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

    function wallpaperShown(screen: string, path: string): void {
        shown[screen] = path;
        openWhenReady();
    }

    // The screen was unplugged or its wallpaper switched off
    function wallpaperGone(screen: string): void {
        delete shown[screen];
        openWhenReady();
    }

    // Opens the circle once the new colours have arrived and every screen has the new wallpaper
    function openWhenReady(): void {
        if (stage === "frozen" && coloursArrived && Object.values(shown).every(p => p === Wallpapers.current))
            settle.restart();
    }

    function finish(): void {
        for (const t of [begin, captureLimit, applyLater, settle, coloursLimit, openLimit, spreadEnd, failsafe])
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

        interval: 34
        onTriggered: {
            root.coloursArrived = false;
            root.runPending();
            coloursLimit.start();
            openLimit.start();
        }
    }

    Connections {
        function onM3surfaceChanged(): void {
            root.coloursArrived = true;
            root.openWhenReady();
        }

        function onM3primaryChanged(): void {
            root.coloursArrived = true;
            root.openWhenReady();
        }

        enabled: root.stage === "frozen"
        target: Colours.current
    }

    Timer {
        id: coloursLimit

        // Reached when the new theme has the same colours
        interval: 800
        onTriggered: {
            root.coloursArrived = true;
            root.openWhenReady();
        }
    }

    // A wallpaper that never loads must not hold up the rest
    Timer {
        id: openLimit

        interval: 2500
        onTriggered: settle.restart()
    }

    Timer {
        id: settle

        // Most of the colour fades, which last 300 ms, happen under the picture
        interval: 150
        onTriggered: {
            if (root.stage !== "frozen")
                return;
            coloursLimit.stop();
            openLimit.stop();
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
