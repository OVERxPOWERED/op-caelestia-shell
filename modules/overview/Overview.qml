pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.components
import qs.services

Scope {
    id: root

    // Swipe that drags the overview open or closed. The Hyprland gesture sends
    // "caelestia-overview,<start|update|end|cancel>,<travel up in px>" as a custom event
    readonly property real swipeDistance: 300 // Finger travel from fully closed to fully open
    readonly property real flickSpeed: 0.5 // px/ms, above which direction decides instead of position
    property ScreenState swiped: null
    property real swipeBase: 0
    property real lastTravel: 0
    property real lastTime: 0
    property real speed: 0

    function swipe(phase: string, travel: real): void {
        if (phase === "start") {
            swiped = ShellState.forActive();
            if (!swiped)
                return;
            swipeBase = swiped.overview ? 1 : 0;
            lastTravel = 0;
            lastTime = Date.now();
            speed = 0;
            swiped.overviewDragging = true;
            swiped.overviewDrag = swipeBase;
        } else if (!swiped) {
            return;
        } else if (phase === "update") {
            const now = Date.now();
            speed = speed * 0.6 + (travel - lastTravel) / Math.max(1, now - lastTime) * 0.4;
            lastTravel = travel;
            lastTime = now;
            swiped.overviewDrag = Math.max(0, Math.min(1, swipeBase + travel / swipeDistance));
        } else {
            let open = swiped.overviewDrag > 0.5;
            if (phase === "cancel")
                open = swipeBase === 1;
            else if (Date.now() - lastTime < 80 && Math.abs(speed) > flickSpeed)
                open = speed > 0;
            // Animations go back on before the drag value is let go, so it glides to its end state
            swiped.overview = open;
            swiped.overviewDragging = false;
            swiped.overviewDrag = -1;
            swiped = null;
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name !== "custom" || !event.data.startsWith("caelestia-overview,"))
                return;
            const parts = event.data.split(",");
            root.swipe(parts[1], parseFloat(parts[2]) || 0);
        }

        target: Hyprland
    }

    IpcHandler {
        function open(): void {
            const s = ShellState.forActive();
            if (s && !s.overview)
                s.overview = true;
        }

        function close(): void {
            for (const screen of Quickshell.screens) {
                const s = ShellState.forScreen(screen);
                if (s)
                    s.overview = false;
            }
        }

        function toggle(): void {
            const s = ShellState.forActive();
            if (s)
                s.overview = !s.overview;
        }

        function tab(tabIndex: int): void {
            OverviewState.activeTab = tabIndex === 2 ? 2 : 0;
        }

        target: "overview"
    }
}
