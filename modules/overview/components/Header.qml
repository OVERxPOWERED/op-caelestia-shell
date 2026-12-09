pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import ".."

Item {
    id: root

    property bool expanded: false
    readonly property bool isFiltering: OverviewState.searchQuery.trim().length > 0
    readonly property bool canToggleExpand: OverviewState.openMode === 0 || OverviewState.openMode === 3

    signal closeRequested
    signal focusStageRequested

    function focusSearch(): void {
        searchInput.forceActiveFocus();
    }

    implicitWidth: parent ? parent.width : 336
    implicitHeight: topBar.implicitHeight

    RowLayout {
        id: topBar

        anchors.fill: parent
        spacing: Tokens.spacing.small

        // Compact header title in vertical mode
        StyledText {
            visible: !root.expanded && !root.isFiltering
            Layout.fillWidth: true
            text: qsTr("Workspaces")
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        // Quick Search icon in compact vertical mode
        StyledRect {
            visible: !root.expanded && !root.isFiltering
            implicitWidth: 32
            implicitHeight: 32
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainer

            GlassRim {
                z: 10
                radius: parent.radius
            }

            StateLayer {
                anchors.fill: parent
                radius: parent.radius
                onClicked: {
                    if (root.canToggleExpand)
                        OverviewState.expanded = true;
                    else
                        OverviewState.activeTab = 2;
                    Qt.callLater(root.focusSearch);
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: "search"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        // Search Capsule (shown when expanded or filtering)
        StyledRect {
            id: searchCapsule

            visible: root.expanded || root.isFiltering
            Layout.fillWidth: true
            implicitHeight: 34
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainer
            antialiasing: true

            GlassRim {
                z: 10
                radius: parent.radius
            }

            TapHandler {
                onTapped: searchInput.forceActiveFocus()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.medium
                anchors.rightMargin: Tokens.padding.extraSmall
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: "search"
                    fontStyle: Tokens.font.icon.small
                    color: searchInput.activeFocus || root.isFiltering
                        ? Colours.palette.m3primary
                        : Colours.palette.m3onSurfaceVariant
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: searchInput.implicitHeight

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        text: OverviewState.isVerticalExpand ? qsTr("Search...") : qsTr("Filter windows...")
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                        visible: OverviewState.searchQuery.length === 0
                    }

                    TextInput {
                        id: searchInput

                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        text: OverviewState.searchQuery
                        color: Colours.palette.m3onSurface
                        selectionColor: Colours.palette.m3primaryContainer
                        selectedTextColor: Colours.palette.m3onPrimaryContainer
                        font: Tokens.font.body.small
                        clip: true

                        onTextChanged: {
                            if (OverviewState.searchQuery !== text)
                                OverviewState.searchQuery = text;
                            OverviewState.selectedWindowIndex = 0;
                        }

                        Keys.onEscapePressed: event => {
                            event.accepted = true;
                            if (OverviewState.searchQuery.length > 0) {
                                OverviewState.searchQuery = "";
                                root.focusStageRequested();
                            } else {
                                root.closeRequested();
                            }
                        }

                        Keys.onReturnPressed: event => {
                            event.accepted = true;
                            const matches = OverviewState.getAllToplevels(OverviewState.searchQuery);
                            if (matches.length > 0) {
                                const idx = Math.max(0, Math.min(matches.length - 1, OverviewState.selectedWindowIndex));
                                OverviewState.focusWindow(matches[idx], () => root.closeRequested());
                            }
                        }

                        Keys.onDownPressed: event => {
                            event.accepted = true;
                            root.focusStageRequested();
                        }
                    }
                }

                IconButton {
                    visible: root.isFiltering
                    icon: "close"
                    implicitWidth: 24
                    implicitHeight: 24
                    font: Tokens.font.icon.small
                    onClicked: {
                        OverviewState.searchQuery = "";
                        root.focusStageRequested();
                    }
                }
            }
        }

        // All Windows Toggle (when expanded)
        StyledRect {
            visible: root.expanded && !root.isFiltering
            implicitWidth: windowsRow.implicitWidth + Tokens.padding.medium * 2
            implicitHeight: 34
            radius: Tokens.rounding.full
            color: OverviewState.activeTab === 2
                ? Colours.palette.m3secondaryContainer
                : Colours.tPalette.m3surfaceContainer
            antialiasing: true

            Behavior on color { CAnim {} }

            GlassRim {
                z: 10
                radius: parent.radius
            }

            StateLayer {
                anchors.fill: parent
                radius: parent.radius
                onClicked: OverviewState.activeTab = (OverviewState.activeTab === 2 ? 0 : 2)
            }

            Row {
                id: windowsRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "apps"
                    fontStyle: Tokens.font.icon.small
                    color: OverviewState.activeTab === 2 ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Windows")
                    font: Tokens.font.body.small
                    color: OverviewState.activeTab === 2 ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                }
            }
        }

        // Expand / Compact Pill Button
        StyledRect {
            visible: !root.isFiltering && OverviewState.activeTab !== 2 && root.canToggleExpand
            implicitWidth: root.expanded ? (expandRow.implicitWidth + Tokens.padding.medium * 2) : 32
            implicitHeight: root.expanded ? 34 : 32
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainer
            antialiasing: true

            GlassRim {
                z: 10
                radius: parent.radius
            }

            StateLayer {
                anchors.fill: parent
                radius: parent.radius
                onClicked: OverviewState.expanded = !OverviewState.expanded
            }

            Row {
                id: expandRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: OverviewState.isVerticalExpand
                        ? (root.expanded ? "expand_less" : "expand_more")
                        : (root.expanded ? "chevron_left" : "chevron_right")
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.m3primary
                }

                StyledText {
                    visible: root.expanded
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Compact")
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurface
                }
            }
        }
    }
}
