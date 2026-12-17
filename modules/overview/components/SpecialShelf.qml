pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import ".."

Item {
    id: root

    required property HyprlandMonitor monitor
    property bool compact: false

    readonly property var specialWorkspaces: OverviewState.getSpecialWorkspaces()
    readonly property string activeSpecialName: monitor?.lastIpcObject?.specialWorkspace?.name ?? ""
    readonly property bool showScratchpadDropFallback: OverviewState.draggingWindow !== null
        && !specialWorkspaces.some(ws => ws.name === "special:special")
    readonly property bool hasItems: specialWorkspaces.length > 0 || showScratchpadDropFallback

    signal closeRequested

    function iconForSpecial(shortName: string): string {
        switch (shortName) {
        case "music":
            return "music_note";
        case "communication":
            return "forum";
        case "todo":
            return "checklist";
        case "sysmon":
            return "monitoring";
        default:
            return "layers";
        }
    }

    implicitWidth: parent ? parent.width : 0
    implicitHeight: hasItems ? flow.implicitHeight : 0
    visible: hasItems

    Flow {
        id: flow

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.extraSmall

        Repeater {
            model: ScriptModel {
                values: root.specialWorkspaces
            }

            StyledRect {
                id: spChip

                required property HyprlandWorkspace modelData
                required property int index

                readonly property string wsName: modelData?.name ?? ""
                readonly property string shortName: wsName.startsWith("special:") ? wsName.slice(8) : wsName
                readonly property bool isActiveOnMon: root.activeSpecialName === wsName
                readonly property var toplevels: OverviewState.getToplevelsForWorkspace(wsName)
                readonly property bool isDropTarget: {
                    if (!OverviewState.isDragging || !OverviewState.draggingWindow || !wsName)
                        return false;
                    void OverviewState.scrollRevision;
                    const pos = spChip.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
                    return pos.x >= 0 && pos.x <= spChip.width && pos.y >= 0 && pos.y <= spChip.height;
                }

                onIsDropTargetChanged: {
                    if (isDropTarget) {
                        OverviewState.dropTargetWsName = wsName;
                    } else if (OverviewState.dropTargetWsName === wsName) {
                        OverviewState.dropTargetWsName = "";
                    }
                }

                implicitWidth: chipRow.implicitWidth + (root.compact ? Tokens.padding.small * 2 : Tokens.padding.medium * 2)
                implicitHeight: 28
                radius: Tokens.rounding.full
                color: {
                    if (isDropTarget)
                        return Colours.palette.m3primaryContainer;
                    if (isActiveOnMon)
                        return Colours.palette.m3secondaryContainer;
                    return Colours.tPalette.m3surfaceContainer;
                }
                antialiasing: true

                Behavior on color { CAnim {} }

                GlassRim {
                    z: 10
                    radius: spChip.radius
                }

                StateLayer {
                    anchors.fill: parent
                    radius: spChip.radius
                    onClicked: OverviewState.toggleSpecialWorkspace(spChip.wsName, () => root.closeRequested())
                }

                Row {
                    id: chipRow

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.iconForSpecial(spChip.shortName)
                        fontStyle: Tokens.font.icon.small
                        color: spChip.isDropTarget || spChip.isActiveOnMon
                            ? Colours.palette.m3onSecondaryContainer
                            : Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        visible: !root.compact || spChip.isActiveOnMon || spChip.isDropTarget
                        anchors.verticalCenter: parent.verticalCenter
                        text: spChip.shortName
                        font: Tokens.font.label.small
                        color: spChip.isDropTarget
                            ? Colours.palette.m3onPrimaryContainer
                            : (spChip.isActiveOnMon ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface)
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: spChip.toplevels.length
                        font: Tokens.font.label.small
                        color: spChip.isActiveOnMon ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }

        StyledRect {
            id: fallbackSpecialChip

            readonly property bool isDropTarget: {
                if (!OverviewState.isDragging || !OverviewState.draggingWindow || !root.showScratchpadDropFallback)
                    return false;
                const pos = fallbackSpecialChip.mapFromItem(null, OverviewState.dragGlobalX, OverviewState.dragGlobalY);
                return pos.x >= 0 && pos.x <= fallbackSpecialChip.width && pos.y >= 0 && pos.y <= fallbackSpecialChip.height;
            }

            onIsDropTargetChanged: {
                if (isDropTarget) {
                    OverviewState.dropTargetWsName = "special:special";
                } else if (OverviewState.dropTargetWsName === "special:special") {
                    OverviewState.dropTargetWsName = "";
                }
            }

            visible: root.showScratchpadDropFallback
            implicitWidth: fallbackRow.implicitWidth + Tokens.padding.medium * 2
            implicitHeight: 28
            radius: Tokens.rounding.full
            color: isDropTarget ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainer
            antialiasing: true

            Behavior on color { CAnim {} }

            GlassRim {
                z: 10
                radius: fallbackSpecialChip.radius
            }

            Row {
                id: fallbackRow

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
                    text: qsTr("special")
                    font: Tokens.font.label.small
                    color: fallbackSpecialChip.isDropTarget ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                }
            }
        }
    }
}
