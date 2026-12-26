pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import M3Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import qs.utils

ColumnLayout {
    id: root

    required property var lock

    readonly property int activeCount: Notifs.notClosed.length

    anchors.fill: parent
    anchors.margins: Tokens.padding.large

    spacing: Tokens.spacing.small

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        MaterialShape {
            Layout.alignment: Qt.AlignVCenter
            implicitSize: 28
            shape: MaterialShape.Cookie4Sided
            color: root.activeCount > 0 && !Config.lock.hideNotifs ? Colours.palette.m3primaryContainer : Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.7)

            MaterialIcon {
                anchors.centerIn: parent
                text: Config.lock.hideNotifs ? "notifications_off" : "notifications"
                color: root.activeCount > 0 && !Config.lock.hideNotifs ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.small
                fill: root.activeCount > 0 && !Config.lock.hideNotifs ? 1 : 0
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: Tr.tr("Notifications")
            color: Colours.palette.m3onSurface
            font: Tokens.font.title.small
            elide: Text.ElideRight
        }

        StyledRect {
            visible: root.activeCount > 0 && !Config.lock.hideNotifs
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: Math.max(implicitHeight, countLabel.implicitWidth + Tokens.padding.medium)
            implicitHeight: countLabel.implicitHeight + Tokens.padding.extraSmall
            radius: Tokens.rounding.full
            color: Colours.palette.m3primary

            StyledText {
                id: countLabel

                anchors.centerIn: parent
                text: root.activeCount
                color: Colours.palette.m3onPrimary
                font: Tokens.font.label.small
            }
        }
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
    }

    ClippingRectangle {
        id: clipRect

        Layout.fillWidth: true
        Layout.fillHeight: true

        radius: Tokens.rounding.medium
        color: "transparent"

        Loader {
            asynchronous: true
            anchors.centerIn: parent
            active: opacity > 0
            opacity: root.activeCount > 0 && !Config.lock.hideNotifs ? 0 : 1

            sourceComponent: ColumnLayout {
                spacing: Tokens.spacing.largeIncreased

                Image {
                    asynchronous: true
                    source: Paths.emptyNotifsPic(Config.paths.lockNoNotifsPic, Config.paths.notifBg)
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: clipRect.width * 0.8 * ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Config.lock.hideNotifs ? Tr.tr("Unlock for notifications") : Tr.tr("No notifications")
                    color: Colours.palette.m3outlineVariant
                    font: Tokens.font.mono.builders.large.weight(Font.Medium).build()
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.StandardExtraLarge
                }
            }
        }

        VerticalFadeListView {
            anchors.fill: parent
            visible: !Config.lock.hideNotifs
            spacing: Tokens.spacing.small
            fadeAmount: 0.14
            clip: true

            model: ScriptModel {
                values: {
                    const list = Notifs.notClosed.map(n => [n.appName, null]);
                    return [...new Map(list).keys()];
                }
            }

            delegate: NotifGroup {}

            add: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    property: "opacity"
                    from: 0
                    to: 1
                }
                Anim {
                    property: "scale"
                    from: 0
                    to: 1
                }
            }

            remove: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    property: "opacity"
                    to: 0
                }
                Anim {
                    property: "scale"
                    to: 0.6
                }
            }

            move: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    properties: "opacity,scale"
                    to: 1
                }
                Anim {
                    property: "y"
                }
            }

            displaced: Transition {
                Anim {
                    type: Anim.DefaultEffects
                    properties: "opacity,scale"
                    to: 1
                }
                Anim {
                    property: "y"
                }
            }
        }
    }
}
