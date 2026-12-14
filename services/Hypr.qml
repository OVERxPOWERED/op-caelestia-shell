pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.I18n
import Caelestia.Services
import qs.components.misc

Singleton {
    id: root

    readonly property var toplevels: Hyprland.toplevels
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors
    readonly property bool usingLua: Hyprland.usingLua

    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        return t?.workspace?.name?.startsWith("special:") || (Hyprland.focusedWorkspace?.toplevels?.values?.length ?? 0) > 0 ? t : null;
    }
    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property int activeWsId: focusedWorkspace?.id ?? 1

    readonly property HyprKeyboard keyboard: extras?.devices?.keyboards?.find(kb => kb.main) ?? null
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout?.split(",")?.[0] ?? "??"
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? Tr.trCtx("Unknown", "keyboard layout")
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? "??"
    readonly property var kbMap: new Map()

    readonly property alias extras: extras
    readonly property alias options: extras.options
    readonly property alias devices: extras.devices

    property string lastSpecialWorkspace: ""
    property bool _pendingToplevelRefresh: false
    property bool _pendingWorkspaceRefresh: false
    property bool _pendingMonitorRefresh: false
    property bool _checkingIncompleteToplevels: false
    property int _incompleteToplevelRetries: 0

    signal configReloaded

    function scheduleTrailingRefresh(toplevels: bool, workspaces: bool, monitors: bool): void {
        if (toplevels)
            _pendingToplevelRefresh = true;
        if (workspaces)
            _pendingWorkspaceRefresh = true;
        if (monitors)
            _pendingMonitorRefresh = true;
        _checkingIncompleteToplevels = false;
        _incompleteToplevelRetries = 0;
        trailingRefreshTimer.interval = 80;
        trailingRefreshTimer.restart();
    }

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    function focusWorkspace(ws: var): void {
        dispatch(usingLua ? `hl.dsp.focus({ workspace = "${ws}" })` : `workspace ${ws}`);
    }

    function toggleSpecial(name: string): void {
        dispatch(usingLua ? `hl.dsp.workspace.toggle_special("${name}")` : `togglespecialworkspace ${name}`);
    }

    function cycleSpecialWorkspace(direction: string): void {
        const openSpecials = workspaces.values
            .filter(w => w.name.startsWith("special:") && w.lastIpcObject.windows > 0)
            .sort((a, b) => a.name.localeCompare(b.name));

        if (openSpecials.length === 0)
            return;

        const activeSpecial = focusedMonitor.lastIpcObject.specialWorkspace.name ?? "";

        if (!activeSpecial) {
            if (lastSpecialWorkspace) {
                const workspace = workspaces.values.find(w => w.name === lastSpecialWorkspace);
                if (workspace && workspace.lastIpcObject.windows > 0) {
                    toggleSpecial(trimWsName(lastSpecialWorkspace));
                    return;
                }
            }
            toggleSpecial(trimWsName(openSpecials[0].name));
            return;
        }

        const currentIndex = openSpecials.findIndex(w => w.name === activeSpecial);
        let nextIndex = 0;

        if (currentIndex !== -1) {
            if (direction === "next")
                nextIndex = (currentIndex + 1) % openSpecials.length;
            else
                nextIndex = (currentIndex - 1 + openSpecials.length) % openSpecials.length;
        }

        toggleSpecial(trimWsName(openSpecials[nextIndex].name));
    }

    function monitorNames(): list<string> {
        return monitors.values.map(e => e.name);
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function trimWsName(name: string): string {
        return name.startsWith("special:") ? name.slice("special:".length) : name;
    }

    function toplevelsForWs(ws: var, ignoredTags = []): list<HyprlandToplevel> {
        const wsId = typeof ws === "object" && ws !== null ? (ws.id ?? ws.name) : ws;
        const wsName = typeof ws === "object" && ws !== null ? (ws.name ?? String(ws.id ?? "")) : String(ws ?? "");
        return toplevels.values.filter(t => {
            if (!t.workspace || isToplevelIgnored(t, ignoredTags))
                return false;
            return (t.workspace.id !== undefined && t.workspace.id === wsId)
                || (t.workspace.name !== undefined && (t.workspace.name === wsName || t.workspace.name === String(wsId)));
        });
    }

    function isToplevelIgnored(toplevel: HyprlandToplevel, ignoredTags = []): bool {
        const ipc = toplevel?.lastIpcObject;
        if (!ipc?.class || !ipc.mapped)
            return true;

        return ipc.tags?.some(tag => ignoredTags.includes(tag.replace(/\*$/, ""))) ?? false;
    }

    function reloadDynamicConfs(): void {
        if (usingLua) {
            extras.batchMessage(['eval hl.bind("Caps_Lock", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true })', 'eval hl.bind("Num_Lock", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true })']);
        } else {
            extras.batchMessage(["keyword bindlni ,Caps_Lock,global,caelestia:refreshDevices", "keyword bindlni ,Num_Lock,global,caelestia:refreshDevices"]);
        }
    }

    onUsingLuaChanged: reloadDynamicConfs()
    Component.onCompleted: reloadDynamicConfs()

    Timer {
        id: trailingRefreshTimer

        interval: 80
        repeat: false
        onTriggered: {
            if (root._checkingIncompleteToplevels) {
                root._checkingIncompleteToplevels = false;
                if (!root.toplevels.values.some(t => !t.lastIpcObject?.address)) {
                    root._incompleteToplevelRetries = 0;
                    return;
                }
                if (root._incompleteToplevelRetries < 4) {
                    root._incompleteToplevelRetries++;
                    Hyprland.refreshToplevels();
                    root._checkingIncompleteToplevels = true;
                    interval = 150;
                    restart();
                } else {
                    root._incompleteToplevelRetries = 0;
                }
                return;
            }

            const refreshedToplevels = root._pendingToplevelRefresh;
            if (refreshedToplevels) {
                root._pendingToplevelRefresh = false;
                Hyprland.refreshToplevels();
            }
            if (root._pendingWorkspaceRefresh) {
                root._pendingWorkspaceRefresh = false;
                Hyprland.refreshWorkspaces();
            }
            if (root._pendingMonitorRefresh) {
                root._pendingMonitorRefresh = false;
                Hyprland.refreshMonitors();
            }

            if (refreshedToplevels && root.toplevels.values.some(t => !t.lastIpcObject?.address)) {
                root._checkingIncompleteToplevels = true;
                interval = 150;
                restart();
            }
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n.endsWith("v2"))
                return;

            if (n === "configreloaded") {
                root.configReloaded();
                root.reloadDynamicConfs();
            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
                root.scheduleTrailingRefresh(false, true, true);
            } else if (["openwindow", "closewindow", "movewindow"].includes(n)) {
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
                root.scheduleTrailingRefresh(true, true, false);
            } else if (n === "windowtitle") {
                // windowtitle often arrives before openwindow; deferring avoids an in-flight
                // j/clients request swallowing openwindow's refreshToplevels() call.
                root.scheduleTrailingRefresh(true, false, false);
            } else if (n.includes("mon")) {
                Hyprland.refreshMonitors();
                root.scheduleTrailingRefresh(false, false, true);
            } else if (n.includes("workspace")) {
                Hyprland.refreshWorkspaces();
                root.scheduleTrailingRefresh(false, true, false);
            } else if (n.includes("window") || n.includes("group") || ["pin", "fullscreen", "changefloatingmode", "minimize"].includes(n)) {
                Hyprland.refreshToplevels();
                root.scheduleTrailingRefresh(true, false, false);
            }
        }

        target: Hyprland
    }

    Connections {
        function onLastIpcObjectChanged(): void {
            const specialName = root.focusedMonitor.lastIpcObject.specialWorkspace.name;

            if (specialName && specialName.startsWith("special:")) {
                root.lastSpecialWorkspace = specialName;
            }
        }

        target: root.focusedMonitor
    }

    FileView {
        id: kbLayoutFile

        path: Quickshell.env("CAELESTIA_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: {
            const layoutMatch = text().match(/! layout\n([\s\S]*?)\n\n/);
            if (layoutMatch) {
                const lines = layoutMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-z]{2,})\s+([a-zA-Z() ]+)$/);
                    if (match)
                        root.kbMap.set(match[2], match[1]);
                }
            }

            const variantMatch = text().match(/! variant\n([\s\S]*?)\n\n/);
            if (variantMatch) {
                const lines = variantMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-zA-Z0-9_-]+)\s+([a-z]{2,}): (.+)$/);
                    if (match)
                        root.kbMap.set(match[3], match[2]);
                }
            }
        }
    }

    IpcHandler {
        function refreshDevices(): void {
            extras.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            root.cycleSpecialWorkspace(direction);
        }

        function listSpecialWorkspaces(): string {
            return root.workspaces.values.filter(w => w.name.startsWith("special:") && w.lastIpcObject.windows > 0).map(w => w.name).join("\n");
        }

        target: "hypr"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "refreshDevices"
        description: "Reload devices"
        onPressed: extras.refreshDevices()
        onReleased: extras.refreshDevices()
    }

    HyprExtras {
        id: extras

        usingLua: Hyprland.usingLua
    }
}
