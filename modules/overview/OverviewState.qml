pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.services
import qs.utils

Singleton {
    id: root

    // Tab state: 0 = Bar-Attached Workspace Drawer (Vertical 5 -> Horizontal/Vertical Expanded), 2 = All Windows Exposé
    property int activeTab: 0
    // Open behavior:
    // 0: Compact, drag again to expand (Default)
    // 1: Compact only
    // 2: Expanded only
    // 3: Compact or expanded by drag distance
    property int openMode: 0
    // Expand direction: 0 = Horizontal row, 1 = Vertical column
    property int expandDirection: 0
    readonly property bool isVerticalExpand: expandDirection === 1
    property bool blockDashboardWhenExpanded: true
    readonly property bool isExpandedState: expanded || activeTab === 2 || searchQuery.trim().length > 0
    readonly property bool isHorizontalExpandedState: isExpandedState && (!isVerticalExpand || activeTab === 2 || searchQuery.trim().length > 0)
    readonly property bool isVerticalExpandedState: expanded && isVerticalExpand && activeTab !== 2 && searchQuery.trim().length === 0
    readonly property bool shouldBlockDashboard: blockDashboardWhenExpanded && isHorizontalExpandedState
    readonly property bool shouldBlockBarPopouts: blockDashboardWhenExpanded && isVerticalExpandedState
    property bool expanded: false
    property string searchQuery: ""
    property int selectedCardIndex: 0
    property int selectedWindowIndex: 0

    // Layout mode: false = Row/Strip, true = Grid
    property bool gridMode: false
    property bool _prefsLoaded: false

    function savePrefs(): void {
        if (!_prefsLoaded)
            return;
        prefsFile.setText(JSON.stringify({
            activeTab: root.activeTab,
            gridMode: root.gridMode,
            openMode: root.openMode,
            expandDirection: root.expandDirection,
            blockDashboardWhenExpanded: root.blockDashboardWhenExpanded
        }, null, 2));
    }

    onActiveTabChanged: savePrefs()
    onGridModeChanged: savePrefs()
    onOpenModeChanged: savePrefs()
    onExpandDirectionChanged: savePrefs()
    onBlockDashboardWhenExpandedChanged: savePrefs()

    FileView {
        id: prefsFile

        path: `${Paths.state}/overview-state.json`
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (data) {
                    if (typeof data.activeTab === "number")
                        root.activeTab = data.activeTab === 2 ? 2 : 0;
                    if (typeof data.gridMode === "boolean")
                        root.gridMode = data.gridMode;
                    if (typeof data.openMode === "number")
                        root.openMode = Math.max(0, Math.min(3, Math.round(data.openMode)));
                    if (typeof data.expandDirection === "number")
                        root.expandDirection = data.expandDirection === 1 ? 1 : 0;
                    if (typeof data.blockDashboardWhenExpanded === "boolean")
                        root.blockDashboardWhenExpanded = data.blockDashboardWhenExpanded;
                }
            } catch (e) {}
            root._prefsLoaded = true;
        }
        onLoadFailed: root._prefsLoaded = true
    }

    // Drag-and-drop state across workspaces
    property var draggingWindow: null
    property var draggingWorkspace: null
    property real dragGlobalX: 0
    property real dragGlobalY: 0
    property string dragTitle: ""
    property string dragIcon: ""
    readonly property bool isDragging: draggingWindow !== null || draggingWorkspace !== null
    property int dropTargetWsId: -1
    property string dropTargetWsName: ""
    // Bumped when a view scrolls during a drag, so drop targets are checked again under a still cursor
    property int scrollRevision: 0

    property int dragOriginIndex: -1
    property int dragTargetIndex: -1
    property var dragInitialWorkspaces: []

    // A dropped workspace: the cards glide to the new order first, then Hyprland is updated
    // (which is when the real cards change places and this is cleared)
    property var dropPreview: null
    property var dropOrder: []
    readonly property bool dropApplyPending: dropApplyTimer.running

    property var customWorkspaceOrder: []
    property real lastSwapTime: 0

    readonly property int nextAvailableWsId: {
        const allWsIds = Hypr.workspaces.values
            .filter(ws => ws && !ws.name.startsWith("special:"))
            .map(ws => ws.id);
        return (allWsIds.length > 0 ? Math.max(...allWsIds) : 0) + 1;
    }

    function startWindowDrag(toplevel, title, icon, x, y): void {
        draggingWorkspace = null;
        draggingWindow = toplevel;
        dragTitle = title || "";
        dragIcon = icon || "";
        dragGlobalX = x;
        dragGlobalY = y;
        dropTargetWsId = -1;
        dropTargetWsName = "";
        dragOriginIndex = -1;
        dragTargetIndex = -1;
        dragInitialWorkspaces = [];
    }

    function startWorkspaceDrag(ws, title, x, y, originIndex, wsList): void {
        dropPreview = null;
        draggingWindow = null;
        draggingWorkspace = ws;
        dragTitle = title || "";
        dragIcon = "";
        dragGlobalX = x;
        dragGlobalY = y;
        dropTargetWsId = -1;
        dropTargetWsName = "";

        const normalWs = (wsList && wsList.length > 0) ? wsList : getNormalWorkspaces(null);
        dragInitialWorkspaces = normalWs.map(w => w.id);
        dragOriginIndex = (originIndex !== undefined && originIndex >= 0)
            ? originIndex
            : dragInitialWorkspaces.indexOf(ws ? ws.id : -1);
        dragTargetIndex = dragOriginIndex;
    }

    function updateDrag(x, y): void {
        dragGlobalX = x;
        dragGlobalY = y;
    }

    function cancelDrag(): void {
        draggingWindow = null;
        draggingWorkspace = null;
        dropTargetWsId = -1;
        dropTargetWsName = "";
        dragOriginIndex = -1;
        dragTargetIndex = -1;
        dragInitialWorkspaces = [];
    }

    function finishDrag(): void {
        if (draggingWindow) {
            if (dropTargetWsName !== "") {
                moveWindowToWorkspaceName(draggingWindow, dropTargetWsName);
            } else if (dropTargetWsId >= 0) {
                moveWindowToWorkspace(draggingWindow, dropTargetWsId);
            } else {
                createWorkspaceWithWindow(draggingWindow);
            }
            cancelDrag();
        } else if (draggingWorkspace) {
            const origin = dragOriginIndex;
            const target = dragTargetIndex;
            const initialList = [...dragInitialWorkspaces];

            cancelDrag();

            if (origin >= 0 && target >= 0 && origin !== target && initialList.length > 0) {
                // SICE / SHIFT: remove from origin, insert at target
                const finalOrder = [...initialList];
                const movedItem = finalOrder.splice(origin, 1)[0];
                finalOrder.splice(target, 0, movedItem);

                dropPreview = { origin: origin, target: target };
                dropOrder = finalOrder;
                dropApplyTimer.restart();
            }
        } else {
            cancelDrag();
        }
    }

    function getVisualIndex(cardIndex: int, originIndex: int, targetIndex: int, isDraggingWs: bool): int {
        if (!isDraggingWs || originIndex < 0 || targetIndex < 0 || originIndex === targetIndex) {
            return cardIndex;
        }
        if (cardIndex === originIndex) {
            return targetIndex;
        }
        if (originIndex > targetIndex) {
            // Dragging left (e.g. from 2 to 0): cards between target and origin shift right (+1)
            if (cardIndex >= targetIndex && cardIndex < originIndex) {
                return cardIndex + 1;
            }
        } else if (originIndex < targetIndex) {
            // Dragging right (e.g. from 0 to 2): cards between origin and target shift left (-1)
            if (cardIndex > originIndex && cardIndex <= targetIndex) {
                return cardIndex - 1;
            }
        }
        return cardIndex;
    }

    function applyWorkspaceOrderToHyprland(order: var): void {
        if (!order || order.length === 0) {
            return;
        }

        const sortedSlots = [...order].sort((a, b) => a - b);
        const moves = [];
        let anyChanged = false;

        for (let i = 0; i < order.length; i++) {
            const oldId = order[i];
            const newId = sortedSlots[i];
            if (oldId !== newId) {
                anyChanged = true;
            }
            const toplevels = Hypr.toplevels.values.filter(t => t && t.workspace && t.workspace.id === oldId);
            moves.push({
                oldId: oldId,
                newId: newId,
                toplevels: toplevels,
                tempId: 90000 + i + 1
            });
        }

        if (!anyChanged) {
            return;
        }

        // Preferred: renumber the workspaces themselves. Windows stay where they are in their
        // workspace, so their layouts are untouched, and it is a single batched request instead
        // of one move per window (which re-tiled every window and flooded the shell with events).
        const inOrder = new Set(order);
        const collides = order.some((oldId, i) => oldId !== sortedSlots[i] && !inOrder.has(sortedSlots[i]) && Hypr.workspaces.values.some(w => w && w.id === sortedSlots[i]));
        if (Hypr.usingLua && !collides) {
            const change = (ws, id) => `eval hl.dispatch(hl.dsp.workspace.change_id({ workspace = "${ws}", id = ${id} }))`;
            const batch = [];
            for (const m of moves) {
                if (m.oldId !== m.newId)
                    batch.push(change(m.oldId, m.tempId));
            }
            for (const m of moves) {
                if (m.oldId !== m.newId)
                    batch.push(change(m.tempId, m.newId));
            }
            Hypr.extras.batchMessage(batch);
            // Hyprland does not announce a renumbering, so the shell's copy of the workspaces and
            // of each monitor's active workspace goes stale (the bar kept the old dot lit)
            refreshPasses = 0;
            reorderRefresh.restart();
            return;
        }

        const prevFocusedWsId = Hypr.focusedWorkspace?.id;
        let nextFocusedWsId = prevFocusedWsId;

        for (const m of moves) {
            if (m.oldId === prevFocusedWsId) {
                nextFocusedWsId = m.newId;
                break;
            }
        }

        // Phase 1: Move all windows of changing workspaces to temporary workspace IDs
        for (const m of moves) {
            if (m.oldId !== m.newId) {
                for (const t of m.toplevels) {
                    moveWindowToWorkspace(t, m.tempId);
                }
            }
        }

        // Phase 2: Move windows from temporary IDs to final sequential target IDs
        for (const m of moves) {
            if (m.oldId !== m.newId) {
                for (const t of m.toplevels) {
                    moveWindowToWorkspace(t, m.newId);
                }
            }
        }

        // Phase 3: Switch focus to the new ID of the previously focused workspace
        if (nextFocusedWsId !== undefined && nextFocusedWsId !== null) {
            focusWorkspace(nextFocusedWsId);
        }

        Hyprland.refreshToplevels();
        Hyprland.refreshWorkspaces();
    }

    function createWorkspaceWithWindow(toplevel: HyprlandToplevel): void {
        if (!toplevel) return;

        const newWsId = root.nextAvailableWsId;

        let order = [...root.customWorkspaceOrder];
        if (order.length === 0) {
            const allWs = Hypr.workspaces.values.filter(w => w && !w.name.startsWith("special:"));
            allWs.sort((a, b) => a.id - b.id);
            order = allWs.map(w => w.id);
        }
        if (!order.includes(newWsId)) {
            order.push(newWsId);
            root.customWorkspaceOrder = [...order];
        }

        moveWindowToWorkspace(toplevel, newWsId);
    }

    property int refreshPasses

    Timer {
        id: dropApplyTimer

        interval: 260
        onTriggered: {
            root.applyWorkspaceOrderToHyprland(root.dropOrder);
            dropExpiry.restart();
        }
    }

    // If the windows never change (nothing was reordered), the cards glide back
    Timer {
        id: dropExpiry

        interval: 1500
        onTriggered: root.dropPreview = null
    }

    Timer {
        id: reorderRefresh

        interval: 120
        repeat: true
        onTriggered: {
            // Workspaces first: monitors and windows refer to them by id
            Hyprland.refreshWorkspaces();
            Hyprland.refreshMonitors();
            Hyprland.refreshToplevels();
            if (++root.refreshPasses >= 3)
                stop();
        }
    }

    function swapWorkspaces(wsIdA: int, wsIdB: int, force = false): void {
        if (wsIdA === wsIdB) return;
        const now = Date.now();
        if (!force && (now - lastSwapTime < 280)) return;
        lastSwapTime = now;

        let order = [...root.customWorkspaceOrder];
        if (order.length === 0) {
            const currentList = getNormalWorkspaces(null);
            order = currentList.map(w => w.id);
        }
        if (!order.includes(wsIdA)) order.push(wsIdA);
        if (!order.includes(wsIdB)) order.push(wsIdB);

        const idxA = order.indexOf(wsIdA);
        const idxB = order.indexOf(wsIdB);
        if (idxA >= 0 && idxB >= 0) {
            const temp = order[idxA];
            order[idxA] = order[idxB];
            order[idxB] = temp;
            root.customWorkspaceOrder = [...order];
        }
    }

    readonly property list<string> tabNames: [
        qsTr("Workspaces"),
        qsTr("Special"),
        qsTr("All Windows")
    ]

    function reset(): void {
        searchQuery = "";
        selectedCardIndex = 0;
        selectedWindowIndex = 0;
        expanded = (openMode === 2);
        customWorkspaceOrder = [];
        cancelDrag();
    }

    // Normal workspaces sorted by ID: only workspaces with >= 1 window or currently focused
    function getNormalWorkspaces(monitor: HyprlandMonitor): var {
        const monId = monitor?.id ?? -1;
        const focusedId = Hypr.focusedWorkspace?.id ?? -1;

        const list = Hypr.workspaces.values.filter(ws => {
            if (!ws || ws.name.startsWith("special:"))
                return false;
            if (monId >= 0 && ws.monitor && ws.monitor.id !== monId)
                return false;

            const hasWindows = getToplevelsForWorkspace(ws.id).length > 0;
            const isFocused = ws.id === focusedId;

            return hasWindows || isFocused;
        });

        // Ensure currently focused workspace is included if it matches monitor and not special
        if (Hypr.focusedWorkspace && !Hypr.focusedWorkspace.name.startsWith("special:")) {
            const fw = Hypr.focusedWorkspace;
            const fwMonId = fw.monitor?.id ?? -1;
            if (monId < 0 || fwMonId < 0 || fwMonId === monId) {
                if (!list.some(ws => ws.id === fw.id)) {
                    list.push(fw);
                }
            }
        }

        // Sort by custom order if set, otherwise numerically by ID
        if (root.customWorkspaceOrder.length > 0) {
            list.sort((a, b) => {
                const idxA = root.customWorkspaceOrder.indexOf(a.id);
                const idxB = root.customWorkspaceOrder.indexOf(b.id);
                if (idxA >= 0 && idxB >= 0) return idxA - idxB;
                if (idxA >= 0) return -1;
                if (idxB >= 0) return 1;
                return a.id - b.id;
            });
        } else {
            list.sort((a, b) => a.id - b.id);
        }
        return list;
    }

    // Special / scratchpad workspaces with >= 1 window
    function getSpecialWorkspaces(): var {
        const list = Hypr.workspaces.values.filter(ws => {
            if (!ws || !ws.name.startsWith("special:"))
                return false;
            return getToplevelsForWorkspace(ws.name ?? ws.id).length > 0;
        });
        list.sort((a, b) => a.name.localeCompare(b.name));
        return list;
    }

    // Get all toplevel windows for a given workspace
    function getToplevelsForWorkspace(wsId: var): var {
        return Hypr.toplevels.values.filter(t => {
            if (!t || !t.workspace) return false;
            if (typeof wsId === "number")
                return t.workspace.id === wsId || t.workspace.name === String(wsId);
            if (typeof wsId === "string")
                return t.workspace.name === wsId || String(t.workspace.id) === wsId;
            return false;
        });
    }

    // Get all toplevel windows across all workspaces, filtered by search query
    function getAllToplevels(query: string): var {
        const q = (query ?? "").trim().toLowerCase();
        return Hypr.toplevels.values.filter(t => {
            if (!t) return false;
            if (!q) return true;

            const title = (t.title ?? "").toLowerCase();
            const cls = (t.lastIpcObject?.class ?? t.lastIpcObject?.initialClass ?? "").toLowerCase();
            const wsName = (t.workspace?.name ?? "").toLowerCase();

            return title.includes(q) || cls.includes(q) || wsName.includes(q);
        });
    }

    // Focus a workspace and close overview
    function focusWorkspace(wsId: int, callback: var): void {
        Hypr.dispatch(Hypr.usingLua
            ? `hl.dsp.focus({ workspace = "${wsId}" })`
            : `workspace ${wsId}`);
        if (callback) callback();
    }

    // Toggle/Focus a special workspace
    function toggleSpecialWorkspace(wsName: string, callback: var): void {
        const cleanName = wsName.startsWith("special:") ? wsName.slice("special:".length) : wsName;
        Hypr.dispatch(Hypr.usingLua
            ? `hl.dsp.workspace.toggle_special("${cleanName}")`
            : `togglespecialworkspace ${cleanName}`);
        if (callback) callback();
    }

    // Focus a specific window
    function focusWindow(toplevel: HyprlandToplevel, callback: var): void {
        if (!toplevel) return;
        const addr = toplevel.address;
        const wsName = toplevel.workspace?.name;
        if (wsName && wsName.startsWith("special:")) {
            const cleanName = wsName.slice("special:".length);
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.workspace.toggle_special("${cleanName}")`
                : `togglespecialworkspace ${cleanName}`);
        } else {
            const wsId = toplevel.workspace?.id;
            if (wsId !== undefined) {
                Hypr.dispatch(Hypr.usingLua
                    ? `hl.dsp.focus({ workspace = "${wsId}" })`
                    : `workspace ${wsId}`);
            }
        }
        if (addr) {
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.focus({ window = "address:0x${addr}" })`
                : `focuswindow address:0x${addr}`);
        }
        if (callback) callback();
    }

    // Addresses currently being closed so every ScreencopyView detaches its
    // captureSource and stops live capture BEFORE Hyprland destroys the
    // zwlr_foreign_toplevel_handle_v1 (prevents live-capture / Wayland race crashes).
    property var closingAddresses: ({})
    property var _pendingCloseQueue: []

    function isWindowClosing(addr: var): bool {
        if (!addr)
            return false;
        return !!closingAddresses[String(addr)];
    }

    function _dispatchCloseAddress(addr: string): void {
        if (!addr)
            return;
        Hypr.dispatch(Hypr.usingLua
            ? `hl.dsp.window.close({ window = "address:0x${addr}" })`
            : `closewindow address:0x${addr}`);
    }

    Timer {
        id: closeDispatchTimer

        interval: 25
        repeat: true
        onTriggered: {
            const now = Date.now();
            const remaining = [];
            for (const entry of root._pendingCloseQueue) {
                if (now >= entry.readyAt)
                    root._dispatchCloseAddress(entry.addr);
                else
                    remaining.push(entry);
            }
            root._pendingCloseQueue = remaining;
            if (remaining.length === 0)
                stop();
        }
    }

    Timer {
        id: closeCleanupTimer

        interval: 300
        repeat: true
        onTriggered: {
            const keys = Object.keys(root.closingAddresses);
            if (keys.length === 0) {
                stop();
                return;
            }
            const now = Date.now();
            const pendingSet = new Set(root._pendingCloseQueue.map(e => e.addr));
            const liveSet = new Set(Hypr.toplevels.values.filter(t => t && t.address).map(t => String(t.address)));
            const next = {};
            let changed = false;
            for (const k of keys) {
                const ts = root.closingAddresses[k];
                const keep = pendingSet.has(k) || (liveSet.has(k) && (now - ts < 1500));
                if (keep)
                    next[k] = ts;
                else
                    changed = true;
            }
            if (changed)
                root.closingAddresses = next;
            if (Object.keys(next).length === 0)
                stop();
        }
    }

    // Close a specific window
    function closeWindow(toplevel: HyprlandToplevel): void {
        if (!toplevel)
            return;
        const addr = toplevel.address;
        if (!addr)
            return;
        const key = String(addr);
        if (closingAddresses[key])
            return;

        if (draggingWindow === toplevel)
            cancelDrag();

        const now = Date.now();
        const next = Object.assign({}, closingAddresses);
        next[key] = now;
        closingAddresses = next;

        // Wait ~50ms (~3 frames) so ScreencopyView drops its capture context
        // and the render thread releases its QSG node before Hyprland destroys
        // the toplevel handle.
        _pendingCloseQueue = [..._pendingCloseQueue, { addr: key, readyAt: now + 50 }];
        if (!closeDispatchTimer.running)
            closeDispatchTimer.start();
        if (!closeCleanupTimer.running)
            closeCleanupTimer.start();
    }

    Timer {
        id: moveRefreshTimer

        interval: 120
        onTriggered: {
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }

    // Move a window to a destination workspace ID
    function moveWindowToWorkspace(toplevel: HyprlandToplevel, wsId: int): void {
        if (!toplevel) return;
        const addr = toplevel.address;
        if (addr) {
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.window.move({ window = "address:0x${addr}", workspace = "${wsId}", silent = true })`
                : `movetoworkspacesilent ${wsId},address:0x${addr}`);
            moveRefreshTimer.restart();
        }
    }

    // Move a window to a named workspace (such as "special:music")
    function moveWindowToWorkspaceName(toplevel: HyprlandToplevel, wsName: string): void {
        if (!toplevel || !wsName) return;
        const addr = toplevel.address;
        if (addr) {
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.window.move({ window = "address:0x${addr}", workspace = "${wsName}", silent = true })`
                : `movetoworkspacesilent ${wsName},address:0x${addr}`);
            moveRefreshTimer.restart();
        }
    }

    // Create a new workspace (next highest integer or 1)
    function createNewWorkspace(callback: var): void {
        const normalWs = Hypr.workspaces.values.filter(ws => ws && !ws.name.startsWith("special:"));
        let nextId = 1;
        if (normalWs.length > 0) {
            const maxId = Math.max(...normalWs.map(w => w.id));
            nextId = maxId + 1;
        }
        Hypr.dispatch(Hypr.usingLua
            ? `hl.dsp.focus({ workspace = "${nextId}" })`
            : `workspace ${nextId}`);
        if (callback) callback();
    }
}
