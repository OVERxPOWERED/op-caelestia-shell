import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar as Bar
import qs.modules.dashboard as Dashboard
import qs.modules.launcher as Launcher
import qs.modules.notifications as Notifications
import qs.modules.osd as Osd
import qs.modules.overview as Overview
import qs.modules.session as Session
import qs.modules.sidebar as Sidebar
import qs.modules.utilities as Utilities
import qs.modules.dock as Dock
import qs.modules.bar.popouts as BarPopouts
import qs.modules.utilities.toasts as Toasts

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property Bar.BarWrapper bar
    required property real borderThickness

    readonly property alias osd: osd
    readonly property alias osdWrapper: osdWrapper
    readonly property alias notifications: notifications
    readonly property alias session: session
    readonly property alias sessionWrapper: sessionWrapper
    readonly property alias launcher: launcher
    readonly property alias dashboard: dashboard
    readonly property alias dock: dock
    readonly property alias popouts: popoutsWrapper.content
    readonly property alias popoutsWrapper: popoutsWrapper
    readonly property alias utilities: utilities
    readonly property alias toasts: toasts
    readonly property alias sidebar: sidebar
    readonly property alias overviewWrapper: overviewWrapper

    anchors.fill: parent
    anchors.margins: borderThickness
    anchors.leftMargin: bar.implicitWidth

    Item {
        id: osdWrapper

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: sessionWrapper.anchors.rightMargin + session.width * (1 - session.offsetScale)
        clip: sidebar.visible || session.visible

        implicitWidth: osd.implicitWidth * (1 - osd.offsetScale)
        implicitHeight: osd.implicitHeight

        Osd.Wrapper {
            id: osd

            screen: root.screen
            screenState: root.screenState
            sidebarOrSessionVisible: sidebar.visible || session.visible

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }

    Notifications.Wrapper {
        id: notifications

        screenState: root.screenState
        sidebarPanel: sidebar
        osdPanel: osdWrapper
        sessionPanel: sessionWrapper
        utilitiesPanel: utilities

        anchors.top: parent.top
        anchors.right: parent.right
    }

    Item {
        id: sessionWrapper

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: sidebar.width * (1 - sidebar.offsetScale)
        clip: sidebar.visible

        implicitWidth: session.implicitWidth * (1 - session.offsetScale)
        implicitHeight: session.implicitHeight

        Session.Wrapper {
            id: session

            screenState: root.screenState
            sidebarVisible: sidebar.visible

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }

    Launcher.Wrapper {
        id: launcher

        screen: root.screen
        screenState: root.screenState
        panels: root

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
    }

    Dock.Wrapper {
        id: dock

        screen: root.screen
        screenState: root.screenState
        panels: root

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
    }

    Dashboard.Wrapper {
        id: dashboard

        screenState: root.screenState

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
    }

    BarPopouts.ClipWrapper {
        id: popoutsWrapper

        screen: root.screen
        borderThickness: root.borderThickness
    }

    Utilities.Wrapper {
        id: utilities

        screenState: root.screenState
        sidebar: sidebar
        popouts: popoutsWrapper.content

        anchors.bottom: parent.bottom
        anchors.right: parent.right
    }

    Toasts.Toasts {
        id: toasts

        anchors.bottom: sidebar.visible ? parent.bottom : utilities.top
        anchors.right: sidebar.left
        anchors.margins: Tokens.padding.medium
    }

    Sidebar.Wrapper {
        id: sidebar

        screenState: root.screenState

        anchors.top: notifications.bottom
        anchors.bottom: utilities.top
        anchors.right: parent.right
        anchors.topMargin: -notifications.anchors.topMargin
    }

    Overview.Wrapper {
        id: overviewWrapper

        screen: root.screen
        screenState: root.screenState
        maxWidth: parent.width
        maxHeight: parent.height

        anchors.top: parent.top
        anchors.left: parent.left
    }

    // Floating drag pill while dragging a window or workspace across cards
    StyledRect {
        id: dragOverlay

        visible: Overview.OverviewState.isDragging
        x: Overview.OverviewState.dragGlobalX - root.bar.implicitWidth - width / 2
        y: Overview.OverviewState.dragGlobalY - root.borderThickness - height / 2
        implicitWidth: Overview.OverviewState.draggingWorkspace ? 240 : 220
        implicitHeight: 44
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerHighest
        opacity: 0.96
        z: 9999

        Row {
            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            IconImage {
                anchors.verticalCenter: parent.verticalCenter
                source: Overview.OverviewState.dragIcon
                implicitWidth: 20
                implicitHeight: 20
                visible: source !== ""
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 110)
                text: Overview.OverviewState.dragTitle
                font: Tokens.font.body.small
                elide: Text.ElideRight
                color: Colours.palette.m3onSurface
            }

            StyledRect {
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: actionLabel.implicitWidth + 12
                implicitHeight: 22
                radius: Tokens.rounding.full
                color: (Overview.OverviewState.dropTargetWsName !== "" || Overview.OverviewState.dropTargetWsId >= 0)
                    ? Colours.palette.m3primaryContainer
                    : Colours.palette.m3secondaryContainer

                StyledText {
                    id: actionLabel

                    anchors.centerIn: parent
                    text: {
                        if (Overview.OverviewState.draggingWindow) {
                            if (Overview.OverviewState.dropTargetWsName !== "") {
                                const shortSp = Overview.OverviewState.dropTargetWsName.startsWith("special:")
                                    ? Overview.OverviewState.dropTargetWsName.slice(8)
                                    : Overview.OverviewState.dropTargetWsName;
                                return `→ ${shortSp}`;
                            }
                            return Overview.OverviewState.dropTargetWsId >= 0
                                ? `→ Ws ${Overview.OverviewState.dropTargetWsId}`
                                : `+ Ws ${Overview.OverviewState.nextAvailableWsId}`;
                        }
                        if (Overview.OverviewState.draggingWorkspace) {
                            const origin = Overview.OverviewState.dragOriginIndex;
                            const target = Overview.OverviewState.dragTargetIndex;
                            return (origin >= 0 && target >= 0 && origin !== target)
                                ? `→ Slot ${target + 1}`
                                : qsTr("Reorder");
                        }
                        return "";
                    }
                    font: Tokens.font.label.small
                    color: (Overview.OverviewState.dropTargetWsName !== "" || Overview.OverviewState.dropTargetWsId >= 0)
                        ? Colours.palette.m3onPrimaryContainer
                        : Colours.palette.m3onSecondaryContainer
                }
            }
        }
    }
}
