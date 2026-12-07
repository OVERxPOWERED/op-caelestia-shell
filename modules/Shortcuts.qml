import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.components.misc
import qs.services
import qs.modules.nexus
import qs.modules.overview

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.focusedWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: WindowFactory.create()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "overview"
        description: "Toggle workspace overview"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.overview = !screenState.overview;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            ShellState.forActive().toggleAll();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (screenState.overview && OverviewState.shouldBlockDashboard)
                return;
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "aichat"
        description: "Toggle launcher AI chat"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            if (screenState.launcher && screenState.launcherAiMode) {
                screenState.launcher = false;
            } else {
                screenState.launcherAiMode = true;
                screenState.launcher = true;
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    IpcHandler {
        function getScreenState(mon: string): ScreenState {
            if (mon && mon.length > 0) {
                for (const s of Quickshell.screens) {
                    if (Hypr.monitorFor(s)?.name === mon)
                        return ShellState.forScreen(s);
                }
            }
            return ShellState.forActive();
        }

        function freezeOn(mon: string, val: bool): void {
            const screenState = getScreenState(mon);
            if (screenState) screenState.freezeFocus = val;
        }

        function openDrawer(drawer: string): void {
            const screenState = ShellState.forActive();
            if (screenState) screenState[drawer] = true;
        }

        function openDrawerOn(mon: string, drawer: string): void {
            const screenState = getScreenState(mon);
            if (screenState) screenState[drawer] = true;
        }

        function closeDrawer(drawer: string): void {
            const screenState = ShellState.forActive();
            if (screenState) screenState[drawer] = false;
        }

        function closeDrawerOn(mon: string, drawer: string): void {
            const screenState = getScreenState(mon);
            if (screenState) screenState[drawer] = false;
        }

        function tabOn(mon: string, index: int): void {
            const screenState = getScreenState(mon);
            if (screenState) screenState.dashboardTab = index;
        }

        function toggleAi(): void {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            if (screenState.launcher && screenState.launcherAiMode) {
                screenState.launcher = false;
            } else {
                screenState.launcherAiMode = true;
                screenState.launcher = true;
            }
        }

        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                const screenState = ShellState.forActive();
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        function isOpenOn(mon: string, drawer: string): string {
            const screenState = getScreenState(mon);
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    IpcHandler {
        function open(): void {
            WindowFactory.create();
        }

        target: "nexus"
    }

    IpcHandler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "voicetype"
        description: "Toggle voice typing"
        onPressed: VoiceTyping.toggle()
    }

    IpcHandler {
        function toggle(): void {
            VoiceTyping.toggle();
        }

        function start(): void {
            VoiceTyping.start();
        }

        function pause(): void {
            VoiceTyping.pause();
        }

        function resume(): void {
            VoiceTyping.resume();
        }

        function cancel(): void {
            VoiceTyping.cancel();
        }

        function finish(): void {
            VoiceTyping.finish();
        }

        target: "voicetype"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
