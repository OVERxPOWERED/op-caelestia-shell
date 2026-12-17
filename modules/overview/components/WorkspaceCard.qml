pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.images
import qs.services
import qs.utils
import ".."

Item {
    id: root

    required property HyprlandWorkspace modelData
    required property HyprlandMonitor monitor
    required property int index
    property int cardIndex: index
    property bool hideWhileDragged: false
    property real baseWidth: 260
    property real customBaseHeight: -1
    property real baseHeight: customBaseHeight > 0 ? customBaseHeight : baseWidth * (9 / 16)
    property bool isAnimating: false

    readonly property bool isFocused: Hypr.focusedWorkspace?.id === modelData?.id
    readonly property bool isActiveOnMonitor: monitor?.activeWorkspace?.id === modelData?.id
    readonly property bool isSelected: OverviewState.selectedCardIndex === cardIndex
    readonly property var toplevels: OverviewState.getToplevelsForWorkspace(modelData?.id ?? 0)

    readonly property var activeToplevel: toplevels.find(t => `0x${t.address}` === modelData?.lastIpcObject?.lastwindow) ?? toplevels[0] ?? null
    readonly property string activeAppName: {
        const cls = activeToplevel?.lastIpcObject?.class ?? "";
        return DesktopEntries.heuristicLookup(cls)?.name || cls || activeToplevel?.title || "";
    }

    readonly property string label: {
        const raw = modelData?.name ?? "";
        const name = raw.startsWith("special:") ? raw.slice(8) : raw;
        if (name && name !== String(modelData?.id))
            return name;
        return activeAppName || qsTr("Empty");
    }

    readonly property bool isDropTarget: {
        if (!OverviewState.isDragging || !OverviewState.draggingWindow || !modelData)
            return false;
        void OverviewState.scrollRevision;
        const pos = root.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
        return pos.x >= 0 && pos.x <= root.width && pos.y >= 0 && pos.y <= root.height;
    }

    signal clicked
    signal windowActivated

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

    implicitWidth: baseWidth
    implicitHeight: baseHeight + 32
    opacity: (OverviewState.draggingWorkspace === root.modelData) ? (root.hideWhileDragged ? 0 : 0.35) : 1.0
    scale: (hoverHandler.hovered || isSelected || isDropTarget) ? 1.02 : 1.0

    Behavior on scale {
        NumberAnimation {
            duration: 140
            easing.type: Easing.OutCubic
        }
    }

    Behavior on opacity { Anim {} }

    MouseArea {
        id: cardMouseArea

        property bool isDraggingWs: false
        property point rightPressPos

        anchors.fill: parent
        z: 0
        preventStealing: isDraggingWs
        acceptedButtons: Qt.LeftButton | Qt.RightButton

        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) {
                rightPressPos = Qt.point(mouse.x, mouse.y);
                isDraggingWs = false;
            }
        }

        onPositionChanged: mouse => {
            if (pressed && (mouse.buttons & Qt.RightButton)) {
                const dx = mouse.x - rightPressPos.x;
                const dy = mouse.y - rightPressPos.y;
                if (!isDraggingWs && (dx * dx + dy * dy > 64)) {
                    isDraggingWs = true;
                    const globalPos = cardMouseArea.mapToItem(null, mouse.x, mouse.y);
                    OverviewState.startWorkspaceDrag(
                        root.modelData,
                        root.label,
                        globalPos.x,
                        globalPos.y,
                        root.cardIndex
                    );
                }
                if (isDraggingWs) {
                    const globalPos = cardMouseArea.mapToItem(null, mouse.x, mouse.y);
                    OverviewState.updateDrag(globalPos.x, globalPos.y);
                }
            }
        }

        onReleased: mouse => {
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

        onClicked: mouse => {
            if (mouse.button === Qt.LeftButton) {
                root.clicked();
            }
        }
    }

    // Compact Card Header
    Item {
        id: header

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 28

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            spacing: Tokens.spacing.extraSmall

            StyledRect {
                implicitWidth: 20
                implicitHeight: 20
                radius: Tokens.rounding.full
                color: root.isFocused ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHighest

                StyledText {
                    anchors.centerIn: parent
                    text: root.modelData?.id ?? ""
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: root.isFocused ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.label
                elide: Text.ElideRight
                font.pixelSize: 12
                font.weight: root.isFocused ? Font.Bold : Font.Medium
                color: root.isFocused ? Colours.palette.m3primary : Colours.palette.m3onSurface
            }

            StyledText {
                text: root.toplevels.length
                font.pixelSize: 11
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }

    // Workspace Preview Body
    Item {
        id: cardBody

        anchors.top: header.bottom
        anchors.topMargin: 4
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.baseHeight
        clip: true

        CachingImage {
            id: wallPreview

            anchors.fill: parent
            path: Wallpapers.currentPoster
            sourceSize: Qt.size(Math.round(root.baseWidth * 2), Math.round(root.baseHeight * 2))
        }

        Item {
            id: innerViewport

            anchors.fill: parent
            anchors.margins: 3
            z: 2

            Repeater {
                model: ScriptModel {
                    values: root.toplevels
                }

                MiniWindow {
                    monitor: root.monitor
                    cardWidth: innerViewport.width
                    cardHeight: innerViewport.height
                    isFocusedWorkspace: root.isFocused
                    isAnimating: root.isAnimating
                    onWindowActivated: root.windowActivated()
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            z: 10
            color: "transparent"
            radius: Tokens.rounding.medium
            border.width: root.isDropTarget || root.isFocused ? 2 : 1
            border.color: root.isDropTarget || root.isFocused
                ? Colours.palette.m3primary
                : Colours.palette.m3outlineVariant
            antialiasing: true
        }

        StyledRect {
            anchors.fill: parent
            z: 3
            radius: Tokens.rounding.medium
            color: Qt.alpha(Colours.palette.m3primaryContainer, 0.72)
            opacity: root.isDropTarget ? 1 : 0
            visible: opacity > 0

            Behavior on opacity { Anim {} }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 2

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "drive_file_move"
                    fontStyle: Tokens.font.icon.medium
                    color: Colours.palette.m3onPrimaryContainer
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Move here")
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: Colours.palette.m3onPrimaryContainer
                }
            }
        }

        HoverHandler {
            id: hoverHandler
        }
    }
}
