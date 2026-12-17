pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import ".."

Item {
    id: root

    required property HyprlandMonitor monitor
    property bool isAnimating: false
    property bool _initialCentered: false

    readonly property var workspaces: OverviewState.getNormalWorkspaces(monitor)
    readonly property real screenRatio: (monitor && monitor.width > 0 && monitor.height > 0) ? (monitor.height / monitor.width) : (9 / 16)
    readonly property real cardHeight: Math.max(116, Math.min(152, root.height - 40))
    readonly property real cardWidth: Math.round(cardHeight / screenRatio)
    readonly property real cardSpacing: Tokens.spacing.medium
    readonly property real totalRowWidth: (root.workspaces.length + 1) * root.cardWidth + root.workspaces.length * root.cardSpacing
    readonly property real sidePadding: Math.max(Tokens.padding.small, (root.width - totalRowWidth) / 2)
    readonly property real edgeZoneWidth: 96
    readonly property real maxContentX: Math.max(0, flickable.contentWidth - flickable.width)
    readonly property real cursorLocalX: (OverviewState.isDragging && root.visible)
        ? root.mapFromItem(null, OverviewState.dragGlobalX, 0).x
        : -1
    readonly property real leftScrollFactor: {
        if (!OverviewState.isDragging || cursorLocalX < 0 || cursorLocalX > edgeZoneWidth || flickable.contentX <= 0)
            return 0;
        return Math.max(0, Math.min(1, (edgeZoneWidth - cursorLocalX) / edgeZoneWidth));
    }
    readonly property real rightScrollFactor: {
        if (!OverviewState.isDragging || cursorLocalX < (root.width - edgeZoneWidth) || flickable.contentX >= maxContentX)
            return 0;
        return Math.max(0, Math.min(1, (cursorLocalX - (root.width - edgeZoneWidth)) / edgeZoneWidth));
    }
    readonly property bool isEdgeScrollingLeft: leftScrollFactor > 0
    readonly property bool isEdgeScrollingRight: rightScrollFactor > 0
    readonly property bool isEdgeScrolling: isEdgeScrollingLeft || isEdgeScrollingRight

    signal closeRequested

    function ensureFocusedVisible(): void {
        if (flickable.width <= 0)
            return;
        if (root.totalRowWidth <= flickable.width) {
            flickable.contentX = 0;
            return;
        }
        const focusedId = Hypr.focusedWorkspace?.id;
        const idx = root.workspaces.findIndex(w => w && w.id === focusedId);
        if (idx >= 0) {
            const cardCenter = root.sidePadding + idx * (root.cardWidth + root.cardSpacing) + root.cardWidth / 2;
            const targetX = cardCenter - flickable.width / 2;
            flickable.contentX = Math.max(0, Math.min(root.maxContentX, targetX));
        }
    }

    function updateDragSlot(): void {
        if (!OverviewState.draggingWorkspace || root.workspaces.length === 0)
            return;
        const posInContainer = container.mapFromItem(null, OverviewState.dragGlobalX, 0).x;
        const step = root.cardWidth + root.cardSpacing;
        const relativeX = posInContainer - root.sidePadding;
        let slot = Math.floor((relativeX + root.cardSpacing / 2) / step);
        slot = Math.max(0, Math.min(root.workspaces.length - 1, slot));
        if (slot !== OverviewState.dragTargetIndex)
            OverviewState.dragTargetIndex = slot;
    }

    implicitWidth: parent ? parent.width : 0
    implicitHeight: 200

    onWidthChanged: {
        if (width > 0 && !_initialCentered) {
            ensureFocusedVisible();
            _initialCentered = true;
        }
    }
    onWorkspacesChanged: Qt.callLater(ensureFocusedVisible)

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

        target: OverviewState
    }

    Flickable {
        id: flickable

        anchors.fill: parent
        contentWidth: Math.max(width, root.sidePadding * 2 + root.totalRowWidth)
        contentHeight: height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: !OverviewState.isDragging

        Behavior on contentX {
            enabled: root._initialCentered && !flickable.dragging && !root.isEdgeScrolling && !OverviewState.isDragging

            NumberAnimation {
                duration: 200
                easing.type: Easing.OutCubic
            }
        }

        WheelHandler {
            target: flickable
            property: "contentX"
            rotationScale: 1.5
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        Item {
            id: container

            width: flickable.contentWidth
            height: flickable.height

            Repeater {
                model: ScriptModel {
                    values: root.workspaces
                }

                WorkspaceCard {
                    id: cardItem

                    readonly property int visualIndex: OverviewState.getVisualIndex(
                        index,
                        OverviewState.dragOriginIndex,
                        OverviewState.dragTargetIndex,
                        OverviewState.draggingWorkspace !== null
                    )

                    baseWidth: root.cardWidth
                    customBaseHeight: root.cardHeight
                    monitor: root.monitor
                    cardIndex: index
                    isAnimating: root.isAnimating

                    x: root.sidePadding + visualIndex * (root.cardWidth + root.cardSpacing)
                    anchors.verticalCenter: container.verticalCenter

                    onClicked: {
                        OverviewState.focusWorkspace(modelData.id, () => root.closeRequested());
                    }
                    onWindowActivated: root.closeRequested()

                    Behavior on x {
                        NumberAnimation {
                            duration: 200
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }

            // Compact "+" New Workspace Card at the end of the strip
            StyledRect {
                id: newWsCard

                readonly property bool isDropTarget: {
                    if (!OverviewState.isDragging || !OverviewState.draggingWindow)
                        return false;
                    const pos = newWsCard.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
                    return pos.x >= 0 && pos.x <= width && pos.y >= 0 && pos.y <= height;
                }

                x: root.sidePadding + root.workspaces.length * (root.cardWidth + root.cardSpacing)
                y: (container.height - (root.cardHeight + 32)) / 2 + 32
                width: root.cardWidth
                height: root.cardHeight
                radius: Tokens.rounding.medium
                scale: isDropTarget ? 1.03 : (hoverHandler.hovered ? 1.01 : 1.0)
                color: isDropTarget
                    ? Qt.alpha(Colours.palette.m3primaryContainer, 0.72)
                    : (hoverHandler.hovered ? Colours.palette.m3surfaceContainerHighest : Colours.palette.m3surfaceContainerHigh)
                border.width: isDropTarget ? 2 : 1
                border.color: isDropTarget ? Colours.palette.m3primary : Colours.palette.m3outlineVariant

                Behavior on scale { Anim {} }
                Behavior on color { CAnim {} }
                Behavior on border.color { CAnim {} }
                Behavior on x {
                    NumberAnimation {
                        duration: 200
                        easing.type: Easing.OutCubic
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    StyledRect {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 34
                        implicitHeight: 34
                        radius: Tokens.rounding.full
                        color: newWsCard.isDropTarget ? Colours.palette.m3primary : Colours.palette.m3surfaceContainer

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "add"
                            fontStyle: Tokens.font.icon.medium
                            color: newWsCard.isDropTarget ? Colours.palette.m3onPrimary : Colours.palette.m3primary
                        }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: newWsCard.isDropTarget
                            ? qsTr("Drop → Ws %1").arg(OverviewState.nextAvailableWsId)
                            : qsTr("New (%1)").arg(OverviewState.nextAvailableWsId)
                        font.weight: Font.DemiBold
                        font.pixelSize: 12
                        color: newWsCard.isDropTarget ? Colours.palette.m3primary : Colours.palette.m3onSurface
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        OverviewState.createNewWorkspace(() => root.closeRequested());
                    }
                }

                HoverHandler {
                    id: hoverHandler
                }
            }
        }
    }

    // Left Edge Glow Indicator
    Rectangle {
        id: leftEdgeGlow

        anchors.left: parent.left
        anchors.top: flickable.top
        anchors.bottom: flickable.bottom
        width: 64
        z: 20
        enabled: false
        visible: opacity > 0
        opacity: root.isEdgeScrollingLeft ? (0.2 + 0.4 * root.leftScrollFactor) : 0.0
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop { position: 0.0; color: Colours.palette.m3primary }
            GradientStop { position: 1.0; color: "transparent" }
        }

        Behavior on opacity { NumberAnimation { duration: 180 } }

        MaterialIcon {
            anchors.left: parent.left
            anchors.leftMargin: Tokens.padding.small
            anchors.verticalCenter: parent.verticalCenter
            text: "chevron_left"
            fontStyle: Tokens.font.icon.medium
            color: Colours.palette.m3onPrimary
        }
    }

    // Right Edge Glow Indicator
    Rectangle {
        id: rightEdgeGlow

        anchors.right: parent.right
        anchors.top: flickable.top
        anchors.bottom: flickable.bottom
        width: 64
        z: 20
        enabled: false
        visible: opacity > 0
        opacity: root.isEdgeScrollingRight ? (0.2 + 0.4 * root.rightScrollFactor) : 0.0
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Colours.palette.m3primary }
        }

        Behavior on opacity { NumberAnimation { duration: 180 } }

        MaterialIcon {
            anchors.right: parent.right
            anchors.rightMargin: Tokens.padding.small
            anchors.verticalCenter: parent.verticalCenter
            text: "chevron_right"
            fontStyle: Tokens.font.icon.medium
            color: Colours.palette.m3onPrimary
        }
    }
}
