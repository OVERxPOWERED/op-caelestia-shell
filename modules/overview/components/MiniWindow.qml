pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import ".."

Item {
    id: root

    required property HyprlandToplevel modelData
    required property HyprlandMonitor monitor
    required property real cardWidth
    required property real cardHeight
    property bool isHighlighted: false
    property bool isFocusedWorkspace: false
    property bool isAnimating: false

    readonly property bool isClosing: !!root.modelData?.address && !!OverviewState.closingAddresses[String(root.modelData.address)]
    readonly property var ipc: modelData?.lastIpcObject ?? ({})
    readonly property list<int> at: ipc.at ?? [0, 0]
    readonly property list<int> size: ipc.size ?? [100, 100]

    readonly property real monX: monitor?.x ?? 0
    readonly property real monY: monitor?.y ?? 0
    readonly property real monW: (monitor?.width && monitor.width > 0) ? monitor.width : 1920
    readonly property real monH: (monitor?.height && monitor.height > 0) ? monitor.height : 1080

    readonly property real targetX: Math.max(0, Math.min(cardWidth - 20, (at[0] - monX) / monW * cardWidth))
    readonly property real targetY: Math.max(0, Math.min(cardHeight - 20, (at[1] - monY) / monH * cardHeight))
    readonly property real targetW: Math.max(36, Math.min(cardWidth - targetX, size[0] / monW * cardWidth))
    readonly property real targetH: Math.max(28, Math.min(cardHeight - targetY, size[1] / monH * cardHeight))
    readonly property string appIconSource: Icons.getAppIcon(ipc.class || ipc.initialClass || "", "image-missing")
    readonly property string appDisplayName: {
        const cls = ipc.class || ipc.initialClass || "";
        return DesktopEntries.heuristicLookup(cls)?.name || modelData?.title || cls || qsTr("Window");
    }

    signal windowActivated

    x: targetX
    y: targetY
    width: targetW
    height: targetH

    Behavior on x {
        enabled: !root.isAnimating

        NumberAnimation {
            duration: 150
            easing.type: Easing.OutCubic
        }
    }

    Behavior on y {
        enabled: !root.isAnimating

        NumberAnimation {
            duration: 150
            easing.type: Easing.OutCubic
        }
    }

    Behavior on width {
        enabled: !root.isAnimating

        NumberAnimation {
            duration: 150
            easing.type: Easing.OutCubic
        }
    }

    Behavior on height {
        enabled: !root.isAnimating

        NumberAnimation {
            duration: 150
            easing.type: Easing.OutCubic
        }
    }

    StyledRect {
        id: bg

        anchors.fill: parent
        radius: Tokens.rounding.extraSmall

        color: Colours.palette.m3surfaceContainerHigh
        border.width: root.isHighlighted || hoverHandler.hovered ? 2 : 1
        border.color: root.isHighlighted || hoverHandler.hovered
            ? Colours.palette.m3primary
            : Colours.palette.m3outlineVariant

        opacity: root.isClosing ? 0.25 : ((OverviewState.draggingWindow === root.modelData) ? 0.35 : 1.0)

        Behavior on border.color { CAnim {} }
        Behavior on opacity { Anim {} }

        // Direct GPU-clipped container (no FBO offscreen layer so zoom stays native-res & 60fps)
        Item {
            anchors.fill: parent
            anchors.margins: 1
            clip: true

            // Fallback app card shown whenever Wayland screencopy has no frame yet
            Rectangle {
                anchors.fill: parent
                color: Colours.palette.m3surfaceContainerHigh
                visible: !screencopy.hasContent

                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    width: parent.width - 12

                    IconImage {
                        anchors.horizontalCenter: parent.horizontalCenter
                        asynchronous: true
                        source: root.appIconSource
                        implicitWidth: Math.max(20, Math.min(48, Math.min(root.width, root.height) * 0.32))
                        implicitHeight: implicitWidth
                    }

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.appDisplayName
                        font.pixelSize: Math.max(9, Math.min(12, root.height * 0.1))
                        font.weight: Font.Medium
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                        visible: root.width > 72 && root.height > 54
                    }
                }
            }

            ScreencopyView {
                id: screencopy

                property int retryCount: 0

                anchors.fill: parent
                captureSource: (root.visible && !root.isClosing) ? (root.modelData?.wayland ?? null) : null
                // Pause 60Hz capture during zoom transitions; keep focused/hovered live when settled
                live: root.visible && !root.isClosing && !root.isAnimating && (root.isFocusedWorkspace || hoverHandler.hovered)
                constraintSize.width: Math.max(1, Math.round(root.targetW * 2))
                constraintSize.height: Math.max(1, Math.round(root.targetH * 2))
                visible: captureSource !== null && hasContent

                onHasContentChanged: {
                    if (hasContent)
                        retryCount = 0;
                }
            }

            Timer {
                id: screencopyRetryTimer

                interval: 220
                repeat: true
                running: root.visible && !root.isClosing && screencopy.captureSource !== null && !screencopy.hasContent && screencopy.retryCount < 5
                onTriggered: {
                    if (root.isClosing || !screencopy.captureSource)
                        return;
                    screencopy.retryCount++;
                    screencopy.captureFrame();
                }
            }

            // Subtle floating window pill along top-left
            StyledRect {
                id: topPill

                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 4
                implicitWidth: Math.min(parent.width - (closeBtn.visible ? closeBtn.width + 12 : 8), pillRow.implicitWidth + 10)
                implicitHeight: Math.min(22, Math.max(16, root.height * 0.22))
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3surfaceContainerHighest, 0.88)
                opacity: hoverHandler.hovered ? 0.96 : 0.82
                visible: (screencopy.hasContent || root.height <= 54) && !root.isAnimating

                Behavior on opacity { Anim {} }

                Row {
                    id: pillRow

                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 5
                    spacing: 4
                    clip: true

                    IconImage {
                        id: icon

                        anchors.verticalCenter: parent.verticalCenter
                        asynchronous: true
                        source: root.appIconSource
                        implicitWidth: Math.min(13, topPill.height - 4)
                        implicitHeight: Math.min(13, topPill.height - 4)
                    }

                    StyledText {
                        id: titleText

                        anchors.verticalCenter: parent.verticalCenter
                        text: root.modelData?.title || root.ipc.class || qsTr("Window")
                        font.pixelSize: Math.max(9, Math.min(11, topPill.height * 0.56))
                        font.weight: Font.DemiBold
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, Math.max(0, topPill.width - icon.width - 14))
                        visible: root.width > 64
                    }
                }
            }
        }

        // Drag & click area for window interaction (z: 1)
        MouseArea {
            id: dragArea

            property bool isDraggingThis: false
            property point rightPressPos

            anchors.fill: parent
            z: 1
            hoverEnabled: true
            preventStealing: isDraggingThis
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor

            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    rightPressPos = Qt.point(mouse.x, mouse.y);
                    isDraggingThis = false;
                }
            }

            onPositionChanged: mouse => {
                if (pressed && (mouse.buttons & Qt.RightButton)) {
                    const dx = mouse.x - rightPressPos.x;
                    const dy = mouse.y - rightPressPos.y;
                    if (!isDraggingThis && (dx * dx + dy * dy > 64)) {
                        isDraggingThis = true;
                        const globalPos = dragArea.mapToItem(null, mouse.x, mouse.y);
                        OverviewState.startWindowDrag(
                            root.modelData,
                            root.modelData?.title || root.ipc.class || qsTr("Window"),
                            root.appIconSource,
                            globalPos.x,
                            globalPos.y
                        );
                    }
                    if (isDraggingThis) {
                        const globalPos = dragArea.mapToItem(null, mouse.x, mouse.y);
                        OverviewState.updateDrag(globalPos.x, globalPos.y);
                    }
                }
            }

            onReleased: mouse => {
                if (isDraggingThis) {
                    isDraggingThis = false;
                    OverviewState.finishDrag();
                }
            }

            onCanceled: {
                if (isDraggingThis) {
                    isDraggingThis = false;
                    OverviewState.cancelDrag();
                }
            }

            onClicked: mouse => {
                if (root.isClosing || !root.modelData)
                    return;
                if (mouse.button === Qt.LeftButton) {
                    OverviewState.focusWindow(root.modelData, () => root.windowActivated());
                } else if (mouse.button === Qt.MiddleButton) {
                    OverviewState.closeWindow(root.modelData);
                }
            }
        }

        // Close button (z: 20, explicitly higher than dragArea)
        IconButton {
            id: closeBtn

            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 3
            anchors.rightMargin: 3
            z: 20
            implicitWidth: 20
            implicitHeight: 20
            padding: 2
            font: Tokens.font.icon.small
            icon: "close"
            type: IconButton.Tonal
            visible: hoverHandler.hovered && !root.isClosing && root.width > 48 && root.height > 24 && !root.isAnimating
            onClicked: {
                if (!root.isClosing && root.modelData)
                    OverviewState.closeWindow(root.modelData);
            }
        }

        HoverHandler {
            id: hoverHandler
        }
    }
}
