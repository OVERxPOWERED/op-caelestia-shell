pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services
import qs.utils
import ".."

Item {
    id: root

    required property HyprlandMonitor monitor
    property bool expanded: false
    property real expandProgress: expanded ? 1.0 : 0.0
    readonly property bool verticalExpand: OverviewState.isVerticalExpand
    readonly property bool horizontalExpanded: expanded && !verticalExpand
    readonly property bool verticalExpanded: expanded && verticalExpand

    readonly property var workspaces: OverviewState.getNormalWorkspaces(monitor)
    readonly property int maxVisibleRows: 5
    readonly property int visibleRowCount: Math.max(1, Math.min(maxVisibleRows, workspaces.length))
    readonly property real screenRatio: (monitor && monitor.width > 0 && monitor.height > 0) ? (monitor.height / monitor.width) : (9 / 16)

    // Large, preview-first workspace cards without label/count clutter
    readonly property real compactPreviewWidth: 276
    readonly property real compactPreviewHeight: Math.round(compactPreviewWidth * screenRatio)
    readonly property real compactStripWidth: 32
    readonly property real compactWidth: compactPreviewWidth + compactStripWidth + 12
    readonly property real compactHeight: compactPreviewHeight + 8
    readonly property real compactSpacing: Tokens.spacing.small
    readonly property real newBtnCompactHeight: 40

    readonly property real rowCardWidth: 360
    readonly property real rowCardHeight: Math.round(rowCardWidth * screenRatio)
    readonly property real rowHeaderHeight: 28
    readonly property real rowCardTotalHeight: rowCardHeight + rowHeaderHeight
    readonly property real rowSpacing: Tokens.spacing.medium

    readonly property real totalVerticalListHeight: workspaces.length * compactHeight + Math.max(0, workspaces.length - 1) * compactSpacing
    readonly property real compactViewportHeight: visibleRowCount * compactHeight + Math.max(0, visibleRowCount - 1) * compactSpacing
    readonly property real preferredVerticalHeight: compactViewportHeight + compactSpacing + newBtnCompactHeight

    readonly property real preferredExpandedWidth: (workspaces.length + 1) * rowCardWidth + workspaces.length * rowSpacing
    readonly property real preferredExpandedHeight: rowCardTotalHeight
    readonly property real preferredVerticalExpandedWidth: rowCardWidth
    readonly property real totalVerticalExpandedHeight: workspaces.length * rowCardTotalHeight + workspaces.length * rowSpacing + rowCardHeight
    readonly property real preferredVerticalExpandedHeight: totalVerticalExpandedHeight

    // Edge auto-scroll during window OR workspace drag
    readonly property real edgeZone: 72
    readonly property real maxContentX: Math.max(0, flickable.contentWidth - flickable.width)
    readonly property real maxContentY: Math.max(0, flickable.contentHeight - flickable.height)
    readonly property point cursorInFlickable: (OverviewState.isDragging && root.visible)
        ? flickable.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY)
        : Qt.point(-1, -1)

    readonly property real leftScrollFactor: {
        if (!root.horizontalExpanded || !OverviewState.isDragging || cursorInFlickable.x < 0 || cursorInFlickable.x > edgeZone || flickable.contentX <= 0)
            return 0;
        return Math.max(0, Math.min(1, (edgeZone - cursorInFlickable.x) / edgeZone));
    }
    readonly property real rightScrollFactor: {
        if (!root.horizontalExpanded || !OverviewState.isDragging || cursorInFlickable.x < (flickable.width - edgeZone) || cursorInFlickable.x > flickable.width || flickable.contentX >= maxContentX)
            return 0;
        return Math.max(0, Math.min(1, (cursorInFlickable.x - (flickable.width - edgeZone)) / edgeZone));
    }
    readonly property real topScrollFactor: {
        if (root.horizontalExpanded || !OverviewState.isDragging || cursorInFlickable.y < 0 || cursorInFlickable.y > edgeZone || flickable.contentY <= 0)
            return 0;
        return Math.max(0, Math.min(1, (edgeZone - cursorInFlickable.y) / edgeZone));
    }
    readonly property real bottomScrollFactor: {
        if (root.horizontalExpanded || !OverviewState.isDragging || cursorInFlickable.y < (flickable.height - edgeZone) || cursorInFlickable.y > flickable.height || flickable.contentY >= maxContentY)
            return 0;
        return Math.max(0, Math.min(1, (cursorInFlickable.y - (flickable.height - edgeZone)) / edgeZone));
    }
    readonly property bool isEdgeScrolling: leftScrollFactor > 0 || rightScrollFactor > 0 || topScrollFactor > 0 || bottomScrollFactor > 0

    signal closeRequested

    function ensureFocusedVisible(): void {
        if (flickable.width <= 0 || flickable.height <= 0)
            return;

        const focusedId = Hypr.focusedWorkspace?.id;
        const idx = root.workspaces.findIndex(w => w && w.id === focusedId);

        if (root.horizontalExpanded) {
            flickable.contentY = 0;
            if (root.preferredExpandedWidth <= flickable.width) {
                flickable.contentX = 0;
                return;
            }
            if (idx >= 0) {
                const cardCenter = idx * (root.rowCardWidth + root.rowSpacing) + root.rowCardWidth / 2;
                flickable.contentX = Math.max(0, Math.min(root.maxContentX, cardCenter - flickable.width / 2));
            }
        } else {
            flickable.contentX = 0;
            const totalH = root.verticalExpanded ? root.totalVerticalExpandedHeight : root.totalVerticalListHeight;
            if (totalH <= flickable.height) {
                flickable.contentY = 0;
                return;
            }
            if (idx >= 0) {
                const itemStep = root.verticalExpanded ? (root.rowCardTotalHeight + root.rowSpacing) : (root.compactHeight + root.compactSpacing);
                const itemHeight = root.verticalExpanded ? root.rowCardTotalHeight : root.compactHeight;
                const itemTop = idx * itemStep;
                const itemBottom = itemTop + itemHeight;
                if (itemTop < flickable.contentY)
                    flickable.contentY = itemTop;
                else if (itemBottom > flickable.contentY + flickable.height)
                    flickable.contentY = Math.min(root.maxContentY, itemBottom - flickable.height);
            }
        }
    }

    function updateDragSlot(): void {
        if (!OverviewState.draggingWorkspace || root.workspaces.length === 0)
            return;

        let slot = OverviewState.dragOriginIndex;
        if (root.horizontalExpanded) {
            const posInContainerX = container.mapFromItem(null, OverviewState.dragGlobalX, 0).x;
            const stepX = root.rowCardWidth + root.rowSpacing;
            slot = Math.floor((posInContainerX + root.rowSpacing / 2) / stepX);
        } else if (root.verticalExpanded) {
            const posInContainerY = container.mapFromItem(null, 0, OverviewState.dragGlobalY).y;
            const stepY = root.rowCardTotalHeight + root.rowSpacing;
            slot = Math.floor((posInContainerY + root.rowSpacing / 2) / stepY);
        } else {
            const posInContainerY = container.mapFromItem(null, 0, OverviewState.dragGlobalY).y;
            const stepY = root.compactHeight + root.compactSpacing;
            slot = Math.floor((posInContainerY + root.compactSpacing / 2) / stepY);
        }

        slot = Math.max(0, Math.min(root.workspaces.length - 1, slot));
        if (slot !== OverviewState.dragTargetIndex)
            OverviewState.dragTargetIndex = slot;
    }

    implicitWidth: expanded ? (verticalExpand ? preferredVerticalExpandedWidth : preferredExpandedWidth) : compactWidth
    implicitHeight: expanded ? (verticalExpand ? preferredVerticalExpandedHeight : preferredExpandedHeight) : preferredVerticalHeight

    onExpandedChanged: Qt.callLater(ensureFocusedVisible)
    onVerticalExpandChanged: Qt.callLater(ensureFocusedVisible)
    onWidthChanged: Qt.callLater(ensureFocusedVisible)
    onHeightChanged: Qt.callLater(ensureFocusedVisible)
    onWorkspacesChanged: Qt.callLater(ensureFocusedVisible)

    Behavior on expandProgress {
        Anim {}
    }

    Timer {
        id: edgeScrollTimer

        interval: 16
        running: root.isEdgeScrolling
        repeat: true
        onTriggered: {
            if (root.leftScrollFactor > 0) {
                const speed = 780 * Math.pow(root.leftScrollFactor, 1.4);
                flickable.contentX = Math.max(0, flickable.contentX - speed * 0.016);
            } else if (root.rightScrollFactor > 0) {
                const speed = 780 * Math.pow(root.rightScrollFactor, 1.4);
                flickable.contentX = Math.min(root.maxContentX, flickable.contentX + speed * 0.016);
            }
            if (root.topScrollFactor > 0) {
                const speedY = 620 * Math.pow(root.topScrollFactor, 1.3);
                flickable.contentY = Math.max(0, flickable.contentY - speedY * 0.016);
            } else if (root.bottomScrollFactor > 0) {
                const speedY = 620 * Math.pow(root.bottomScrollFactor, 1.3);
                flickable.contentY = Math.min(root.maxContentY, flickable.contentY + speedY * 0.016);
            }
            OverviewState.scrollRevision++;
            root.updateDragSlot();
        }
    }

    Connections {
        function onFocusedWorkspaceChanged(): void {
            root.ensureFocusedVisible();
        }

        target: Hypr
    }

    Connections {
        function onDragGlobalXChanged(): void {
            root.updateDragSlot();
        }

        function onDragGlobalYChanged(): void {
            root.updateDragSlot();
        }

        target: OverviewState
    }

    StyledFlickable {
        id: flickable

        readonly property bool needsVerticalFade: !root.horizontalExpanded && contentHeight > height + 2
        readonly property bool needsHorizontalFade: root.horizontalExpanded && contentWidth > width + 2
        readonly property real fadeAmount: {
            if (root.horizontalExpanded)
                return width > 0 ? Math.min(0.2, 32 / width) : 0.1;
            return height > 0 ? Math.min(0.18, 32 / height) : 0.1;
        }

        property real startFadeOpacity: {
            if (root.horizontalExpanded)
                return (needsHorizontalFade && visibleArea.xPosition > 0.005) ? 0 : 1;
            return (needsVerticalFade && visibleArea.yPosition > 0.005) ? 0 : 1;
        }
        property real endFadeOpacity: {
            if (root.horizontalExpanded)
                return (needsHorizontalFade && visibleArea.xPosition + visibleArea.widthRatio < 0.995) ? 0 : 1;
            return (needsVerticalFade && visibleArea.yPosition + visibleArea.heightRatio < 0.995) ? 0 : 1;
        }

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: root.expanded ? parent.bottom : newWsFooter.top
        anchors.bottomMargin: root.expanded ? 0 : root.compactSpacing

        contentWidth: root.horizontalExpanded ? Math.max(width, root.preferredExpandedWidth) : width
        contentHeight: root.horizontalExpanded
            ? height
            : Math.max(height, root.verticalExpanded ? root.totalVerticalExpandedHeight : root.totalVerticalListHeight)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !OverviewState.isDragging

        layer.enabled: needsVerticalFade || needsHorizontalFade
        layer.effect: Mask {
            maskSource: fadeMask

            Rectangle {
                id: fadeMask

                anchors.fill: parent
                visible: false
                layer.enabled: true

                gradient: Gradient {
                    orientation: root.horizontalExpanded ? Gradient.Horizontal : Gradient.Vertical

                    GradientStop {
                        position: 0
                        color: Qt.rgba(0, 0, 0, flickable.startFadeOpacity)
                    }
                    GradientStop {
                        position: flickable.fadeAmount
                        color: Qt.rgba(0, 0, 0, 1)
                    }
                    GradientStop {
                        position: 1 - flickable.fadeAmount
                        color: Qt.rgba(0, 0, 0, 1)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.rgba(0, 0, 0, flickable.endFadeOpacity)
                    }
                }
            }
        }

        Behavior on startFadeOpacity {
            Anim {
                type: Anim.SlowEffects
            }
        }

        Behavior on endFadeOpacity {
            Anim {
                type: Anim.SlowEffects
            }
        }

        // Horizontal wheel only in horizontal expanded mode (vertical modes use StyledFlickable's smooth native wheel scrolling)
        WheelHandler {
            enabled: root.horizontalExpanded
            target: flickable
            property: "contentX"
            rotationScale: -1.5
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        Item {
            id: container

            width: flickable.contentWidth
            height: flickable.contentHeight

            Repeater {
                model: ScriptModel {
                    values: root.workspaces
                }

                Item {
                    id: wsItem

                    required property HyprlandWorkspace modelData
                    required property int index

                    readonly property int visualIndex: OverviewState.getVisualIndex(
                        index,
                        OverviewState.dragOriginIndex,
                        OverviewState.dragTargetIndex,
                        OverviewState.draggingWorkspace !== null
                    )
                    readonly property bool isFocused: Hypr.focusedWorkspace?.id === modelData?.id
                    readonly property var toplevels: OverviewState.getToplevelsForWorkspace(modelData?.id ?? 0)
                    readonly property string label: qsTr("Ws %1").arg(modelData?.id ?? "")
                    readonly property bool isDropTarget: {
                        if (!OverviewState.isDragging || !OverviewState.draggingWindow || !modelData)
                            return false;
                        void OverviewState.scrollRevision;
                        const pos = wsItem.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
                        return pos.x >= 0 && pos.x <= wsItem.width && pos.y >= 0 && pos.y <= wsItem.height;
                    }

                    onIsDropTargetChanged: {
                        const wsId = modelData?.id;
                        if (wsId === undefined || wsId === null)
                            return;
                        if (isDropTarget) {
                            OverviewState.dropTargetWsId = wsId;
                        } else if (OverviewState.dropTargetWsId === wsId) {
                            OverviewState.dropTargetWsId = -1;
                        }
                    }

                    opacity: (OverviewState.draggingWorkspace === modelData) ? 0.35 : 1.0
                    x: root.horizontalExpanded ? visualIndex * (root.rowCardWidth + root.rowSpacing) : 0
                    y: root.horizontalExpanded
                        ? 0
                        : visualIndex * (root.verticalExpanded ? (root.rowCardTotalHeight + root.rowSpacing) : (root.compactHeight + root.compactSpacing))
                    width: root.expanded ? root.rowCardWidth : root.compactWidth
                    height: root.expanded ? root.rowCardTotalHeight : root.compactHeight

                    Behavior on x { Anim {} }
                    Behavior on y { Anim {} }
                    Behavior on width { Anim {} }
                    Behavior on height { Anim {} }
                    Behavior on opacity { Anim {} }

                    // Compact vertical card surface (matches Utilities cards: m3surfaceContainer + GlassRim)
                    StyledRect {
                        id: compactBg

                        anchors.fill: parent
                        radius: Tokens.rounding.large
                        color: {
                            if (wsItem.isDropTarget)
                                return Colours.palette.m3primaryContainer;
                            if (wsItem.isFocused)
                                return Colours.palette.m3secondaryContainer;
                            return Colours.tPalette.m3surfaceContainer;
                        }
                        opacity: 1.0 - root.expandProgress
                        visible: opacity > 0.01
                        antialiasing: true

                        GlassRim {
                            z: 10
                            radius: compactBg.radius
                        }

                        StateLayer {
                            anchors.fill: parent
                            radius: compactBg.radius
                            color: wsItem.isFocused ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                        }
                    }

                    // Minimal Expanded Card Header (only workspace badge + drag grip)
                    Item {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: root.rowHeaderHeight - 4
                        opacity: Math.max(0, (root.expandProgress - 0.35) / 0.65)
                        visible: opacity > 0.01

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 4
                            anchors.rightMargin: 4
                            spacing: Tokens.spacing.extraSmall

                            StyledRect {
                                implicitWidth: 20
                                implicitHeight: 20
                                radius: Tokens.rounding.full
                                color: wsItem.isFocused ? Colours.palette.m3secondary : Colours.palette.m3secondaryContainer

                                StyledText {
                                    anchors.centerIn: parent
                                    text: wsItem.modelData?.id ?? ""
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: wsItem.isFocused ? Colours.palette.m3onSecondary : Colours.palette.m3onSecondaryContainer
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            // Dedicated workspace reorder grip (left-drag to reorder)
                            Item {
                                implicitWidth: 20
                                implicitHeight: 20

                                MaterialIcon {
                                    anchors.centerIn: parent
                                    text: "drag_indicator"
                                    fontStyle: Tokens.font.icon.small
                                    color: expandedGripHover.hovered ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                }

                                MouseArea {
                                    property bool isDraggingWs: false
                                    property point pressPos

                                    anchors.fill: parent
                                    preventStealing: true
                                    cursorShape: Qt.OpenHandCursor
                                    onPressed: mouse => {
                                        pressPos = Qt.point(mouse.x, mouse.y);
                                        isDraggingWs = false;
                                    }
                                    onPositionChanged: mouse => {
                                        if (!pressed)
                                            return;
                                        const dx = mouse.x - pressPos.x;
                                        const dy = mouse.y - pressPos.y;
                                        if (!isDraggingWs && (dx * dx + dy * dy > 25)) {
                                            isDraggingWs = true;
                                            const g = mapToItem(null, mouse.x, mouse.y);
                                            OverviewState.startWorkspaceDrag(wsItem.modelData, wsItem.label, g.x, g.y, wsItem.index, root.workspaces);
                                        }
                                        if (isDraggingWs) {
                                            const g = mapToItem(null, mouse.x, mouse.y);
                                            OverviewState.updateDrag(g.x, g.y);
                                        }
                                    }
                                    onReleased: {
                                        if (isDraggingWs) {
                                            isDraggingWs = false;
                                            OverviewState.finishDrag();
                                        }
                                    }
                                    onCanceled: {
                                        if (isDraggingWs) {
                                            isDraggingWs = false;
                                            OverviewState.cancelDrag();
                                        }
                                    }
                                }

                                HoverHandler {
                                    id: expandedGripHover
                                }
                            }
                        }
                    }

                    // Large 16:9 Live Workspace Preview (morphs seamlessly from 276x155 -> 360x202 card!)
                    Item {
                        id: previewBox

                        x: root.expanded ? 0 : 4
                        y: root.expanded ? root.rowHeaderHeight : (wsItem.height - height) / 2
                        width: root.expanded ? root.rowCardWidth : root.compactPreviewWidth
                        height: root.expanded ? root.rowCardHeight : root.compactPreviewHeight
                        z: 1

                        Behavior on x { Anim {} }
                        Behavior on y { Anim {} }
                        Behavior on width { Anim {} }
                        Behavior on height { Anim {} }

                        StyledClippingRect {
                            id: previewClip

                            anchors.fill: parent
                            radius: root.expanded ? Tokens.rounding.large : Tokens.rounding.medium
                            color: Colours.tPalette.m3surfaceContainer

                            CachingImage {
                                anchors.fill: parent
                                path: Wallpapers.currentPoster
                                sourceSize: Qt.size(root.rowCardWidth * 2, root.rowCardHeight * 2)
                            }

                            Item {
                                id: innerViewport

                                anchors.fill: parent
                                anchors.margins: 2
                                z: 2

                                Repeater {
                                    model: ScriptModel {
                                        values: wsItem.toplevels
                                    }

                                    MiniWindow {
                                        monitor: root.monitor
                                        cardWidth: innerViewport.width
                                        cardHeight: innerViewport.height
                                        isFocusedWorkspace: wsItem.isFocused
                                        isAnimating: root.expandProgress > 0.01 && root.expandProgress < 0.99
                                        onWindowActivated: root.closeRequested()
                                    }
                                }
                            }

                            StyledRect {
                                anchors.fill: parent
                                z: 5
                                radius: previewClip.radius
                                color: Qt.alpha(Colours.palette.m3primaryContainer, 0.55)
                                opacity: root.expanded && wsItem.isDropTarget ? 1 : 0
                                visible: opacity > 0

                                Behavior on opacity { Anim {} }
                            }
                        }

                        GlassRim {
                            z: 10
                            radius: root.expanded ? Tokens.rounding.large : Tokens.rounding.medium
                        }

                        Rectangle {
                            anchors.fill: parent
                            z: 11
                            color: "transparent"
                            radius: root.expanded ? Tokens.rounding.large : Tokens.rounding.medium
                            border.width: root.expanded && (wsItem.isFocused || wsItem.isDropTarget) ? 2 : 0
                            border.color: Colours.palette.m3primary
                            antialiasing: true
                        }
                    }

                    // Slim Compact Right Strip (only workspace number pill + drag grip)
                    ColumnLayout {
                        id: compactStrip

                        anchors.left: previewBox.right
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: Tokens.padding.small
                        anchors.bottomMargin: Tokens.padding.small
                        spacing: Tokens.spacing.small
                        z: 5
                        opacity: Math.max(0, 1.0 - root.expandProgress * 2.2)
                        visible: opacity > 0.01

                        StyledRect {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 22
                            implicitHeight: 22
                            radius: Tokens.rounding.full
                            color: wsItem.isFocused ? Colours.palette.m3secondary : Colours.palette.m3secondaryContainer

                            StyledText {
                                anchors.centerIn: parent
                                text: wsItem.modelData?.id ?? ""
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: wsItem.isFocused ? Colours.palette.m3onSecondary : Colours.palette.m3onSecondaryContainer
                            }
                        }

                        Item {
                            Layout.fillHeight: true
                            Layout.fillWidth: true

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: "drag_indicator"
                                fontStyle: Tokens.font.icon.small
                                color: compactGripHover.hovered
                                    ? Colours.palette.m3primary
                                    : (wsItem.isFocused ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant)
                            }

                            MouseArea {
                                property bool isDraggingWs: false
                                property point pressPos

                                anchors.fill: parent
                                preventStealing: true
                                cursorShape: Qt.OpenHandCursor
                                onPressed: mouse => {
                                    pressPos = Qt.point(mouse.x, mouse.y);
                                    isDraggingWs = false;
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed)
                                        return;
                                    const dx = mouse.x - pressPos.x;
                                    const dy = mouse.y - pressPos.y;
                                    if (!isDraggingWs && (dx * dx + dy * dy > 25)) {
                                        isDraggingWs = true;
                                        const g = mapToItem(null, mouse.x, mouse.y);
                                        OverviewState.startWorkspaceDrag(wsItem.modelData, wsItem.label, g.x, g.y, wsItem.index, root.workspaces);
                                    }
                                    if (isDraggingWs) {
                                        const g = mapToItem(null, mouse.x, mouse.y);
                                        OverviewState.updateDrag(g.x, g.y);
                                    }
                                }
                                onReleased: {
                                    if (isDraggingWs) {
                                        isDraggingWs = false;
                                        OverviewState.finishDrag();
                                    }
                                }
                                onCanceled: {
                                    if (isDraggingWs) {
                                        isDraggingWs = false;
                                        OverviewState.cancelDrag();
                                    }
                                }
                            }

                            HoverHandler {
                                id: compactGripHover
                            }
                        }
                    }

                    // Card click, strict horizontal drag-to-expand, and right-drag workspace reorder
                    MouseArea {
                        id: cardMouseArea

                        property bool isDraggingWs: false
                        property bool didDragExpand: false
                        property bool expandLockedOut: false
                        property point rightPressPos
                        property point leftPressGlobalPos

                        anchors.fill: parent
                        z: 0
                        preventStealing: isDraggingWs || didDragExpand
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor

                        onPressed: mouse => {
                            if (mouse.button === Qt.LeftButton) {
                                leftPressGlobalPos = mapToItem(null, mouse.x, mouse.y);
                                didDragExpand = false;
                                expandLockedOut = false;
                            } else if (mouse.button === Qt.RightButton) {
                                rightPressPos = Qt.point(mouse.x, mouse.y);
                                isDraggingWs = false;
                            }
                        }

                        onPositionChanged: mouse => {
                            if (pressed && (mouse.buttons & Qt.LeftButton) && !OverviewState.isDragging) {
                                if (expandLockedOut || didDragExpand)
                                    return;
                                const g = mapToItem(null, mouse.x, mouse.y);
                                const dx = g.x - leftPressGlobalPos.x;
                                const dy = g.y - leftPressGlobalPos.y;
                                if (Math.abs(dy) > 20 && Math.abs(dy) >= Math.abs(dx)) {
                                    expandLockedOut = true;
                                    return;
                                }
                                if (Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(dy) * 1.8) {
                                    didDragExpand = true;
                                    if (dx > 0 && !OverviewState.expanded && OverviewState.openMode !== 1)
                                        OverviewState.expanded = true;
                                    else if (dx < 0 && OverviewState.expanded && OverviewState.openMode !== 2)
                                        OverviewState.expanded = false;
                                }
                            } else if (pressed && (mouse.buttons & Qt.RightButton)) {
                                const dx = mouse.x - rightPressPos.x;
                                const dy = mouse.y - rightPressPos.y;
                                if (!isDraggingWs && (dx * dx + dy * dy > 64)) {
                                    isDraggingWs = true;
                                    const globalPos = cardMouseArea.mapToItem(null, mouse.x, mouse.y);
                                    OverviewState.startWorkspaceDrag(
                                        wsItem.modelData,
                                        wsItem.label,
                                        globalPos.x,
                                        globalPos.y,
                                        wsItem.index,
                                        root.workspaces
                                    );
                                }
                                if (isDraggingWs) {
                                    const globalPos = cardMouseArea.mapToItem(null, mouse.x, mouse.y);
                                    OverviewState.updateDrag(globalPos.x, globalPos.y);
                                }
                            }
                        }

                        onReleased: {
                            if (isDraggingWs) {
                                isDraggingWs = false;
                                OverviewState.finishDrag();
                            }
                        }

                        onCanceled: {
                            didDragExpand = false;
                            expandLockedOut = false;
                            if (isDraggingWs) {
                                isDraggingWs = false;
                                OverviewState.cancelDrag();
                            }
                        }

                        onClicked: mouse => {
                            if (mouse.button === Qt.LeftButton) {
                                if (didDragExpand) {
                                    didDragExpand = false;
                                    return;
                                }
                                if (wsItem.modelData)
                                    OverviewState.focusWorkspace(wsItem.modelData.id, () => root.closeRequested());
                            }
                        }
                    }
                }
            }

            // "+" New Workspace Card at the end of the row/column (expanded mode)
            StyledRect {
                id: newWsExpandedCard

                readonly property bool isDropTarget: {
                    if (!root.expanded || !OverviewState.isDragging || !OverviewState.draggingWindow)
                        return false;
                    const pos = newWsExpandedCard.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
                    return pos.x >= 0 && pos.x <= width && pos.y >= 0 && pos.y <= height;
                }

                visible: root.expanded
                x: root.verticalExpanded ? 0 : root.workspaces.length * (root.rowCardWidth + root.rowSpacing)
                y: root.verticalExpanded
                    ? root.workspaces.length * (root.rowCardTotalHeight + root.rowSpacing)
                    : root.rowHeaderHeight
                width: root.rowCardWidth
                height: root.rowCardHeight
                radius: Tokens.rounding.large
                color: isDropTarget ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainer
                antialiasing: true

                Behavior on color { CAnim {} }

                GlassRim {
                    z: 10
                    radius: newWsExpandedCard.radius
                }

                StateLayer {
                    anchors.fill: parent
                    radius: newWsExpandedCard.radius
                    onClicked: OverviewState.createNewWorkspace(() => root.closeRequested())
                }

                Row {
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "add"
                        fontStyle: Tokens.font.icon.medium
                        color: Colours.palette.m3primary
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: newWsExpandedCard.isDropTarget
                            ? qsTr("Drop → Ws %1").arg(OverviewState.nextAvailableWsId)
                            : qsTr("New (%1)").arg(OverviewState.nextAvailableWsId)
                        font: Tokens.font.body.medium
                        color: newWsExpandedCard.isDropTarget ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                    }
                }
            }
        }
    }

    // Pinned "+" New Workspace footer in compact vertical mode (always reachable without scrolling)
    StyledRect {
        id: newWsFooter

        readonly property bool isDropTarget: {
            if (root.expanded || !OverviewState.isDragging || !OverviewState.draggingWindow)
                return false;
            const pos = newWsFooter.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
            return pos.x >= 0 && pos.x <= width && pos.y >= 0 && pos.y <= height;
        }

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.newBtnCompactHeight
        visible: !root.expanded
        radius: Tokens.rounding.large
        color: isDropTarget ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainer
        antialiasing: true

        Behavior on color { CAnim {} }

        GlassRim {
            z: 10
            radius: newWsFooter.radius
        }

        StateLayer {
            anchors.fill: parent
            radius: newWsFooter.radius
            onClicked: OverviewState.createNewWorkspace(() => root.closeRequested())
        }

        Row {
            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: "add"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3primary
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: newWsFooter.isDropTarget
                    ? qsTr("Drop → Ws %1").arg(OverviewState.nextAvailableWsId)
                    : qsTr("New (%1)").arg(OverviewState.nextAvailableWsId)
                font: Tokens.font.body.small
                color: newWsFooter.isDropTarget ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
            }
        }
    }
}
