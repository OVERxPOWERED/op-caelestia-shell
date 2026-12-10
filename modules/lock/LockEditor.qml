pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import M3Shapes
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services

StyledWindow {
    id: root

    required property Pam pamService

    property string selectedWidgetId: "center"
    property bool resizeKeyMode: false
    property bool shapePickerOpen: false
    property var undoStack: []
    property var redoStack: []
    property var pendingGestureSnap: null

    readonly property bool arrowResizes: sizeBarHover.hovered || resizeKeyMode

    readonly property var layoutMap: ({
        center: { prop: "centerLayout", min: 0.75, max: 1.35, label: qsTr("Center") },
        hero: { prop: "heroLayout", min: 0.75, max: 1.35, label: qsTr("Hero header") },
        weather: { prop: "weatherLayout", min: 0.75, max: 1.45, label: qsTr("Weather") },
        resources: { prop: "resourcesLayout", min: 0.75, max: 1.45, label: qsTr("Resources") },
        media: { prop: "mediaLayout", min: 0.75, max: 1.45, label: qsTr("Media") },
        fetch: { prop: "fetchLayout", min: 0.75, max: 1.45, label: Config.lock.showGif ? qsTr("GIF") : qsTr("Fetch") },
        notifs: { prop: "notifsLayout", min: 0.75, max: 1.45, label: qsTr("Notifications") }
    })

    readonly property var profileShapeList: [
        { id: "ClamShell", label: qsTr("Clam"), shape: MaterialShape.ClamShell },
        { id: "Circle", label: qsTr("Circle"), shape: MaterialShape.Circle },
        { id: "Cookie4Sided", label: qsTr("Cookie 4"), shape: MaterialShape.Cookie4Sided },
        { id: "Cookie6Sided", label: qsTr("Cookie 6"), shape: MaterialShape.Cookie6Sided },
        { id: "Cookie9Sided", label: qsTr("Cookie 9"), shape: MaterialShape.Cookie9Sided },
        { id: "Cookie12Sided", label: qsTr("Cookie 12"), shape: MaterialShape.Cookie12Sided },
        { id: "Sunny", label: qsTr("Sunny"), shape: MaterialShape.Sunny },
        { id: "VerySunny", label: qsTr("Burst"), shape: MaterialShape.VerySunny },
        { id: "SoftBurst", label: qsTr("Soft burst"), shape: MaterialShape.SoftBurst },
        { id: "Pentagon", label: qsTr("Pentagon"), shape: MaterialShape.Pentagon },
        { id: "Gem", label: qsTr("Gem"), shape: MaterialShape.Gem },
        { id: "Arch", label: qsTr("Arch"), shape: MaterialShape.Arch },
        { id: "Slanted", label: qsTr("Slanted"), shape: MaterialShape.Slanted },
        { id: "Diamond", label: qsTr("Diamond"), shape: MaterialShape.Diamond },
        { id: "Clover4Leaf", label: qsTr("Clover"), shape: MaterialShape.Clover4Leaf },
        { id: "Ghostish", label: qsTr("Blob"), shape: MaterialShape.Ghostish }
    ]

    function layoutObjFor(id: string): var {
        const meta = layoutMap[id];
        return meta ? GlobalConfig.lock[meta.prop] : null;
    }

    function captureSnapshot(): var {
        const layouts = {};
        for (const id of Object.keys(layoutMap)) {
            const o = layoutObjFor(id);
            layouts[id] = { x: o.x, y: o.y, scale: o.scale };
        }
        return {
            layouts,
            showWeather: GlobalConfig.lock.showWeather,
            showResources: GlobalConfig.lock.showResources,
            showMedia: GlobalConfig.lock.showMedia,
            showFetch: GlobalConfig.lock.showFetch,
            showNotifs: GlobalConfig.lock.showNotifs,
            gridSnap: GlobalConfig.lock.gridSnap,
            profileShape: GlobalConfig.lock.profileShape,
            randomProfileShape: GlobalConfig.lock.randomProfileShape,
            centerPosition: GlobalConfig.lock.centerPosition,
            weatherPosition: GlobalConfig.lock.weatherPosition,
            resourcesPosition: GlobalConfig.lock.resourcesPosition,
            mediaPosition: GlobalConfig.lock.mediaPosition,
            fetchPosition: GlobalConfig.lock.fetchPosition,
            notifsPosition: GlobalConfig.lock.notifsPosition
        };
    }

    function snapshotsEqual(a: var, b: var): bool {
        return JSON.stringify(a) === JSON.stringify(b);
    }

    function applySnapshot(snap: var): void {
        if (!snap)
            return;
        for (const id of Object.keys(layoutMap)) {
            const o = layoutObjFor(id);
            const s = snap.layouts[id];
            if (o && s) {
                o.x = s.x;
                o.y = s.y;
                o.scale = s.scale;
            }
        }
        GlobalConfig.lock.showWeather = snap.showWeather;
        GlobalConfig.lock.showResources = snap.showResources;
        GlobalConfig.lock.showMedia = snap.showMedia;
        GlobalConfig.lock.showFetch = snap.showFetch;
        GlobalConfig.lock.showNotifs = snap.showNotifs;
        GlobalConfig.lock.gridSnap = snap.gridSnap;
        GlobalConfig.lock.profileShape = snap.profileShape;
        GlobalConfig.lock.randomProfileShape = snap.randomProfileShape;
        GlobalConfig.lock.centerPosition = snap.centerPosition;
        GlobalConfig.lock.weatherPosition = snap.weatherPosition;
        GlobalConfig.lock.resourcesPosition = snap.resourcesPosition;
        GlobalConfig.lock.mediaPosition = snap.mediaPosition;
        GlobalConfig.lock.fetchPosition = snap.fetchPosition;
        GlobalConfig.lock.notifsPosition = snap.notifsPosition;
    }

    function recordUndo(prevSnap: var): void {
        const cur = captureSnapshot();
        if (!prevSnap || snapshotsEqual(prevSnap, cur))
            return;
        const next = undoStack.slice(-39);
        next.push(prevSnap);
        undoStack = next;
        redoStack = [];
    }

    function undo(): void {
        if (undoStack.length === 0)
            return;
        const cur = captureSnapshot();
        const nextUndo = undoStack.slice();
        const prev = nextUndo.pop();
        undoStack = nextUndo;
        const nextRedo = redoStack.slice();
        nextRedo.push(cur);
        redoStack = nextRedo;
        applySnapshot(prev);
    }

    function redo(): void {
        if (redoStack.length === 0)
            return;
        const cur = captureSnapshot();
        const nextRedo = redoStack.slice();
        const nextSnap = nextRedo.pop();
        redoStack = nextRedo;
        const nextUndo = undoStack.slice();
        nextUndo.push(cur);
        undoStack = nextUndo;
        applySnapshot(nextSnap);
    }

    function setWidgetScale(id: string, nextScale: real): void {
        const meta = layoutMap[id];
        if (!meta)
            return;
        const clamped = CUtils.clamp(nextScale, meta.min, meta.max);
        GlobalConfig.lock[meta.prop].scale = Math.round(clamped * 100) / 100;
    }

    function moveWidgetToPx(id: string, px: real, py: real, w: real, h: real): void {
        const obj = layoutObjFor(id);
        if (!obj)
            return;

        const pad = content.edgePad;
        const usableW = Math.max(1, content.width - pad * 2);
        const usableH = Math.max(1, content.height - pad * 2);
        let targetX = px;
        let targetY = py;

        if (GlobalConfig.lock.gridSnap) {
            const cellW = usableW / Math.max(4, Config.lock.gridColumns);
            const cellH = usableH / Math.max(4, Config.lock.gridRows);
            targetX = pad + Math.round((px - pad) / cellW) * cellW;
            targetY = pad + Math.round((py - pad) / cellH) * cellH;
        }

        const spanX = Math.max(1, usableW - w);
        const spanY = Math.max(1, usableH - h);
        targetX = CUtils.clamp(targetX, pad, pad + spanX);
        targetY = CUtils.clamp(targetY, pad, pad + spanY);

        obj.x = Math.round(((targetX - pad) / spanX) * 10000) / 10000;
        obj.y = Math.round(((targetY - pad) / spanY) * 10000) / 10000;
    }

    function nudgeWidget(id: string, dxSteps: int, dySteps: int, fineStep: real): void {
        const geom = content.slotGeometry(id);
        if (!geom)
            return;

        const pad = content.edgePad;
        const usableW = Math.max(1, content.width - pad * 2);
        const usableH = Math.max(1, content.height - pad * 2);
        const stepX = GlobalConfig.lock.gridSnap ? (usableW / Math.max(4, Config.lock.gridColumns)) : fineStep;
        const stepY = GlobalConfig.lock.gridSnap ? (usableH / Math.max(4, Config.lock.gridRows)) : fineStep;

        const snapBefore = captureSnapshot();
        moveWidgetToPx(id, geom.x + dxSteps * stepX, geom.y + dySteps * stepY, geom.w, geom.h);
        recordUndo(snapBefore);
    }

    function resetWidget(id: string): void {
        const obj = layoutObjFor(id);
        if (!obj)
            return;
        obj.x = -1;
        obj.y = -1;
        obj.scale = 1.0;
    }

    function resetAllLayouts(): void {
        const snapBefore = captureSnapshot();
        for (const id of Object.keys(layoutMap))
            resetWidget(id);
        GlobalConfig.lock.centerPosition = "center";
        GlobalConfig.lock.weatherPosition = "top-left";
        GlobalConfig.lock.resourcesPosition = "top-right";
        GlobalConfig.lock.mediaPosition = "bottom-left";
        GlobalConfig.lock.fetchPosition = "center-left";
        GlobalConfig.lock.notifsPosition = "bottom-right";
        recordUndo(snapBefore);
    }

    screen: ShellState.lockEditorScreen ?? Screens.screens.find(s => Hypr.monitorFor(s) === Hypr.focusedMonitor) ?? Screens.screens[0]
    name: "lock-editor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    color: "black"

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    contentItem.Config.screen: screen.name
    contentItem.Tokens.screen: screen.name

    QtObject {
        id: previewLock

        property var screen: root.screen
        property Pam pam: root.pamService
        property bool unlocking: false

        function requestPowerConfirm(): void {}
    }

    Item {
        id: editorRoot

        anchors.fill: parent
        focus: true

        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                ShellState.lockEditorOpen = false;
                event.accepted = true;
                return;
            }

            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
            const shift = (event.modifiers & Qt.ShiftModifier) !== 0;

            if (ctrl && event.key === Qt.Key_Z) {
                if (shift)
                    root.redo();
                else
                    root.undo();
                event.accepted = true;
                return;
            }

            if (ctrl && event.key === Qt.Key_Y) {
                root.redo();
                event.accepted = true;
                return;
            }

            if (!root.selectedWidgetId)
                return;
            const obj = root.layoutObjFor(root.selectedWidgetId);
            if (!obj)
                return;

            // Arrow keys resize by 1% only when hovering the size section or after using drag-resize
            if (root.arrowResizes) {
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Right || event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) {
                    const snapBefore = root.captureSnapshot();
                    root.setWidgetScale(root.selectedWidgetId, obj.scale + 0.01);
                    root.recordUndo(snapBefore);
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Down || event.key === Qt.Key_Left || event.key === Qt.Key_Minus) {
                    const snapBefore = root.captureSnapshot();
                    root.setWidgetScale(root.selectedWidgetId, obj.scale - 0.01);
                    root.recordUndo(snapBefore);
                    event.accepted = true;
                    return;
                }
            } else {
                const fineStep = shift ? 16 : 4;
                if (event.key === Qt.Key_Left) {
                    root.nudgeWidget(root.selectedWidgetId, -1, 0, fineStep);
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Right) {
                    root.nudgeWidget(root.selectedWidgetId, 1, 0, fineStep);
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Up) {
                    root.nudgeWidget(root.selectedWidgetId, 0, -1, fineStep);
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Down) {
                    root.nudgeWidget(root.selectedWidgetId, 0, 1, fineStep);
                    event.accepted = true;
                    return;
                }
            }
        }

        // Blurred wallpaper background matching lockscreen
        Item {
            id: background

            anchors.fill: parent

            layer.enabled: Config.lock.backgroundBlur > 0
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: Config.lock.backgroundBlur > 0
                blur: Config.lock.backgroundBlur / 100
                blurMax: 64
                blurMultiplier: 1
            }

            CachingImage {
                anchors.fill: parent
                path: Wallpapers.currentPoster
            }
        }

        // Grid overlay when snap-to-grid is enabled
        Canvas {
            id: gridCanvas

            readonly property int cols: Math.max(4, Config.lock.gridColumns)
            readonly property int rows: Math.max(4, Config.lock.gridRows)
            readonly property int pad: content.edgePad
            readonly property color lineCol: Qt.alpha(Colours.palette.m3onSurface, 0.07)
            readonly property color majorCol: Qt.alpha(Colours.palette.m3primary, 0.16)
            readonly property color borderCol: Qt.alpha(Colours.palette.m3primary, 0.24)

            anchors.fill: parent
            opacity: Config.lock.gridSnap ? 1 : 0
            visible: opacity > 0
            z: 5

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onColsChanged: requestPaint()
            onRowsChanged: requestPaint()
            onPadChanged: requestPaint()
            onLineColChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);

                const uw = Math.max(1, width - pad * 2);
                const uh = Math.max(1, height - pad * 2);
                const cellW = uw / cols;
                const cellH = uh / rows;

                ctx.lineWidth = 1;
                ctx.strokeStyle = lineCol;
                ctx.beginPath();
                for (let c = 1; c < cols; c++) {
                    if (c % 4 === 0)
                        continue;
                    const x = Math.round(pad + c * cellW) + 0.5;
                    ctx.moveTo(x, pad);
                    ctx.lineTo(x, height - pad);
                }
                for (let r = 1; r < rows; r++) {
                    if (r % 4 === 0)
                        continue;
                    const y = Math.round(pad + r * cellH) + 0.5;
                    ctx.moveTo(pad, y);
                    ctx.lineTo(width - pad, y);
                }
                ctx.stroke();

                ctx.strokeStyle = majorCol;
                ctx.beginPath();
                for (let c = 4; c < cols; c += 4) {
                    const x = Math.round(pad + c * cellW) + 0.5;
                    ctx.moveTo(x, pad);
                    ctx.lineTo(x, height - pad);
                }
                for (let r = 4; r < rows; r += 4) {
                    const y = Math.round(pad + r * cellH) + 0.5;
                    ctx.moveTo(pad, y);
                    ctx.lineTo(width - pad, y);
                }
                ctx.stroke();

                ctx.strokeStyle = borderCol;
                ctx.strokeRect(pad + 0.5, pad + 0.5, uw - 1, uh - 1);
            }
        }

        // Click empty background to clear selection and exit resize-key mode
        MouseArea {
            anchors.fill: parent
            z: 1
            onClicked: {
                root.selectedWidgetId = "";
                root.resizeKeyMode = false;
                editorRoot.forceActiveFocus();
            }
        }

        // Live lockscreen widgets in editor mode
        Content {
            id: content

            anchors.fill: parent
            z: 10
            lock: previewLock
            blurSource: background
            revealProgress: 1
            editorMode: true
            selectedWidgetId: root.selectedWidgetId

            onEditorWidgetSelected: id => {
                root.selectedWidgetId = id;
                editorRoot.forceActiveFocus();
            }

            onEditorDragStarted: id => {
                root.resizeKeyMode = false;
                root.pendingGestureSnap = root.captureSnapshot();
            }

            onEditorResizeStarted: id => {
                root.resizeKeyMode = true;
                root.pendingGestureSnap = root.captureSnapshot();
            }

            onEditorGestureEnded: id => {
                if (root.pendingGestureSnap) {
                    root.recordUndo(root.pendingGestureSnap);
                    root.pendingGestureSnap = null;
                }
            }

            onEditorWidgetMoved: (id, px, py, w, h) => root.moveWidgetToPx(id, px, py, w, h)

            onEditorWidgetResized: (id, newScale) => root.setWidgetScale(id, newScale)

            onEditorWidgetHideRequested: id => {
                const snapBefore = root.captureSnapshot();
                root.resizeKeyMode = false;
                if (id === "weather")
                    GlobalConfig.lock.showWeather = false;
                else if (id === "resources")
                    GlobalConfig.lock.showResources = false;
                else if (id === "media")
                    GlobalConfig.lock.showMedia = false;
                else if (id === "fetch")
                    GlobalConfig.lock.showFetch = false;
                else if (id === "notifs")
                    GlobalConfig.lock.showNotifs = false;
                if (root.selectedWidgetId === id)
                    root.selectedWidgetId = "";
                root.recordUndo(snapBefore);
                editorRoot.forceActiveFocus();
            }
        }

        // Top floating Studio Toolbar
        StyledRect {
            id: toolbar

            z: 200
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: Tokens.padding.medium
            implicitWidth: Math.min(parent.width - Tokens.padding.large * 2, toolbarRow.implicitWidth + Tokens.padding.medium * 2)
            implicitHeight: toolbarRow.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.tPalette.m3surfaceContainer, 0.92)
            antialiasing: true

            GlassRim {
                z: 10
                radius: toolbar.radius
                deepBevel: true
            }

            RowLayout {
                id: toolbarRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.small

                // Grid snap toggle
                StyledRect {
                    implicitWidth: gridRow.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: gridRow.implicitHeight + Tokens.padding.small * 1.5
                    radius: Tokens.rounding.full
                    color: Config.lock.gridSnap ? Colours.palette.m3secondaryContainer : Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.8)

                    StateLayer {
                        radius: parent.radius
                        color: Config.lock.gridSnap ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                        onClicked: {
                            const snapBefore = root.captureSnapshot();
                            root.resizeKeyMode = false;
                            GlobalConfig.lock.gridSnap = !GlobalConfig.lock.gridSnap;
                            root.recordUndo(snapBefore);
                            editorRoot.forceActiveFocus();
                        }
                    }

                    RowLayout {
                        id: gridRow

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.extraSmall

                        MaterialIcon {
                            text: Config.lock.gridSnap ? "grid_on" : "grid_off"
                            color: Config.lock.gridSnap ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            text: Config.lock.gridSnap ? qsTr("Grid snap") : qsTr("Free move")
                            color: Config.lock.gridSnap ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.medium
                        }
                    }
                }

                StyledRect {
                    implicitWidth: 1
                    implicitHeight: 22
                    color: Qt.alpha(Colours.palette.m3outlineVariant, 0.45)
                }

                // Widget visibility toggles
                RowLayout {
                    spacing: 4

                    Repeater {
                        model: [
                            { key: "showWeather", icon: "partly_cloudy_day", label: qsTr("Weather") },
                            { key: "showResources", icon: "monitoring", label: qsTr("Resources") },
                            { key: "showMedia", icon: "music_note", label: qsTr("Media") },
                            { key: "showFetch", icon: "terminal", label: qsTr("Fetch") },
                            { key: "showNotifs", icon: "notifications", label: qsTr("Notifs") }
                        ]

                        StyledRect {
                            id: visChip

                            required property var modelData
                            readonly property bool shown: GlobalConfig.lock[modelData.key]

                            implicitWidth: visRow.implicitWidth + Tokens.padding.small * 2
                            implicitHeight: visRow.implicitHeight + Tokens.padding.small * 1.5
                            radius: Tokens.rounding.full
                            color: visChip.shown ? Qt.alpha(Colours.palette.m3tertiaryContainer, 0.85) : Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.45)

                            StateLayer {
                                radius: visChip.radius
                                color: visChip.shown ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                                onClicked: {
                                    const snapBefore = root.captureSnapshot();
                                    root.resizeKeyMode = false;
                                    GlobalConfig.lock[visChip.modelData.key] = !GlobalConfig.lock[visChip.modelData.key];
                                    root.recordUndo(snapBefore);
                                    editorRoot.forceActiveFocus();
                                }
                            }

                            RowLayout {
                                id: visRow

                                anchors.centerIn: parent
                                spacing: 4

                                MaterialIcon {
                                    text: visChip.modelData.icon
                                    color: visChip.shown ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3outline
                                    fontStyle: Tokens.font.icon.small
                                }

                                StyledText {
                                    text: visChip.modelData.label
                                    color: visChip.shown ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                }
                            }
                        }
                    }
                }

                // Profile avatar shape picker toggle
                StyledRect {
                    visible: Config.lock.showProfile && !Config.lock.useLegacyLayout
                    implicitWidth: shapeBtnRow.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: shapeBtnRow.implicitHeight + Tokens.padding.small * 1.5
                    radius: Tokens.rounding.full
                    color: root.shapePickerOpen ? Colours.palette.m3primaryContainer : Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.7)

                    StateLayer {
                        radius: parent.radius
                        color: root.shapePickerOpen ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        onClicked: {
                            root.resizeKeyMode = false;
                            root.shapePickerOpen = !root.shapePickerOpen;
                            editorRoot.forceActiveFocus();
                        }
                    }

                    RowLayout {
                        id: shapeBtnRow

                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            text: "shapes"
                            color: root.shapePickerOpen ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            text: qsTr("Avatar shape")
                            color: root.shapePickerOpen ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                    }
                }

                // Selected widget scale stepper (1% steps + hover/resize-active arrow keys)
                StyledRect {
                    id: sizeSection

                    visible: root.selectedWidgetId.length > 0 && root.layoutMap[root.selectedWidgetId] !== undefined
                    implicitWidth: sizeRow.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: sizeRow.implicitHeight + 4
                    radius: Tokens.rounding.full
                    color: root.arrowResizes ? Qt.alpha(Colours.palette.m3primaryContainer, 0.45) : "transparent"
                    border.width: root.arrowResizes ? 1 : 0
                    border.color: Qt.alpha(Colours.palette.m3primary, 0.65)

                    HoverHandler {
                        id: sizeBarHover
                    }

                    RowLayout {
                        id: sizeRow

                        anchors.centerIn: parent
                        spacing: 4

                        IconButton {
                            type: IconButton.Tonal
                            icon: "remove"
                            isRound: true
                            disabled: {
                                const meta = root.layoutMap[root.selectedWidgetId];
                                const obj = root.layoutObjFor(root.selectedWidgetId);
                                return !meta || !obj || obj.scale <= meta.min;
                            }
                            onClicked: {
                                const obj = root.layoutObjFor(root.selectedWidgetId);
                                if (obj) {
                                    const snapBefore = root.captureSnapshot();
                                    root.setWidgetScale(root.selectedWidgetId, obj.scale - 0.01);
                                    root.recordUndo(snapBefore);
                                }
                                editorRoot.forceActiveFocus();
                            }
                        }

                        StyledText {
                            readonly property var obj: root.layoutObjFor(root.selectedWidgetId)
                            text: obj ? `${Math.round(obj.scale * 100)}%` : "100%"
                            color: Colours.palette.m3primary
                            font: Tokens.font.mono.builders.small.build()
                        }

                        IconButton {
                            type: IconButton.Tonal
                            icon: "add"
                            isRound: true
                            disabled: {
                                const meta = root.layoutMap[root.selectedWidgetId];
                                const obj = root.layoutObjFor(root.selectedWidgetId);
                                return !meta || !obj || obj.scale >= meta.max;
                            }
                            onClicked: {
                                const obj = root.layoutObjFor(root.selectedWidgetId);
                                if (obj) {
                                    const snapBefore = root.captureSnapshot();
                                    root.setWidgetScale(root.selectedWidgetId, obj.scale + 0.01);
                                    root.recordUndo(snapBefore);
                                }
                                editorRoot.forceActiveFocus();
                            }
                        }
                    }
                }

                StyledRect {
                    implicitWidth: 1
                    implicitHeight: 22
                    color: Qt.alpha(Colours.palette.m3outlineVariant, 0.45)
                }

                IconButton {
                    type: IconButton.Tonal
                    icon: "undo"
                    isRound: true
                    disabled: root.undoStack.length === 0
                    onClicked: {
                        root.resizeKeyMode = false;
                        root.undo();
                        editorRoot.forceActiveFocus();
                    }
                }

                IconTextButton {
                    icon: "restart_alt"
                    text: qsTr("Reset")
                    type: IconTextButton.Tonal
                    onClicked: {
                        root.resizeKeyMode = false;
                        root.resetAllLayouts();
                        editorRoot.forceActiveFocus();
                    }
                }

                IconTextButton {
                    icon: "check"
                    text: qsTr("Done")
                    onClicked: ShellState.lockEditorOpen = false
                }
            }
        }

        // Floating Avatar Shape selector popover below toolbar
        StyledRect {
            id: shapeBar

            z: 199
            visible: root.shapePickerOpen && Config.lock.showProfile && !Config.lock.useLegacyLayout
            anchors.top: toolbar.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: Tokens.spacing.small
            implicitWidth: Math.min(parent.width - Tokens.padding.large * 2, shapeLayout.implicitWidth + Tokens.padding.large * 2)
            implicitHeight: shapeLayout.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.extraLarge
            color: Qt.alpha(Colours.tPalette.m3surfaceContainer, 0.94)
            antialiasing: true

            GlassRim {
                z: 10
                radius: shapeBar.radius
                deepBevel: true
            }

            ColumnLayout {
                id: shapeLayout

                anchors.centerIn: parent
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    StyledText {
                        text: Config.lock.randomProfileShape
                            ? qsTr("Profile shape (locked — Random on lock is enabled)")
                            : qsTr("Select profile picture shape")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledRect {
                        implicitWidth: rndRow.implicitWidth + Tokens.padding.medium * 2
                        implicitHeight: rndRow.implicitHeight + Tokens.padding.extraSmall * 2
                        radius: Tokens.rounding.full
                        color: Config.lock.randomProfileShape ? Colours.palette.m3secondaryContainer : Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.7)

                        StateLayer {
                            radius: parent.radius
                            color: Config.lock.randomProfileShape ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                            onClicked: {
                                const snapBefore = root.captureSnapshot();
                                GlobalConfig.lock.randomProfileShape = !GlobalConfig.lock.randomProfileShape;
                                root.recordUndo(snapBefore);
                                editorRoot.forceActiveFocus();
                            }
                        }

                        RowLayout {
                            id: rndRow

                            anchors.centerIn: parent
                            spacing: 4

                            MaterialIcon {
                                text: "shuffle"
                                color: Config.lock.randomProfileShape ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                text: qsTr("Random on lock")
                                color: Config.lock.randomProfileShape ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                            }
                        }
                    }
                }

                GridLayout {
                    id: shapeGrid

                    columns: 8
                    columnSpacing: Tokens.spacing.extraSmall
                    rowSpacing: Tokens.spacing.extraSmall

                    Repeater {
                        model: root.profileShapeList

                        StyledRect {
                            id: shapeOption

                            required property var modelData
                            readonly property bool selected: (Config.lock.profileShape || "ClamShell") === modelData.id
                            readonly property bool lockedByRandom: Config.lock.randomProfileShape

                            Layout.preferredWidth: 64
                            Layout.preferredHeight: 54
                            radius: Tokens.rounding.medium
                            opacity: lockedByRandom ? 0.38 : 1.0
                            color: selected && !lockedByRandom
                                ? Colours.palette.m3primaryContainer
                                : Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.55)

                            StateLayer {
                                radius: shapeOption.radius
                                disabled: shapeOption.lockedByRandom
                                color: shapeOption.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                onClicked: {
                                    const snapBefore = root.captureSnapshot();
                                    GlobalConfig.lock.profileShape = shapeOption.modelData.id;
                                    root.recordUndo(snapBefore);
                                    editorRoot.forceActiveFocus();
                                }
                            }

                            ColumnLayout {
                                id: optCol

                                anchors.centerIn: parent
                                width: parent.width - Tokens.padding.extraSmall * 2
                                spacing: 2

                                MaterialShape {
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitSize: 26
                                    shape: shapeOption.modelData.shape
                                    color: shapeOption.selected && !shapeOption.lockedByRandom
                                        ? Colours.palette.m3primary
                                        : Colours.palette.m3secondary
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: shapeOption.modelData.label
                                    color: shapeOption.selected && !shapeOption.lockedByRandom
                                        ? Colours.palette.m3onPrimaryContainer
                                        : Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.small
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
