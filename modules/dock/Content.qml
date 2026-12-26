pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Hyprland
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.modules.launcher.services
import qs.services
import QtQml.Models

Item {
    id: root

    required property ScreenState screenState
    required property var panels

    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge
    readonly property int itemSize: Tokens.sizes.launcher.itemHeight * 1.2
    readonly property int iconSize: itemSize * 0.7
    readonly property int magTopHeadroom: Math.ceil(itemSize * 0.4)
    readonly property int magBottomHeadroom: Math.ceil(itemSize * 0.2)
    readonly property int magSideFull: Math.ceil(itemSize * 0.2)
    readonly property real bottomReach: padding + (panels?.borderThickness ?? 0) + 4

    property bool editMode: false
    property bool draggingPinned: false
    readonly property bool contextMenuOpen: contextMenu.expanded
    readonly property real contextMenuHeight: contextMenu.expanded ? contextMenu.menuHeight + padding * 2 : 0

    // Max pinned slots visible while editing so all pinned apps can expand smoothly into view
    readonly property int maxEditSlots: {
        const screenW = panels?.width ?? 1400;
        const runningCount = runningOnlyApps.length;
        const stride = itemSize + Tokens.spacing.medium;
        const runningW = runningCount > 0 ? (runningCount * stride + 2 + Tokens.spacing.medium) : 0;
        const controlsW = itemSize * 2 + Tokens.spacing.medium * 3 + 2;
        const avail = Math.max(stride * Math.max(1, Config.dock.maxSlots), screenW * 0.88 - padding * 2 - runningW - controlsW);
        return Math.max(Config.dock.maxSlots, Math.floor((avail + Tokens.spacing.medium) / stride));
    }

    function dampOvershoot(x: real, max: real): real {
        return max * Math.tanh(x / Math.max(1, max));
    }

    function getCurrentVisualOrder(): var {
        if (typeof visualModel !== "undefined" && visualModel.items) {
            const arr = [];
            for (let i = 0; i < visualModel.items.count; i++) {
                arr.push(visualModel.items.get(i).model.modelData);
            }
            return arr;
        }
        return [...GlobalConfig.dock.pinnedApps];
    }

    function commitVisualOrder(): void {
        const arr = getCurrentVisualOrder();
        const cur = GlobalConfig.dock.pinnedApps;
        if (arr.length !== cur.length || arr.some((v, idx) => v !== cur[idx])) {
            GlobalConfig.dock.pinnedApps = arr;
        }
    }

    function removePinnedAtVisualIndex(visualIndex: int): void {
        const arr = getCurrentVisualOrder();
        if (visualIndex >= 0 && visualIndex < arr.length) {
            arr.splice(visualIndex, 1);
            GlobalConfig.dock.pinnedApps = arr;
        }
    }

    function pinAppById(appId: string): void {
        if (!appId) return;
        const arr = getCurrentVisualOrder();
        if (!arr.includes(appId)) {
            arr.push(appId);
            GlobalConfig.dock.pinnedApps = arr;
        }
    }

    function openAddAppPicker(): void {
        commitVisualOrder();
        root.screenState.launcherPickCallback = (app) => {
            let arr = [...GlobalConfig.dock.pinnedApps];
            if (!arr.includes(app.id)) {
                arr.push(app.id);
                GlobalConfig.dock.pinnedApps = arr;
            }
        };
        root.screenState.launcher = true;
        root.screenState.dock = false;
    }

    property var updateMenuContext: null

    onToplevelsByEntryIdChanged: {
        if (updateMenuContext) updateMenuContext();
    }

    onRunningOnlyAppsChanged: {
        if (updateMenuContext) updateMenuContext();
    }

    onContextMenuOpenChanged: {
        if (!contextMenuOpen) updateMenuContext = null;
    }

    // Map: entryId -> [toplevels] for pinned app instance tracking
    readonly property var toplevelsByEntryId: {
        const toplevels = Hypr.toplevels.values;
        const map = {};
        for (const t of toplevels) {
            const cls = t.lastIpcObject?.class;
            if (!cls) continue;
            const entry = DesktopEntries.heuristicLookup(cls);
            const entryId = entry?.id;
            if (!entryId) continue;
            if (!map[entryId]) map[entryId] = [];
            map[entryId].push(t);
        }
        return map;
    }

    // Running apps NOT in the pinned list, grouped by class
    readonly property var runningOnlyApps: {
        const toplevels = Hypr.toplevels.values;
        const pinnedIds = GlobalConfig.dock.pinnedApps;
        const classMap = {};

        for (const t of toplevels) {
            const cls = t.lastIpcObject?.class;
            if (!cls) continue;
            if (!classMap[cls]) classMap[cls] = [];
            classMap[cls].push(t);
        }

        const result = [];
        for (const [cls, tls] of Object.entries(classMap)) {
            const entry = DesktopEntries.heuristicLookup(cls);
            const entryId = entry?.id;
            if (entryId && pinnedIds.includes(entryId)) continue;
            result.push({ className: cls, toplevels: tls, entry: entry });
        }
        return result;
    }

    // Whether the dock has any visible content (pinned or running apps)
    readonly property bool hasContent: GlobalConfig.dock.pinnedApps.length > 0 || runningOnlyApps.length > 0

    onEditModeChanged: {
        if (!editMode) {
            draggingPinned = false;
            commitVisualOrder();
        }
        if (typeof scrollResetAnim !== "undefined" && listView.contentX !== 0) {
            scrollResetAnim.restart();
        }
    }

    implicitWidth: mainRow.implicitWidth + padding * 2
    implicitHeight: mainRow.implicitHeight + padding * 2

    property real dockHoverX: -1
    readonly property bool dockHovered: !editMode && dockHoverHandler.hovered
    readonly property var bottomEdgeTarget: bottomEdgeClickArea.containsMouse ? findItemAtRowX(bottomEdgeClickArea.mouseX) : null
    readonly property int bottomEdgeHoveredPinnedIdx: bottomEdgeTarget?.type === "pinned" ? bottomEdgeTarget.index : -1
    readonly property int bottomEdgeHoveredRunningIdx: bottomEdgeTarget?.type === "running" ? bottomEdgeTarget.index : -1

    function activatePinnedApp(index: int): void {
        if (root.editMode) return;
        const appId = GlobalConfig.dock.pinnedApps[index];
        if (!appId) return;
        const instances = root.toplevelsByEntryId[appId] ?? [];
        if (instances.length > 0) {
            root.focusWindow(instances[0]);
        } else {
            const entry = root.getAppEntry(appId);
            if (entry) {
                Apps.launch(entry);
                root.screenState.dock = false;
            }
        }
    }

    function activateRunningApp(index: int): void {
        if (root.editMode) return;
        const app = root.runningOnlyApps[index];
        if (app && app.toplevels && app.toplevels.length > 0) {
            root.focusWindow(app.toplevels[0]);
        }
    }

    function findItemAtRowX(x: real): var {
        const stride = root.itemSize + Tokens.spacing.medium;
        const halfGap = Tokens.spacing.medium / 2;
        const pinnedCount = GlobalConfig.dock.pinnedApps.length;

        if (pinnedCount > 0 && x >= -halfGap && x <= pinnedContainer.width + halfGap) {
            const scrolledX = x + listView.contentX;
            for (let i = 0; i < pinnedCount; i++) {
                const left = i * stride - halfGap;
                const right = i * stride + root.itemSize + halfGap;
                if (scrolledX >= left && scrolledX <= right)
                    return { type: "pinned", index: i };
            }
        }

        const runningCount = root.runningOnlyApps.length;
        if (runningCount > 0) {
            let startX = 0;
            if (pinnedCount > 0) {
                startX = pinnedContainer.width + Tokens.spacing.medium + 2 + Tokens.spacing.medium;
            }
            for (let j = 0; j < runningCount; j++) {
                const left = startX + j * stride - halfGap;
                const right = startX + j * stride + root.itemSize + halfGap;
                if (x >= left && x <= right)
                    return { type: "running", index: j };
            }
        }

        return null;
    }

    function getMagnificationScale(itemCenterX: real): real {
        if (!dockHovered || editMode || dockHoverX < 0) return 1.0;
        const dist = Math.abs(dockHoverX - itemCenterX);
        const maxDist = (root.itemSize + Tokens.spacing.medium) * 1.5;
        if (dist >= maxDist) return 1.0;
        const factor = 0.5 * (1.0 + Math.cos(Math.PI * dist / maxDist));
        return 1.0 + 0.25 * factor;
    }

    Item {
        anchors.fill: parent
        anchors.bottomMargin: -root.bottomReach
        z: 100

        WheelHandler {
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => {
                if (GlobalConfig.dock.scrollToLauncher && event.angleDelta.y !== 0) {
                    root.screenState.launcher = true;
                    root.screenState.dock = false;
                }
            }
        }
    }

    // ── Helpers ──────────────────────────────────────────────────────

    function getAppEntry(id: string): var {
        if (!id) return null;
        for (let i = 0; i < Apps.list.length; ++i) {
            if (Apps.list[i].id === id) {
                return Apps.list[i].entry;
            }
        }
        return null;
    }

    function focusWindow(toplevel): void {
        const addr = toplevel.address;
        const wsName = toplevel.workspace?.name;

        // Close an open special overlay when the target window is on a normal workspace
        const openSpecial = (toplevel.monitor ?? Hypr.focusedMonitor)?.lastIpcObject?.specialWorkspace?.name ?? "";
        if (openSpecial.startsWith("special:") && !wsName?.startsWith("special:")) {
            const specialName = openSpecial.slice("special:".length);
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.workspace.toggle_special("${specialName}")`
                : `togglespecialworkspace ${specialName}`);
        }

        // First switch to the workspace (proven pattern)
        if (wsName) {
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.focus({ workspace = "${wsName}" })`
                : `workspace ${wsName}`);
        }

        // Then focus the specific window
        Hypr.dispatch(Hypr.usingLua
            ? `hl.dsp.window.focus({ window = "address:0x${addr}" })`
            : `focuswindow address:0x${addr}`);

        root.screenState.dock = false;
    }

    function closeWindow(toplevel): void {
        const addr = toplevel.address;
        Hypr.dispatch(Hypr.usingLua
            ? `hl.dsp.window.close({ window = "address:0x${addr}" })`
            : `closewindow address:0x${addr}`);
    }

    // ── Context menu builders ───────────────────────────────────────

    function openContextMenuAt(sourceItem: Item, mouseX: real, mouseY: real, items: var): void {
        if (!contextMenu.parent) return;
        const pos = sourceItem.mapToItem(contextMenu.parent, mouseX, mouseY);

        // Clamp menu X to dock bounds so it stays within the input region
        const dockLeft = root.mapToItem(contextMenu.parent, 0, 0).x;
        const dockRight = root.mapToItem(contextMenu.parent, root.width, 0).x;
        const menuWidth = 320;
        const clampedX = Math.max(dockLeft, Math.min(pos.x, dockRight - menuWidth));

        // Above the dock, not over it: blur only covers what is behind the shell, not the dock's own icons
        const dockTop = root.mapToItem(contextMenu.parent, 0, 0).y;
        contextMenu.open(clampedX, Math.min(pos.y, dockTop), items);
    }

    function openPinnedAppMenu(sourceItem: Item, mouseX: real, mouseY: real, appId: string, index: int): void {
        const generateItems = () => {
            const instances = toplevelsByEntryId[appId] ?? [];
            const items = [];

            if (instances.length > 0) {
                items.push({ text: qsTr("New Instance"), icon: "add", action: () => {
                    const entry = getAppEntry(appId);
                    if (entry) Apps.launch(entry);
                    root.screenState.dock = false;
                }});

                for (let i = 0; i < instances.length; i++) {
                    const t = instances[i];
                    const title = t.title || t.lastIpcObject?.class || qsTr("Window");
                    items.push({ text: title, icon: "open_in_new", action: () => {
                        focusWindow(t);
                    }, closeAction: () => {
                        closeWindow(t);
                    }});
                }

                items.push({ separator: true });

                if (instances.length === 1) {
                    items.push({ text: qsTr("Close"), icon: "close", action: () => {
                        closeWindow(instances[0]);
                    }});
                } else {
                    items.push({ text: qsTr("Close All (%1)").arg(instances.length), icon: "close", action: () => {
                        for (const t of instances) closeWindow(t);
                    }});
                }

                items.push({ separator: true });
            }

            items.push({ text: qsTr("Remove"), icon: "remove_circle_outline", action: () => {
                let newApps = [...GlobalConfig.dock.pinnedApps];
                newApps.splice(index, 1);
                GlobalConfig.dock.pinnedApps = newApps;
            }});
            items.push({ text: root.editMode ? qsTr("Done Editing") : qsTr("Edit"), icon: root.editMode ? "check" : "edit", action: () => {
                root.editMode = !root.editMode;
            }});
            items.push({ text: qsTr("Add App"), icon: "add_circle_outline", action: () => {
                root.screenState.launcherPickCallback = (app) => {
                    let arr = [...GlobalConfig.dock.pinnedApps];
                    if (!arr.includes(app.id)) {
                        arr.push(app.id);
                        GlobalConfig.dock.pinnedApps = arr;
                    }
                };
                root.screenState.launcher = true;
                root.screenState.dock = false;
            }});

            return items;
        };

        root.updateMenuContext = () => {
            if (contextMenu.expanded) {
                contextMenu.menuItems = generateItems();
            }
        };

        openContextMenuAt(sourceItem, mouseX, mouseY, generateItems());
    }

    function openRunningAppMenu(sourceItem: Item, mouseX: real, mouseY: real, className: string): void {
        const generateItems = () => {
            let currentToplevels = [];
            for (let i = 0; i < runningOnlyApps.length; i++) {
                if (runningOnlyApps[i].className === className) {
                    currentToplevels = runningOnlyApps[i].toplevels;
                    break;
                }
            }

            if (currentToplevels.length === 0) return null;

            const items = [];
            const entry = DesktopEntries.heuristicLookup(className);

            items.push({ text: qsTr("New Instance"), icon: "add", action: () => {
                if (entry) entry.execute();
                root.screenState.dock = false;
            }});

            for (let i = 0; i < currentToplevels.length; i++) {
                const t = currentToplevels[i];
                const title = t.title || className;
                items.push({ text: title, icon: "open_in_new", action: () => {
                    focusWindow(t);
                }, closeAction: () => {
                    closeWindow(t);
                }});
            }

            items.push({ separator: true });

            if (currentToplevels.length === 1) {
                items.push({ text: qsTr("Close"), icon: "close", action: () => {
                    closeWindow(currentToplevels[0]);
                }});
            } else {
                items.push({ text: qsTr("Close All (%1)").arg(currentToplevels.length), icon: "close", action: () => {
                    for (const t of currentToplevels) closeWindow(t);
                }});
            }

            items.push({ separator: true });

            items.push({ text: qsTr("Pin to Dock"), icon: "push_pin", action: () => {
                if (entry) {
                    let arr = [...GlobalConfig.dock.pinnedApps];
                    if (!arr.includes(entry.id) && arr.length < GlobalConfig.dock.maxSlots) {
                        arr.push(entry.id);
                        GlobalConfig.dock.pinnedApps = arr;
                    }
                }
            }});

            return items;
        };

        root.updateMenuContext = () => {
            if (contextMenu.expanded) {
                const newItems = generateItems();
                if (newItems === null) {
                    contextMenu.close();
                } else {
                    contextMenu.menuItems = newItems;
                }
            }
        };

        const initialItems = generateItems();
        if (initialItems) {
            openContextMenuAt(sourceItem, mouseX, mouseY, initialItems);
        }
    }

    function openEmptySpaceMenu(sourceItem: Item, mouseX: real, mouseY: real): void {
        const items = [];

        items.push({ text: qsTr("Add App"), icon: "add_circle_outline", action: () => {
            root.screenState.launcherPickCallback = (app) => {
                let arr = [...GlobalConfig.dock.pinnedApps];
                if (!arr.includes(app.id)) {
                    arr.push(app.id);
                    GlobalConfig.dock.pinnedApps = arr;
                }
            };
            root.screenState.launcher = true;
            root.screenState.dock = false;
        }});
        items.push({ text: root.editMode ? qsTr("Done Editing") : qsTr("Edit Dock"), icon: root.editMode ? "check" : "edit", action: () => {
            root.editMode = !root.editMode;
        }});

        openContextMenuAt(sourceItem, mouseX, mouseY, items);
    }

    // ── Connections & background handlers ────────────────────────────

    Connections {
        target: root.screenState
        function onDockChanged(): void {
            if (!root.screenState.dock) {
                root.editMode = false;
                contextMenu.close();
            }
        }
    }

    // Long-press on empty dock space to enter edit mode
    MouseArea {
        anchors.fill: parent
        anchors.bottomMargin: -root.bottomReach
        acceptedButtons: Qt.LeftButton
        onPressAndHold: root.editMode = true
        z: -1
    }

    // Right-click on empty dock space
    MouseArea {
        anchors.fill: parent
        anchors.bottomMargin: -root.bottomReach
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => {
            root.openEmptySpaceMenu(root, mouse.x, Math.min(mouse.y, root.height));
        }
        z: -1
    }

    // Extended passive hover zone above row so magnification works both directly on icons
    // AND all the way down to the bottom screen edge without blocking icon MouseAreas
    Item {
        id: dockHoverZone

        anchors.top: mainRow.top
        anchors.left: mainRow.left
        anchors.right: mainRow.right
        anchors.bottom: mainRow.bottom
        anchors.bottomMargin: -root.bottomReach
        z: 50

        HoverHandler {
            id: dockHoverHandler

            blocking: false
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onHoveredChanged: {
                if (hovered)
                    root.dockHoverX = point.position.x;
            }
            onPointChanged: {
                root.dockHoverX = point.position.x;
            }
        }
    }

    // Bottom-edge click/hover hit strip directly below row down to the bottom screen edge
    MouseArea {
        id: bottomEdgeClickArea

        anchors.top: mainRow.bottom
        anchors.left: mainRow.left
        anchors.right: mainRow.right
        height: root.bottomReach
        enabled: !root.editMode
        hoverEnabled: !root.editMode
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: (!root.editMode && root.bottomEdgeTarget !== null) ? Qt.PointingHandCursor : undefined
        z: 10

        onClicked: (mouse) => {
            const target = root.findItemAtRowX(mouse.x);
            if (!target) {
                if (mouse.button === Qt.RightButton)
                    root.openEmptySpaceMenu(root, row.x + mouse.x, root.height);
                return;
            }

            if (mouse.button === Qt.RightButton) {
                if (target.type === "pinned") {
                    const appId = GlobalConfig.dock.pinnedApps[target.index];
                    if (appId)
                        root.openPinnedAppMenu(row, mouse.x, row.height, appId, target.index);
                } else if (target.type === "running") {
                    const app = root.runningOnlyApps[target.index];
                    if (app)
                        root.openRunningAppMenu(row, mouse.x, row.height, app.className);
                }
                return;
            }

            if (target.type === "pinned") {
                root.activatePinnedApp(target.index);
            } else if (target.type === "running") {
                root.activateRunningApp(target.index);
            }
        }

        onPressAndHold: (mouse) => {
            if (mouse.button === Qt.LeftButton)
                root.editMode = true;
        }
    }

    // ── Main layout ─────────────────────────────────────────────────

    Row {
        id: mainRow

        anchors.centerIn: parent
        spacing: 0

    Row {
        id: row

        spacing: Tokens.spacing.medium

        // ── Pinned apps ─────────────────────────────────────────────

        Item {
            id: pinnedContainer

            readonly property int targetSlots: root.editMode
                ? Math.min(listView.count, root.maxEditSlots)
                : Math.min(listView.count, Math.max(1, Config.dock.maxSlots))
            width: listView.count > 0 ? targetSlots * root.itemSize + Math.max(0, targetSlots - 1) * Tokens.spacing.medium : 0
            height: root.itemSize

            Behavior on width {
                Anim {
                    type: Anim.DefaultSpatial
                }
            }

            // Clip wrapper gives magnified icons full top/bottom/edge headroom while still clipping
            // offscreen scrolled slots cleanly on the left/right when count > visible slots.
            Item {
                id: pinnedClipWrapper

                readonly property int edgeGap: Math.max(0, Tokens.spacing.medium - 1)
                readonly property int leftPad: listView.contentX <= 1 ? root.magSideFull : edgeGap
                readonly property int rightPad: listView.contentX >= listView.contentWidth - listView.width - 1 ? root.magSideFull : edgeGap

                x: -leftPad
                y: -root.magTopHeadroom
                width: pinnedContainer.width + leftPad + rightPad
                height: root.itemSize + root.magTopHeadroom + root.magBottomHeadroom
                clip: !root.draggingPinned && (listView.count > pinnedContainer.targetSlots || pinnedContainer.width < listView.contentWidth - 1)

                ListView {
                    id: listView
                    x: pinnedClipWrapper.leftPad
                    y: 0
                    width: pinnedContainer.width
                    height: pinnedClipWrapper.height
                    orientation: ListView.Horizontal
                    spacing: Tokens.spacing.medium
                    interactive: !root.draggingPinned && count > pinnedContainer.targetSlots
                    clip: false

                    Anim {
                        id: scrollResetAnim
                        target: listView
                        property: "contentX"
                        to: 0
                        type: Anim.DefaultSpatial
                    }

                    displaced: Transition {
                        Anim {
                            properties: "x"
                            type: Anim.DefaultSpatial
                        }
                    }

                    model: DelegateModel {
                        id: visualModel
                        model: GlobalConfig.dock.pinnedApps

                        delegate: Item {
                            id: delegateRoot
                            width: root.itemSize
                            height: listView.height
                            z: held || returnAnim.running ? 50 : Math.round((contentItem.magScale - 1.0) * 100)

                            required property string modelData
                            required property int index

                            readonly property var entry: root.getAppEntry(modelData)
                            readonly property var instances: root.toplevelsByEntryId[modelData] ?? []
                            readonly property int instanceCount: instances.length

                            property bool held: false
                            property real grabOffset: 0
                            property real dragContentX: 0

                            // Drag-to-reorder controller in edit mode (stays locked to slot,
                            // while contentItem tracks cursor smoothly in listView.contentItem coords).
                            MouseArea {
                                id: editDragArea
                                x: 0
                                y: root.magTopHeadroom
                                width: root.itemSize
                                height: root.itemSize
                                z: -1
                                enabled: root.editMode
                                hoverEnabled: root.editMode
                                preventStealing: true
                                acceptedButtons: Qt.LeftButton
                                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                                onPressed: (mouse) => {
                                    returnAnim.stop();
                                    const startX = editDragArea.mapToItem(listView.contentItem, mouse.x, 0).x;
                                    delegateRoot.grabOffset = startX - delegateRoot.x;
                                    delegateRoot.dragContentX = startX;
                                    delegateRoot.held = true;
                                    root.draggingPinned = true;

                                    contentItem.x = Qt.binding(() => {
                                        const stride = root.itemSize + Tokens.spacing.medium;
                                        const maxLeft = Math.max(0, (visualModel.items.count - 1) * stride);
                                        const maxOvershoot = Tokens.padding.large * 1.5;
                                        const rawLeft = delegateRoot.dragContentX - delegateRoot.grabOffset;
                                        let clampedLeft = rawLeft;
                                        if (rawLeft < 0)
                                            clampedLeft = -root.dampOvershoot(-rawLeft, maxOvershoot);
                                        else if (rawLeft > maxLeft)
                                            clampedLeft = maxLeft + root.dampOvershoot(rawLeft - maxLeft, maxOvershoot);
                                        return clampedLeft - delegateRoot.x;
                                    });
                                }

                                onPositionChanged: (mouse) => {
                                    if (!delegateRoot.held)
                                        return;
                                    const curX = editDragArea.mapToItem(listView.contentItem, mouse.x, 0).x;
                                    delegateRoot.dragContentX = curX;

                                    const stride = root.itemSize + Tokens.spacing.medium;
                                    const centerX = (curX - delegateRoot.grabOffset) + root.itemSize / 2;
                                    const targetIdx = Math.max(0, Math.min(visualModel.items.count - 1, Math.floor(centerX / stride)));
                                    const fromIdx = delegateRoot.DelegateModel.itemsIndex;
                                    if (targetIdx !== fromIdx) {
                                        visualModel.items.move(fromIdx, targetIdx);
                                    }
                                }

                                function finishDrag(): void {
                                    if (!delegateRoot.held)
                                        return;
                                    contentItem.x = contentItem.x;
                                    delegateRoot.held = false;
                                    root.draggingPinned = false;
                                    returnAnim.restart();
                                }

                                onReleased: finishDrag()
                                onCanceled: finishDrag()
                            }

                            Anim {
                                id: returnAnim
                                target: contentItem
                                property: "x"
                                to: 0
                                type: Anim.FastSpatial
                            }

                            Item {
                                id: contentItem
                                width: root.itemSize
                                height: root.itemSize

                                readonly property real itemCenterX: delegateRoot.x - listView.contentX + root.itemSize / 2
                                readonly property real magScale: root.getMagnificationScale(itemCenterX)
                                readonly property bool shouldWobble: root.editMode && !delegateRoot.held

                                scale: delegateRoot.held ? 1.12 : (root.editMode ? 0.94 : magScale)
                                y: delegateRoot.held
                                    ? (root.magTopHeadroom - 8)
                                    : (root.magTopHeadroom - (magScale - 1.0) * height * 0.45)

                                onShouldWobbleChanged: {
                                    if (shouldWobble) {
                                        resetRotationAnim.stop();
                                        wobbleAnim.restart();
                                    } else {
                                        wobbleAnim.stop();
                                        resetRotationAnim.restart();
                                    }
                                }

                                Component.onCompleted: {
                                    if (shouldWobble)
                                        wobbleAnim.start();
                                }

                                Behavior on scale {
                                    Anim {
                                        type: Anim.FastSpatial
                                    }
                                }
                                Behavior on y {
                                    Anim {
                                        type: Anim.FastSpatial
                                    }
                                }

                                // Organic staggered wobble in edit mode; always resets smoothly to 0° when stopped
                                SequentialAnimation {
                                    id: wobbleAnim
                                    loops: Animation.Infinite
                                    readonly property real dir: (delegateRoot.index % 2 === 0) ? 1 : -1
                                    readonly property int halfDur: 130 + (delegateRoot.index % 3) * 18

                                    NumberAnimation {
                                        target: contentItem
                                        property: "rotation"
                                        to: 2.2 * wobbleAnim.dir
                                        duration: wobbleAnim.halfDur
                                        easing.type: Easing.InOutSine
                                    }
                                    NumberAnimation {
                                        target: contentItem
                                        property: "rotation"
                                        to: -2.2 * wobbleAnim.dir
                                        duration: wobbleAnim.halfDur * 2
                                        easing.type: Easing.InOutSine
                                    }
                                    NumberAnimation {
                                        target: contentItem
                                        property: "rotation"
                                        to: 0
                                        duration: wobbleAnim.halfDur
                                        easing.type: Easing.InOutSine
                                    }
                                }

                                Anim {
                                    id: resetRotationAnim
                                    target: contentItem
                                    property: "rotation"
                                    to: 0
                                    type: Anim.FastSpatial
                                }

                                // Item background with morphing radius, border, and elevation in edit/drag states
                                StyledRect {
                                    id: tileBg
                                    anchors.fill: parent
                                    radius: delegateRoot.held ? Tokens.rounding.extraLarge : Tokens.rounding.large
                                    color: delegateRoot.held
                                        ? Colours.layer(Colours.tPalette.m3surfaceContainer, 2)
                                        : Colours.tPalette.m3surfaceContainer
                                    border.width: delegateRoot.held ? 2 : (root.editMode ? 1 : 0)
                                    border.color: delegateRoot.held
                                        ? Colours.palette.m3primary
                                        : Qt.alpha(Colours.palette.m3outlineVariant, 0.75)

                                    Behavior on radius {
                                        Anim { type: Anim.FastSpatial }
                                    }
                                    Behavior on border.width {
                                        Anim { type: Anim.DefaultEffects }
                                    }
                                    Behavior on border.color {
                                        CAnim {}
                                    }

                                    Elevation {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        z: -1
                                        visible: !GameMode.enabled
                                        level: delegateRoot.held ? 3 : 1
                                    }

                                    GlassRim {
                                        z: 2
                                        radius: parent.radius
                                    }
                                }

                                StateLayer {
                                    radius: tileBg.radius
                                    anchors.fill: parent
                                    disabled: root.editMode
                                    manualHoverOverride: !root.editMode && root.bottomEdgeHoveredPinnedIdx === delegateRoot.index
                                    manualPressOverride: !root.editMode && root.bottomEdgeHoveredPinnedIdx === delegateRoot.index && bottomEdgeClickArea.pressed && (bottomEdgeClickArea.pressedButtons & Qt.LeftButton) !== 0
                                    onClicked: root.activatePinnedApp(delegateRoot.DelegateModel.itemsIndex)
                                    onPressAndHold: root.editMode = true
                                }

                                // Right-click for context menu
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !delegateRoot.held
                                    acceptedButtons: Qt.RightButton
                                    onClicked: (mouse) => {
                                        root.openPinnedAppMenu(contentItem, mouse.x, mouse.y, delegateRoot.modelData, delegateRoot.DelegateModel.itemsIndex);
                                    }
                                }

                                IconImage {
                                    asynchronous: true
                                    source: Quickshell.iconPath(delegateRoot.entry?.icon, "image-missing")
                                    width: root.iconSize
                                    height: root.iconSize
                                    anchors.centerIn: parent
                                }

                                // Running instance count badge (morphs out smoothly in edit mode)
                                Rectangle {
                                    readonly property bool shown: delegateRoot.instanceCount > 0 && !root.editMode
                                    visible: opacity > 0.01
                                    opacity: shown ? 1 : 0
                                    scale: shown ? 1 : 0.4
                                    anchors.bottom: parent.bottom
                                    anchors.right: parent.right
                                    anchors.bottomMargin: -2
                                    anchors.rightMargin: -2
                                    width: Math.max(badgeText.implicitWidth + 8, height)
                                    height: badgeText.implicitHeight + 4
                                    radius: height / 2
                                    color: Colours.palette.m3tertiary
                                    border.width: 2
                                    border.color: Colours.palette.m3surface
                                    z: 5

                                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                                    Behavior on scale { Anim { type: Anim.FastSpatial } }

                                    StyledText {
                                        id: badgeText
                                        anchors.centerIn: parent
                                        text: delegateRoot.instanceCount
                                        color: Colours.palette.m3onTertiary
                                        font: Tokens.font.label.small
                                    }
                                }

                                // Edit mode remove badge (springs in/out smoothly)
                                Rectangle {
                                    id: removeBadge
                                    readonly property bool shown: root.editMode && !delegateRoot.held
                                    visible: opacity > 0.01
                                    opacity: shown ? 1 : 0
                                    scale: shown ? (removeMouse.pressed ? 0.9 : (removeMouse.containsMouse ? 1.15 : 1.0)) : 0.3
                                    width: Math.max(20, root.iconSize * 0.44)
                                    height: width
                                    radius: width / 2
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.topMargin: -width * 0.28
                                    anchors.rightMargin: -width * 0.28
                                    z: 15

                                    color: Colours.palette.m3error
                                    border.width: 2
                                    border.color: Colours.palette.m3surface

                                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                                    Behavior on scale { Anim { type: Anim.FastSpatial } }

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: "remove"
                                        color: Colours.palette.m3onError
                                        fontStyle: Tokens.font.icon.small
                                    }

                                    MouseArea {
                                        id: removeMouse
                                        anchors.fill: parent
                                        anchors.margins: -3
                                        enabled: removeBadge.shown
                                        hoverEnabled: removeBadge.shown
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.removePinnedAtVisualIndex(delegateRoot.DelegateModel.itemsIndex)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Divider between pinned and running-only apps ────────────

        Rectangle {
            visible: GlobalConfig.dock.pinnedApps.length > 0 && root.runningOnlyApps.length > 0
            width: 2
            height: root.itemSize * 0.5
            y: (root.itemSize - height) / 2
            radius: 1
            color: Colours.palette.m3outlineVariant
            opacity: 0.6
        }

        // ── Running-only apps (not pinned) ──────────────────────────

        Repeater {
            model: root.runningOnlyApps

            delegate: Item {
                id: runningItem

                required property var modelData
                required property int index

                readonly property string className: modelData.className
                readonly property var toplevels: modelData.toplevels
                readonly property var appEntry: modelData.entry

                width: root.itemSize
                height: root.itemSize

                readonly property real runningStartX: {
                    let w = 0;
                    if (listView.count > 0) {
                        w += pinnedContainer.width + Tokens.spacing.medium;
                        if (root.runningOnlyApps.length > 0) {
                            w += 2 + Tokens.spacing.medium; // divider
                        }
                    }
                    return w;
                }
                readonly property real itemCenterX: runningStartX + runningItem.index * (root.itemSize + Tokens.spacing.medium) + root.itemSize / 2
                readonly property real magScale: root.getMagnificationScale(itemCenterX)

                scale: root.editMode ? 0.94 : magScale
                y: root.editMode ? 0 : -(magScale - 1.0) * height * 0.45
                z: Math.round((magScale - 1.0) * 100)

                Behavior on scale {
                    Anim { type: Anim.FastSpatial }
                }
                Behavior on y {
                    Anim { type: Anim.FastSpatial }
                }

                // Item background
                StyledRect {
                    anchors.fill: parent
                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainer

                    Elevation {
                        anchors.fill: parent
                        radius: parent.radius
                        z: -1
                        visible: !GameMode.enabled
                        level: 1
                    }

                    GlassRim {
                        z: 2
                        radius: parent.radius
                    }
                }

                StateLayer {
                    radius: Tokens.rounding.large
                    anchors.fill: parent
                    disabled: root.editMode
                    manualHoverOverride: !root.editMode && root.bottomEdgeHoveredRunningIdx === runningItem.index
                    manualPressOverride: !root.editMode && root.bottomEdgeHoveredRunningIdx === runningItem.index && bottomEdgeClickArea.pressed && (bottomEdgeClickArea.pressedButtons & Qt.LeftButton) !== 0
                    onClicked: root.activateRunningApp(runningItem.index)
                    onPressAndHold: root.editMode = true
                }

                // Right-click for context menu
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onClicked: (mouse) => {
                        root.openRunningAppMenu(runningItem, mouse.x, mouse.y, runningItem.className);
                    }
                }

                IconImage {
                    asynchronous: true
                    source: Quickshell.iconPath(runningItem.appEntry?.icon ?? runningItem.className, "image-missing")
                    width: root.iconSize
                    height: root.iconSize
                    anchors.centerIn: parent
                }

                // Running instance count badge
                Rectangle {
                    readonly property bool shown: runningItem.toplevels.length > 0 && !root.editMode
                    visible: opacity > 0.01
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.4
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.bottomMargin: -2
                    anchors.rightMargin: -2
                    width: Math.max(runBadgeText.implicitWidth + 8, height)
                    height: runBadgeText.implicitHeight + 4
                    radius: height / 2
                    color: Colours.palette.m3tertiary
                    border.width: 2
                    border.color: Colours.palette.m3surface
                    z: 5

                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                    Behavior on scale { Anim { type: Anim.FastSpatial } }

                    StyledText {
                        id: runBadgeText
                        anchors.centerIn: parent
                        text: runningItem.toplevels.length
                        color: Colours.palette.m3onTertiary
                        font: Tokens.font.label.small
                    }
                }

                // Edit mode quick-pin badge for running-only apps
                Rectangle {
                    id: pinBadge
                    readonly property bool shown: root.editMode && !!runningItem.appEntry?.id
                    visible: opacity > 0.01
                    opacity: shown ? 1 : 0
                    scale: shown ? (pinMouse.pressed ? 0.9 : (pinMouse.containsMouse ? 1.15 : 1.0)) : 0.3
                    width: Math.max(20, root.iconSize * 0.44)
                    height: width
                    radius: width / 2
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -width * 0.28
                    anchors.rightMargin: -width * 0.28
                    z: 15

                    color: Colours.palette.m3primary
                    border.width: 2
                    border.color: Colours.palette.m3surface

                    Behavior on opacity { Anim { type: Anim.FastEffects } }
                    Behavior on scale { Anim { type: Anim.FastSpatial } }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "add"
                        color: Colours.palette.m3onPrimary
                        fontStyle: Tokens.font.icon.small
                    }

                    MouseArea {
                        id: pinMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        enabled: pinBadge.shown
                        hoverEnabled: pinBadge.shown
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.pinAppById(runningItem.appEntry.id)
                    }
                }
            }
        }

        // ── Add button (only when dock is completely empty) ─────────

        StyledRect {
            width: root.itemSize
            height: root.itemSize
            visible: !root.hasContent && !root.editMode
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainer

            GlassRim {
                z: 2
                radius: parent.radius
            }

            StateLayer {
                radius: parent.radius
                onClicked: root.openAddAppPicker()
            }

            MaterialIcon {
                text: "add"
                color: Colours.palette.m3onSurface
                fontStyle: Tokens.font.icon.extraLarge
                anchors.centerIn: parent
            }
        }
    }

    // ── Morphing Edit Mode action cluster (Add + Done) ──────────────

    Item {
        id: editControls

        readonly property real targetWidth: root.editMode ? (editControlsRow.implicitWidth + Tokens.spacing.medium) : 0

        width: targetWidth
        height: root.itemSize
        visible: width > 0.5 || root.editMode
        opacity: root.editMode ? 1 : 0
        clip: true

        Behavior on width {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Row {
            id: editControlsRow

            x: Tokens.spacing.medium
            height: parent.height
            spacing: Tokens.spacing.small

            Rectangle {
                width: 2
                height: root.itemSize * 0.5
                y: (root.itemSize - height) / 2
                radius: 1
                color: Colours.palette.m3outlineVariant
                opacity: 0.6
            }

            // Add App button (tonal pill)
            StyledRect {
                id: editAddBtn
                width: root.itemSize
                height: root.itemSize
                radius: editAddLayer.pressed ? Tokens.rounding.medium : Tokens.rounding.large
                color: Colours.palette.m3secondaryContainer
                scale: root.editMode ? (editAddLayer.pressed ? 0.92 : 1.0) : 0.7

                Behavior on radius { Anim { type: Anim.FastSpatial } }
                Behavior on scale { Anim { type: Anim.FastSpatial } }

                GlassRim {
                    z: 2
                    radius: parent.radius
                }

                StateLayer {
                    id: editAddLayer
                    radius: parent.radius
                    color: Colours.palette.m3onSecondaryContainer
                    disabled: !root.editMode
                    onClicked: root.openAddAppPicker()
                }

                MaterialIcon {
                    text: "add"
                    color: Colours.palette.m3onSecondaryContainer
                    fontStyle: Tokens.font.icon.large
                    anchors.centerIn: parent
                }
            }

            // Done editing button (filled primary pill)
            StyledRect {
                id: editDoneBtn
                width: root.itemSize
                height: root.itemSize
                radius: editDoneLayer.pressed ? Tokens.rounding.medium : Tokens.rounding.full
                color: Colours.palette.m3primary
                scale: root.editMode ? (editDoneLayer.pressed ? 0.92 : 1.0) : 0.7

                Behavior on radius { Anim { type: Anim.FastSpatial } }
                Behavior on scale { Anim { type: Anim.FastSpatial } }

                GlassRim {
                    z: 2
                    radius: parent.radius
                }

                StateLayer {
                    id: editDoneLayer
                    radius: parent.radius
                    color: Colours.palette.m3onPrimary
                    disabled: !root.editMode
                    onClicked: root.editMode = false
                }

                MaterialIcon {
                    text: "check"
                    color: Colours.palette.m3onPrimary
                    fontStyle: Tokens.font.icon.large
                    anchors.centerIn: parent
                }
            }
        }
    }
    }

    // ── Context menu ────────────────────────────────────────────────

    DockContextMenu {
        id: contextMenu
    }
}
