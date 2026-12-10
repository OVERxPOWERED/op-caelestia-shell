pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import M3Shapes
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.utils

StyledRect {
    id: root

    property Item blurSource: null
    property real absX: 0
    property real absY: 0
    property bool borderless: false
    readonly property bool sessionControlsShown: GlobalConfig.lock.enableSessionControls && hover.hovered
    readonly property real fontScale: {
        const diff = width / 391 - 1; // 391 is the width at 1080 height screen
        return 1 + Math.pow(Math.abs(diff), 0.8) * Math.sign(diff);
    }

    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.extraLarge
    color: Config.lock.useLegacyLayout ? Colours.tPalette.m3surfaceContainer : "transparent"
    antialiasing: true

    GlassBackdrop {
        visible: !Config.lock.useLegacyLayout && !root.borderless && root.blurSource !== null
        blurSource: root.blurSource
        absX: root.absX
        absY: root.absY
        radius: root.radius
    }

    GlassRim {
        z: 10
        visible: !root.borderless
        radius: root.radius
        deepBevel: Config.lock.useLegacyLayout
    }

    ServiceRef {
        service: Cpu
    }

    ServiceRef {
        service: Memory
    }

    ServiceRef {
        service: Storage
    }

    HoverHandler {
        id: hover

        enabled: GlobalConfig.lock.enableSessionControls
    }

    Item {
        anchors.fill: parent
        clip: true

        Item {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large

            Translate {
                id: resourcesTranslate

                y: root.sessionControlsShown ? root.height : 0

                Behavior on y {
                    Anim {}
                }
            }

            Translate {
                id: buttonsTranslate

                y: root.sessionControlsShown ? 0 : -root.height

                Behavior on y {
                    Anim {}
                }
            }

            RowLayout {
                id: layout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.small

                transform: resourcesTranslate
                opacity: root.sessionControlsShown ? 0 : 1

                Behavior on opacity {
                    Anim {}
                }

                Repeater {
                    model: ["cpu", "ram", "disk"]

                    StyledRect {
                        id: tile

                        required property string modelData

                        readonly property bool isCpu: modelData === "cpu"
                        readonly property bool isRam: modelData === "ram"
                        readonly property string icon: isCpu ? "memory" : (isRam ? "memory_alt" : "hard_drive")
                        readonly property string label: isCpu ? Tr.tr("CPU") : (isRam ? Tr.tr("RAM") : Tr.tr("Disk"))
                        readonly property real rawVal: isCpu ? Cpu.percentage : (isRam ? Memory.percentage : Storage.percentage)
                        readonly property string valueText: Strings.percentOne(rawVal)
                        readonly property string subText: isCpu
                            ? Units.formatSensorTemp(Cpu.temperature)
                            : (isRam ? Units.formatBytes(Memory.used * 1024) : (Storage.primaryDisk ? Units.formatBytes(Storage.primaryDisk.used * 1024) : "--"))
                        readonly property bool alert: isCpu && Cpu.temperature > 90
                        readonly property int shapeType: isCpu
                            ? (Cpu.percentage >= 0.8 ? MaterialShape.SoftBurst : (Cpu.percentage >= 0.4 ? MaterialShape.Sunny : MaterialShape.Cookie4Sided))
                            : (isRam ? MaterialShape.ClamShell : MaterialShape.Gem)
                        readonly property color accentColor: isCpu ? Colours.palette.m3primary : (isRam ? Colours.palette.m3tertiary : Colours.palette.m3secondary)
                        readonly property color onAccentColor: isCpu ? Colours.palette.m3onPrimary : (isRam ? Colours.palette.m3onTertiary : Colours.palette.m3onSecondary)
                        readonly property real clampedVal: Math.max(0, Math.min(1, isNaN(rawVal) ? 0 : rawVal))

                        Layout.fillWidth: true
                        implicitHeight: tileCol.implicitHeight + Tokens.padding.medium * 2
                        radius: Tokens.rounding.large
                        color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, root.borderless ? 0.35 : 0.56)
                        antialiasing: true

                        ColumnLayout {
                            id: tileCol

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Tokens.padding.medium
                            spacing: Tokens.spacing.small

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Tokens.spacing.extraSmall

                                MaterialShape {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitSize: 28
                                    shape: tile.shapeType
                                    color: tile.accentColor

                                    Behavior on color {
                                        CAnim {}
                                    }

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: tile.icon
                                        color: tile.onAccentColor
                                        fontStyle: Tokens.font.icon.small
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                StyledRect {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: subLabel.implicitWidth + (tile.alert ? Tokens.padding.small * 1.5 : 0)
                                    implicitHeight: subLabel.implicitHeight + (tile.alert ? Tokens.padding.extraSmall : 0)
                                    radius: Tokens.rounding.full
                                    color: tile.alert ? Colours.palette.m3errorContainer : "transparent"

                                    StyledText {
                                        id: subLabel

                                        anchors.centerIn: parent
                                        text: tile.subText
                                        color: tile.alert ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurfaceVariant
                                        font: Tokens.font.label.small
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    text: tile.label
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.medium
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: tile.valueText
                                    color: Colours.palette.m3onSurface
                                    font: Tokens.font.headline.builders.small.weight(Font.DemiBold).width(80).build()
                                    elide: Text.ElideRight
                                }
                            }

                            StyledProgressBar {
                                Layout.fillWidth: true
                                implicitHeight: 5
                                value: tile.clampedVal
                                fgColour: tile.accentColor
                                bgColour: Qt.alpha(tile.accentColor, 0.22)
                            }
                        }
                    }
                }
            }

            RowLayout {
                id: buttonsLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.medium

                transform: buttonsTranslate
                opacity: root.sessionControlsShown ? 1 : 0

                Behavior on opacity {
                    Anim {}
                }

                SessionButton {
                    icon: Config.session.icons.logout
                    command: Config.session.commands.logout
                }
                SessionButton {
                    icon: Config.session.icons.shutdown
                    command: Config.session.commands.shutdown
                }
                SessionButton {
                    icon: Config.session.icons.hibernate
                    command: Config.session.commands.hibernate
                }
                SessionButton {
                    icon: Config.session.icons.reboot
                    command: Config.session.commands.reboot
                }
            }
        }
    }

    component SessionButton: IconButton {
        id: button

        required property list<string> command

        function exec(): void {
            if (!SessionManager.exec(command))
                Quickshell.execDetached(command);
        }

        Layout.fillWidth: true
        Layout.preferredHeight: width

        inactiveColour: activeFocus ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainerHigh
        inactiveOnColour: activeFocus ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
        radius: pressed ? Tokens.rounding.medium : activeFocus ? Tokens.rounding.extraLarge : Tokens.rounding.largeIncreased
        font: Tokens.font.icon.builders.large.scale(root.fontScale * 1.3).build()
        onClicked: exec()
    }
}
