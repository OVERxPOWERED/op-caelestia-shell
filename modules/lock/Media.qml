import QtQuick
import QtQuick.Layouts
import Quickshell
import M3Shapes
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services

StyledClippingRect {
    id: root

    required property var lock
    property Item blurSource: null
    property real absX: 0
    property real absY: 0
    property bool borderless: false
    property bool compactLayout: false

    readonly property bool hasPlayer: Players.active !== null
    readonly property bool hasValidLength: (Players.active?.lengthSupported ?? false) && (Players.active?.length ?? 0) > 0 && (Players.active?.length ?? 0) <= 2147483647
    readonly property real playerProgress: hasValidLength ? Math.max(0, Math.min(1, (Players.active.position % Players.active.length) / Players.active.length)) : 0

    function formatTime(secs: real): string {
        if (!isFinite(secs) || secs < 0)
            return "0:00";
        const total = Math.floor(secs);
        const h = Math.floor(total / 3600);
        const m = Math.floor((total % 3600) / 60);
        const s = (total % 60).toString().padStart(2, "0");
        return h > 0 ? `${h}:${m.toString().padStart(2, "0")}:${s}` : `${m}:${s}`;
    }

    implicitHeight: (compactLayout ? compactColumn.implicitHeight : layout.implicitHeight) + Tokens.padding.large * 2
    radius: Tokens.rounding.extraLarge
    color: Config.lock.useLegacyLayout ? Colours.tPalette.m3surfaceContainer : "transparent"

    Timer {
        running: root.compactLayout && (Players.active?.isPlaying ?? false)
        interval: GlobalConfig.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: Players.active?.positionChanged()
    }

    GlassBackdrop {
        visible: !Config.lock.useLegacyLayout && !root.borderless && root.blurSource !== null
        blurSource: root.blurSource
        absX: root.absX
        absY: root.absY
        radius: root.radius
    }

    ColumnLayout {
        id: compactColumn

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        visible: root.compactLayout

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: trackHeader.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.large
            color: root.hasPlayer
                ? Qt.alpha(Colours.palette.m3primaryContainer, root.borderless ? 0.42 : 0.65)
                : Qt.alpha(Colours.palette.m3surfaceContainerHigh, root.borderless ? 0.35 : 0.56)

            RowLayout {
                id: trackHeader

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                StyledClippingRect {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    radius: Tokens.rounding.medium
                    color: root.hasPlayer ? Qt.alpha(Colours.palette.m3primary, 0.18) : Qt.alpha(Colours.palette.m3surfaceContainerHighest, 0.55)

                    MaterialShape {
                        anchors.centerIn: parent
                        visible: artThumb.status !== Image.Ready
                        implicitSize: 40
                        shape: MaterialShape.Cookie9Sided
                        color: root.hasPlayer ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "music_note"
                            color: root.hasPlayer ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer
                            fontStyle: Tokens.font.icon.medium
                        }
                    }

                    FadeImage {
                        id: artThumb

                        anchors.fill: parent
                        source: Players.getArtUrl(Players.active)
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledRect {
                        implicitWidth: sourceRow.implicitWidth + Tokens.padding.small * 2
                        implicitHeight: sourceRow.implicitHeight + 4
                        radius: Tokens.rounding.full
                        color: root.hasPlayer
                            ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.14)
                            : Qt.alpha(Colours.palette.m3onSurface, 0.10)

                        RowLayout {
                            id: sourceRow

                            anchors.centerIn: parent
                            spacing: 4

                            MaterialIcon {
                                Layout.alignment: Qt.AlignVCenter
                                text: Players.active?.isPlaying ? "graphic_eq" : "album"
                                color: root.hasPlayer ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                text: root.hasPlayer ? (Players.getIdentity(Players.active) || Tr.tr("Media")) : Tr.tr("Media")
                                color: root.hasPlayer ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        animate: true
                        text: (Players.active?.trackTitle ?? Tr.tr("Nothing playing")) || Tr.tr("Unknown track")
                        color: root.hasPlayer ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        font: Tokens.font.title.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        animate: true
                        text: (Players.active?.trackArtist ?? Tr.tr("Try playing some music!")) || Tr.tr("Unknown artist")
                        color: root.hasPlayer ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.78) : Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }
                }
            }
        }

        StyledProgressBar {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            implicitHeight: 5
            value: root.playerProgress
            wavy: Players.active?.isPlaying ?? false
            wavePaused: !(Players.active?.isPlaying ?? false)
            waveFrequency: 6
            waveAmplitude: 0.45
            fgColour: root.hasPlayer ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outline, 0.4)
            bgColour: Qt.alpha(Colours.palette.m3surfaceContainerHighest, 0.45)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: root.hasValidLength
                    ? `${root.formatTime(Players.active.position)} / ${root.formatTime(Players.active.length)}`
                    : (root.hasPlayer ? (Players.active.isPlaying ? Tr.tr("Playing") : Tr.tr("Paused")) : Tr.tr("Idle"))
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.mono.builders.small.build()
                elide: Text.ElideRight
            }

            RowLayout {
                spacing: Tokens.spacing.extraSmall

                IconButton {
                    type: IconButton.Tonal
                    icon: "skip_previous"
                    isRound: true
                    shapeMorph: true
                    disabled: !Players.active?.canGoPrevious
                    onClicked: Players.active?.previous()
                }

                IconButton {
                    icon: Players.active?.isPlaying ? "pause" : "play_arrow"
                    isRound: true
                    shapeMorph: true
                    checked: Players.active?.isPlaying ?? false
                    disabled: !Players.active?.canTogglePlaying
                    implicitWidth: implicitHeight + Tokens.padding.medium
                    onClicked: Players.active?.togglePlaying()
                }

                IconButton {
                    type: IconButton.Tonal
                    icon: "skip_next"
                    isRound: true
                    shapeMorph: true
                    disabled: !Players.active?.canGoNext
                    onClicked: Players.active?.next()
                }
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.extraSmall
        visible: !root.compactLayout

        StyledText {
            Layout.fillWidth: true
            animate: true
            text: (Players.active?.trackTitle ?? Tr.tr("Nothing playing")) || Tr.tr("Unknown track")
            color: Colours.palette.m3primary
            horizontalAlignment: Text.AlignHCenter
            font: Tokens.font.title.medium
            elide: Text.ElideRight
        }

        StyledText {
            Layout.fillWidth: true
            animate: true
            text: (Players.active?.trackArtist ?? Tr.tr("Try playing some music!")) || Tr.tr("Unknown artist")
            color: Colours.palette.m3onSurfaceVariant
            horizontalAlignment: Text.AlignHCenter
            font: Tokens.font.body.small
            elide: Text.ElideRight
        }

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.small

            spacing: Tokens.spacing.extraSmall

            IconButton {
                type: IconButton.Tonal
                icon: "skip_previous"
                isRound: true
                shapeMorph: true
                disabled: !Players.active?.canGoPrevious
                onClicked: Players.active?.previous()
            }

            IconButton {
                icon: Players.active?.isPlaying ? "pause" : "play_arrow"
                isRound: true
                shapeMorph: true
                checked: Players.active?.isPlaying ?? false
                disabled: !Players.active?.canTogglePlaying
                onClicked: Players.active?.togglePlaying()
                implicitWidth: implicitHeight + Tokens.padding.largeIncreased * 2
            }

            IconButton {
                type: IconButton.Tonal
                icon: "skip_next"
                isRound: true
                shapeMorph: true
                disabled: !Players.active?.canGoNext
                onClicked: Players.active?.next()
            }
        }
    }

    GlassRim {
        z: 10
        visible: !root.borderless
        radius: root.radius
        deepBevel: Config.lock.useLegacyLayout
    }
}
