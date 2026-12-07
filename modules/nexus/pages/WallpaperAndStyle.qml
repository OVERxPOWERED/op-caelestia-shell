pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtMultimedia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.images
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Wallpaper & style")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        StyledClippingRect {
            id: wallWrapper

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: {
                const screen = root.nState.screen;
                return implicitHeight / screen.height * screen.width;
            }
            implicitHeight: {
                const screen = root.nState.screen;
                const cWidth = root.cappedWidth;
                return Math.min(Math.round(cWidth * 0.4), cWidth / screen.width * screen.height);
            }

            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.large

            Loader {
                anchors.centerIn: parent
                opacity: Config.background.wallpaperEnabled ? 0 : 1
                active: opacity > 0

                sourceComponent: ColumnLayout {
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "hide_image"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Wallpaper disabled")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.large
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.SlowEffects
                    }
                }
            }

            Item {
                anchors.fill: parent
                opacity: Config.background.wallpaperEnabled ? 1 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.SlowEffects
                    }
                }

                Loader {
                    id: wallIndicatorLoader

                    anchors.centerIn: parent

                    opacity: 0
                    active: opacity > 0

                    sourceComponent: StyledRect {
                        implicitWidth: wallLoadingIndicator.implicitSize + Tokens.padding.largeIncreased * 2
                        implicitHeight: wallLoadingIndicator.implicitSize + Tokens.padding.largeIncreased * 2

                        color: Colours.palette.m3primaryContainer
                        radius: Tokens.rounding.full

                        LoadingIndicator {
                            id: wallLoadingIndicator

                            anchors.centerIn: parent
                            containsIcon: true
                            implicitSize: Math.min(wallWrapper.implicitWidth, wallWrapper.implicitHeight) * 0.4
                        }
                    }

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                Timer {
                    id: wallLoadDebounceTimer

                    interval: 100
                    onTriggered: {
                        if (wallImg.status !== Image.Ready)
                            wallIndicatorLoader.opacity = 1;
                    }
                }

                FadeImage {
                    id: wallImg

                    anchors.fill: parent
                    source: Wallpapers.currentPoster
                    preventInit: wallIndicatorLoader.opacity > 0
                    fadeOutAnim: Anim.DefaultEffects
                    fadeInAnim: Anim.SlowEffects

                    onSourceChanged: wallLoadDebounceTimer.restart()

                    onStatusChanged: {
                        if (status === Image.Ready) {
                            wallLoadDebounceTimer.stop();
                            wallIndicatorLoader.opacity = 0;
                        }
                    }
                }

                Loader {
                    anchors.fill: parent
                    active: Config.background.wallpaperEnabled && Config.background.liveWallpaper.enabled && Wallpapers.currentIsVideo && root.visible

                    sourceComponent: Item {
                        VideoOutput {
                            id: previewVideoOut

                            anchors.fill: parent
                            fillMode: VideoOutput.PreserveAspectCrop
                            opacity: previewPlayer.hasVideo && (previewPlayer.position > 0 || previewPlayer.mediaStatus === MediaPlayer.BufferedMedia) ? 1 : 0

                            Behavior on opacity {
                                Anim {
                                    type: Anim.FastEffects
                                }
                            }
                        }

                        MediaPlayer {
                            id: previewPlayer

                            source: Qt.resolvedUrl(`file://${Wallpapers.current.replace(/#/g, "%23").replace(/\?/g, "%3F")}`)
                            loops: MediaPlayer.Infinite
                            autoPlay: true
                            videoOutput: previewVideoOut
                            audioOutput: null
                        }
                    }
                }

                Loader {
                    anchors.fill: parent
                    active: Config.background.wallpaperEnabled && Config.background.liveWallpaper.enabled && !Wallpapers.currentIsVideo && Images.isAnimatedImageByName(Wallpapers.current) && root.visible

                    sourceComponent: AnimatedImage {
                        anchors.fill: parent
                        source: Qt.resolvedUrl(`file://${Wallpapers.current.replace(/#/g, "%23").replace(/\?/g, "%3F")}`)
                        fillMode: AnimatedImage.PreserveAspectCrop
                        asynchronous: true
                        playing: true
                    }
                }

                StyledRect {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: Tokens.padding.small
                    radius: Tokens.rounding.full
                    color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.88)
                    implicitWidth: modeBadgeRow.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: modeBadgeRow.implicitHeight + Tokens.padding.extraSmall * 2

                    Row {
                        id: modeBadgeRow

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.extraSmall

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Wallpapers.currentIsLive && Config.background.liveWallpaper.enabled ? "motion_photos_on" : "image"
                            color: Colours.palette.m3primary
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Wallpapers.currentIsLive && Config.background.liveWallpaper.enabled ? Tr.tr("Live") : Tr.tr("Static")
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.label.builders.small.weight(Font.Bold).build()
                        }
                    }
                }
            }
        }

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "auto_awesome"
                text: Tr.tr("Themes")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: root.nState.openSubPage(4) // Themes page
            }

            IconTextButton {
                icon: "wallpaper"
                text: Tr.tr("Wallpapers")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                disabled: !Config.background.wallpaperEnabled
                onClicked: root.nState.openSubPage(1) // Wallpaper page
            }

            IconTextButton {
                icon: "palette"
                text: Tr.tr("Colours")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: root.nState.openSubPage(3) // Colours page
            }
        }

        ToggleRow {
            first: true
            text: Tr.tr("Display wallpaper")
            checked: Config.background.wallpaperEnabled
            onToggled: GlobalConfig.background.wallpaperEnabled = checked
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing

            text: Tr.tr("Live wallpaper")
            subtext: Wallpapers.actualLivePath ? Paths.shortenHome(Wallpapers.actualLivePath) : Tr.tr("Choose a video or GIF from Wallpapers")
            disabled: !Config.background.wallpaperEnabled || !Wallpapers.actualLivePath
            checked: Config.background.liveWallpaper.enabled && Wallpapers.liveActive
            onToggled: {
                if (checked) {
                    GlobalConfig.background.liveWallpaper.enabled = true;
                    if (Wallpapers.actualLivePath)
                        Wallpapers.setLiveWallpaper(Wallpapers.actualLivePath);
                } else {
                    Wallpapers.setStaticWallpaper(Wallpapers.actualStaticPath || Wallpapers.fallback);
                }
            }
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing

            text: Tr.tr("Transparency")
            // TRANSLATORS: %1/%2 = opacity values from 0 to 1 for the base surface and layered surfaces
            subtext: Tr.tr("Base %1, layers %2").arg(Colours.transparency.base).arg(Colours.transparency.layers)
            checked: Tokens.transparency.enabled
            onToggled: GlobalConfig.appearance.transparency.enabled = checked
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing

            text: Tr.tr("Dark theme")
            checked: !Colours.light
            onToggled: Colours.setMode(checked ? "dark" : "light")
        }

        NavRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            last: true

            icon: "desktop_windows"
            text: Tr.tr("Desktop & background")
            subtext: Tr.tr("Live wallpaper auto-pause, desktop clock, visualiser & borders")
            onClicked: root.nState.openSubPage(5)
        }
    }
}
