pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services
import qs.utils
import ".."

Item {
    id: root

    required property HyprlandMonitor monitor
    readonly property var toplevels: OverviewState.getAllToplevels(OverviewState.searchQuery)
    readonly property real cardWidth: 280
    readonly property real cardHeight: 168

    signal closeRequested

    implicitWidth: parent ? parent.width : 0
    implicitHeight: parent ? parent.height : 400

    VerticalFadeFlickable {
        id: flickable

        anchors.fill: parent
        contentWidth: width
        contentHeight: grid.implicitHeight + Tokens.padding.medium * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Item {
            id: container

            width: flickable.contentWidth
            height: Math.max(flickable.height, flickable.contentHeight)

            Grid {
                id: grid

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: Tokens.padding.small
                columns: Math.max(1, Math.min(4, Math.floor((flickable.width - Tokens.padding.medium * 2) / (root.cardWidth + Tokens.spacing.medium))))
                spacing: Tokens.spacing.medium

                Repeater {
                    model: ScriptModel {
                        values: root.toplevels
                    }

                    StyledRect {
                        id: itemCard

                        required property HyprlandToplevel modelData
                        required property int index

                        readonly property bool isClosing: !!itemCard.modelData?.address && !!OverviewState.closingAddresses[String(itemCard.modelData.address)]
                        readonly property var ipc: this.modelData?.lastIpcObject ?? ({})
                        readonly property bool isFocused: Hypr.activeToplevel?.address === this.modelData?.address
                        readonly property bool isKeyboardSelected: OverviewState.selectedWindowIndex === index
                        readonly property string rawWsName: itemCard.modelData?.workspace?.name ?? qsTr("WS")
                        readonly property bool isSpecialWs: rawWsName.startsWith("special:")
                        readonly property string displayWsName: isSpecialWs ? rawWsName.slice(8) : rawWsName

                        implicitWidth: root.cardWidth
                        implicitHeight: root.cardHeight
                        radius: Tokens.rounding.large

                        color: hoverHandler.hovered ? Colours.layer(Colours.palette.m3surfaceContainerHigh, 1) : Colours.tPalette.m3surfaceContainer
                        border.width: itemCard.isKeyboardSelected || itemCard.isFocused ? 2 : 0
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                        opacity: itemCard.isClosing ? 0.25 : 1.0
                        scale: hoverHandler.hovered || itemCard.isKeyboardSelected ? 1.02 : 1.0

                        Behavior on opacity { Anim {} }
                        Behavior on scale { Anim {} }
                        Behavior on color { CAnim {} }
                        Behavior on border.color { CAnim {} }

                        GlassRim {
                            z: 10
                            radius: itemCard.radius
                            visible: !itemCard.isFocused && !itemCard.isKeyboardSelected && width > 0 && height > 0
                        }

                        // Clipped window content
                        ClippingWrapperRectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            color: "transparent"
                            radius: Tokens.rounding.large

                            Item {
                                anchors.fill: parent

                                Rectangle {
                                    anchors.fill: parent
                                    color: Colours.palette.m3surfaceContainerHigh
                                    visible: !screencopy.hasContent

                                    Column {
                                        anchors.centerIn: parent
                                        spacing: Tokens.spacing.small
                                        width: parent.width - 24

                                        IconImage {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            asynchronous: true
                                            source: Icons.getAppIcon(itemCard.ipc.class || itemCard.ipc.initialClass || "", "image-missing")
                                            implicitWidth: 44
                                            implicitHeight: 44
                                        }

                                        StyledText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: itemCard.modelData?.title || itemCard.ipc.class || qsTr("Window")
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: Colours.palette.m3onSurface
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                ScreencopyView {
                                    id: screencopy

                                    property int retryCount: 0

                                    anchors.fill: parent
                                    captureSource: (root.visible && !itemCard.isClosing) ? (itemCard.modelData?.wayland ?? null) : null
                                    live: root.visible && !itemCard.isClosing && (itemCard.isFocused || hoverHandler.hovered)
                                    constraintSize.width: root.cardWidth * 2
                                    constraintSize.height: root.cardHeight * 2
                                    visible: captureSource !== null && hasContent

                                    onHasContentChanged: {
                                        if (hasContent)
                                            retryCount = 0;
                                    }
                                }

                                Timer {
                                    interval: 220
                                    repeat: true
                                    running: root.visible && !itemCard.isClosing && screencopy.captureSource !== null && !screencopy.hasContent && screencopy.retryCount < 5
                                    onTriggered: {
                                        if (itemCard.isClosing || !screencopy.captureSource)
                                            return;
                                        screencopy.retryCount++;
                                        screencopy.captureFrame();
                                    }
                                }

                                // Top Bar Header Overlay
                                StyledRect {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 34
                                    color: Colours.layer(Colours.palette.m3surfaceContainerHighest, 0.92)
                                    opacity: hoverHandler.hovered || screencopy.captureSource === null ? 0.96 : 0.84

                                    Behavior on opacity { Anim {} }

                                    Row {
                                        anchors.fill: parent
                                        anchors.margins: Tokens.padding.extraSmall
                                        spacing: Tokens.spacing.small

                                        IconImage {
                                            anchors.verticalCenter: parent.verticalCenter
                                            asynchronous: true
                                            source: Icons.getAppIcon(itemCard.ipc.class || itemCard.ipc.initialClass || "", "image-missing")
                                            implicitWidth: 20
                                            implicitHeight: 20
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: itemCard.modelData?.title || itemCard.ipc.class || qsTr("Window")
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: Colours.palette.m3onSurface
                                            elide: Text.ElideRight
                                            width: parent.width - 20 - 24 - Tokens.spacing.small * 2
                                        }
                                    }
                                }

                                // Bottom Workspace Pill
                                StyledRect {
                                    anchors.bottom: parent.bottom
                                    anchors.left: parent.left
                                    anchors.margins: Tokens.padding.small
                                    implicitWidth: wsPillRow.implicitWidth + 14
                                    implicitHeight: 22
                                    radius: Tokens.rounding.full
                                    color: itemCard.isFocused
                                        ? Colours.palette.m3primaryContainer
                                        : (itemCard.isSpecialWs ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHighest)
                                    opacity: 0.95

                                    Row {
                                        id: wsPillRow

                                        anchors.centerIn: parent
                                        spacing: 4

                                        MaterialIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: itemCard.isSpecialWs
                                            text: "layers"
                                            fontStyle: Tokens.font.icon.small
                                            color: itemCard.isFocused ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: itemCard.isSpecialWs ? itemCard.displayWsName : qsTr("WS %1").arg(itemCard.displayWsName)
                                            font.pixelSize: 10
                                            font.weight: Font.Medium
                                            color: itemCard.isFocused
                                                ? Colours.palette.m3onPrimaryContainer
                                                : (itemCard.isSpecialWs ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant)
                                        }
                                    }
                                }
                            }
                        }

                        StateLayer {
                            anchors.fill: parent
                            radius: Tokens.rounding.large
                            onClicked: {
                                if (!itemCard.isClosing && itemCard.modelData)
                                    OverviewState.focusWindow(itemCard.modelData, () => root.closeRequested());
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.MiddleButton
                            onClicked: {
                                if (!itemCard.isClosing && itemCard.modelData)
                                    OverviewState.closeWindow(itemCard.modelData);
                            }
                        }

                        // Above StateLayer so close clicks aren't intercepted by focus-window handler
                        IconButton {
                            id: closeBtn

                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 9
                            anchors.rightMargin: 1 + Tokens.padding.extraSmall
                            z: 20
                            icon: "close"
                            font: Tokens.font.icon.small
                            padding: 2
                            implicitWidth: 18
                            implicitHeight: 18
                            visible: !itemCard.isClosing
                            onClicked: {
                                if (!itemCard.isClosing && itemCard.modelData)
                                    OverviewState.closeWindow(itemCard.modelData);
                            }
                        }

                        HoverHandler {
                            id: hoverHandler
                        }
                    }
                }
            }
        }
    }

    // Empty state when no windows match or are open
    Column {
        anchors.centerIn: parent
        spacing: Tokens.spacing.small
        visible: root.toplevels.length === 0

        MaterialIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            text: OverviewState.searchQuery.trim().length > 0 ? "search_off" : "grid_view"
            fontStyle: Tokens.font.icon.extraLarge
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: OverviewState.searchQuery.trim().length > 0
                ? qsTr("No matching windows for \"%1\"").arg(OverviewState.searchQuery.trim())
                : qsTr("No active windows open")
            font.pixelSize: 14
            color: Colours.palette.m3onSurfaceVariant
        }
    }
}
