pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.overview
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> tabItems: [
        MenuItem {
            text: qsTr("Bar workspace drawer")
            icon: "view_sidebar"
        },
        MenuItem {
            text: qsTr("All windows grid")
            icon: "grid_view"
        }
    ]

    readonly property list<MenuItem> openModeItems: [
        MenuItem {
            text: qsTr("Compact, drag again to expand")
            icon: "unfold_more_double"
        },
        MenuItem {
            text: qsTr("Compact only")
            icon: "view_agenda"
        },
        MenuItem {
            text: qsTr("Expanded only")
            icon: "view_column"
        },
        MenuItem {
            text: qsTr("Compact or expanded by drag distance")
            icon: "swipe_right"
        }
    ]

    readonly property list<MenuItem> expandDirectionItems: [
        MenuItem {
            text: qsTr("Horizontal")
            icon: "swap_horiz"
        },
        MenuItem {
            text: qsTr("Vertical")
            icon: "swap_vert"
        }
    ]

    title: qsTr("Taskview")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent?.horizontalCenter
        anchors.top: parent?.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // View options
        SectionHeader {
            first: true
            text: qsTr("View options")
        }

        SelectRow {
            first: true
            last: false
            label: qsTr("Active view")
            subtext: qsTr("Initial view when opening the overview")
            menuItems: root.tabItems
            active: root.tabItems[OverviewState.activeTab === 2 ? 1 : 0]
            onSelected: item => OverviewState.activeTab = root.tabItems.indexOf(item) === 1 ? 2 : 0
        }

        SelectRow {
            first: false
            last: false
            label: qsTr("Drawer open behavior")
            subtext: qsTr("Choose whether dragging from the bar opens compact, expanded, or scales with drag distance")
            menuItems: root.openModeItems
            active: root.openModeItems[Math.max(0, Math.min(3, OverviewState.openMode))]
            onSelected: item => OverviewState.openMode = root.openModeItems.indexOf(item)
        }

        SelectRow {
            first: false
            last: false
            label: qsTr("Expand direction")
            subtext: qsTr("Choose whether expanding opens a horizontal row across the top or a vertical column along the left")
            menuItems: root.expandDirectionItems
            active: root.expandDirectionItems[OverviewState.isVerticalExpand ? 1 : 0]
            onSelected: item => OverviewState.expandDirection = root.expandDirectionItems.indexOf(item) === 1 ? 1 : 0
        }

        ToggleRow {
            first: false
            last: true
            text: qsTr("Block overlapping panels when expanded")
            subtext: qsTr("Prevent the top dashboard (horizontal) or bar popouts (vertical) from opening while expanded")
            checked: OverviewState.blockDashboardWhenExpanded
            onToggled: OverviewState.blockDashboardWhenExpanded = checked
        }

        // Integration & Controls
        SectionHeader {
            text: qsTr("Shortcuts & Gestures")
        }

        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: infoLayout.implicitHeight + Tokens.padding.medium * 2

            ColumnLayout {
                id: infoLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                RowLayout {
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: "keyboard"
                        color: Colours.palette.m3primary
                    }

                    StyledText {
                        text: qsTr("Shortcut & Bar gesture")
                        font: Tokens.font.body.medium
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Drag right on the workspace indicator in the bar, press your overview hotkey, or run `caelestia ipc overview toggle`.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
