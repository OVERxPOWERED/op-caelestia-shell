pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.filedialog
import qs.components.images
import qs.services
import qs.utils

Item {
    id: root

    property ShellScreen screen: (QsWindow.window as QsWindow)?.screen ?? null
    property string source: Wallpapers.current
    property Item current
    property bool completed
    property string shownOn

    readonly property HyprlandMonitor monitor: root.screen ? Hypr.monitorFor(root.screen) : null
    readonly property var activeWs: monitor?.activeWorkspace ?? null
    readonly property string specialWsName: monitor?.lastIpcObject?.specialWorkspace?.name ?? ""
    readonly property var specialWs: specialWsName ? Hypr.workspaces.values.find(w => w.name === specialWsName) ?? null : null

    readonly property bool hasOpenWindow: {
        if (!Config.background.liveWallpaper.pauseOnWindow)
            return false;

        const includeFloating = Config.background.liveWallpaper.pauseOnFloating;
        const checkWs = ws => {
            if (!ws)
                return false;
            const toplevels = Hypr.toplevelsForWs(ws);
            if (includeFloating)
                return toplevels.length > 0;
            return toplevels.some(t => !t.lastIpcObject?.floating);
        };
        return checkWs(activeWs) || checkWs(specialWs);
    }

    readonly property bool pausedByBattery: Config.background.liveWallpaper.pauseOnBattery && UPower.onBattery
    readonly property bool pausedByPowerSaver: (Config.background.liveWallpaper.pauseOnPowerSaver ?? true) && PowerProfiles.profile === PowerProfile.PowerSaver
    readonly property bool shouldPlay: Config.background.liveWallpaper.enabled
        && !hasOpenWindow
        && !pausedByBattery
        && !pausedByPowerSaver
        && !GameMode.enabled
        && !Wallpapers.sessionLocked

    function createWallpaperItem(path: string): Item {
        if (Images.isVideoByName(path))
            return videoComp.createObject(this, {
                path: path
            });
        if (Images.isAnimatedImageByName(path))
            return gifComp.createObject(this, {
                path: path
            });
        return imgComp.createObject(this, {
            path: path
        });
    }

    // Under the frozen picture of ThemeSpread nobody sees a fade, it would only take time
    function reveal(item: Item, fade: Anim): void {
        if (ThemeSpread.active)
            item.opacity = 1;
        else
            fade.start();
        // One that was replaced while it was loading does not count
        if (item.path !== source)
            return;
        shownOn = screen?.name ?? "";
        ThemeSpread.wallpaperShown(shownOn, source);
    }

    onSourceChanged: {
        if (!source)
            current = null;
        else
            current = createWallpaperItem(source);
    }

    Component.onCompleted: {
        if (source)
            Qt.callLater(() => {
                current = createWallpaperItem(source);
                completed = true;
            });
        else
            completed = true;
    }

    Component.onDestruction: ThemeSpread.wallpaperGone(shownOn)

    Loader {
        asynchronous: true
        anchors.fill: parent

        active: root.completed && !root.source

        sourceComponent: StyledRect {
            color: Colours.palette.m3surfaceContainer

            Row {
                anchors.centerIn: parent
                spacing: Tokens.spacing.largeIncreased

                MaterialIcon {
                    text: "sentiment_stressed"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(5).build()
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.small

                    StyledText {
                        text: Tr.tr("Wallpaper missing?")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.builders.large.size(28 * 2).weight(Font.Bold).build()
                    }

                    StyledRect {
                        implicitWidth: selectWallText.implicitWidth + Tokens.padding.extraLargeIncreased
                        implicitHeight: selectWallText.implicitHeight + Tokens.padding.small

                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primary

                        FileDialog {
                            id: dialog

                            title: Tr.tr("Select a wallpaper")
                            filterLabel: Tr.tr("Image files")
                            filters: Images.validImageExtensions
                            onAccepted: path => Wallpapers.setWallpaper(path)
                        }

                        StateLayer {
                            radius: parent.radius
                            color: Colours.palette.m3onPrimary
                            onClicked: dialog.open()
                        }

                        StyledText {
                            id: selectWallText

                            anchors.centerIn: parent

                            text: Tr.tr("Set it now!")
                            color: Colours.palette.m3onPrimary
                            font: Tokens.font.body.large
                        }
                    }
                }
            }
        }
    }

    Component {
        id: imgComp

        CachingImage {
            id: img

            readonly property bool isReady: status === Image.Ready

            anchors.fill: parent

            opacity: 0

            onStatusChanged: {
                if (status === Image.Ready)
                    root.reveal(img, anim);
            }

            Anim on opacity {
                id: anim

                type: Anim.SlowEffects
                running: false
                from: 0
                to: 1
            }

            Timer {
                running: root.current !== img && (root.current?.isReady ?? true)
                interval: anim.duration
                onTriggered: img.destroy()
            }
        }
    }

    Component {
        id: gifComp

        AnimatedImage {
            id: gif

            required property string path
            readonly property bool isReady: status === AnimatedImage.Ready

            anchors.fill: parent
            source: Qt.resolvedUrl(`file://${path.replace(/#/g, "%23").replace(/\?/g, "%3F")}`)
            fillMode: AnimatedImage.PreserveAspectCrop
            asynchronous: true
            playing: root.current === gif && root.shouldPlay
            opacity: 0

            onStatusChanged: {
                if (status === AnimatedImage.Ready)
                    root.reveal(gif, gifAnim);
            }

            Anim on opacity {
                id: gifAnim

                type: Anim.SlowEffects
                running: false
                from: 0
                to: 1
            }

            Timer {
                running: root.current !== gif && (root.current?.isReady ?? true)
                interval: gifAnim.duration
                onTriggered: gif.destroy()
            }
        }
    }

    Component {
        id: videoComp

        Item {
            id: vidRoot

            required property string path
            readonly property string posterPath: Wallpapers.posterFor(path) || Wallpapers.actualStaticPath || Wallpapers.fallback
            readonly property bool isCurrent: root.current === vidRoot
            readonly property bool activeShouldPlay: isCurrent && root.shouldPlay
            readonly property bool isReady: posterImg.status === Image.Ready || (player.hasVideo && player.playbackState !== MediaPlayer.StoppedState)
            property bool hasStarted: false

            function syncPlayback(): void {
                if (activeShouldPlay) {
                    pauseRamp.stop();
                    if (!hasStarted)
                        hasStarted = true;
                    if (Config.background.liveWallpaper.smoothTransition) {
                        if (player.playbackState !== MediaPlayer.PlayingState)
                            player.playbackRate = 0.15;
                        player.play();
                        playRamp.from = player.playbackRate;
                        playRamp.restart();
                    } else {
                        playRamp.stop();
                        player.playbackRate = 1.0;
                        player.play();
                    }
                } else {
                    playRamp.stop();
                    if (player.playbackState === MediaPlayer.PlayingState) {
                        if (Config.background.liveWallpaper.smoothTransition) {
                            pauseRamp.from = player.playbackRate;
                            pauseRamp.restart();
                        } else {
                            pauseRamp.stop();
                            player.pause();
                            player.playbackRate = 1.0;
                        }
                    } else {
                        pauseRamp.stop();
                        if (player.playbackState !== MediaPlayer.StoppedState)
                            player.pause();
                        player.playbackRate = 1.0;
                    }
                }
            }

            anchors.fill: parent
            opacity: 0

            onIsReadyChanged: {
                if (isReady && !vidFadeIn.running && opacity === 0)
                    root.reveal(vidRoot, vidFadeIn);
            }

            onActiveShouldPlayChanged: syncPlayback()

            Component.onCompleted: {
                if (isReady)
                    root.reveal(vidRoot, vidFadeIn);
                syncPlayback();
            }

            CachingImage {
                id: posterImg

                anchors.fill: parent
                path: vidRoot.posterPath
            }

            VideoOutput {
                id: videoOut

                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
                opacity: vidRoot.hasStarted && player.hasVideo && (player.position > 0 || player.mediaStatus === MediaPlayer.BufferedMedia) ? 1 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }

            MediaPlayer {
                id: player

                source: Qt.resolvedUrl(`file://${vidRoot.path.replace(/#/g, "%23").replace(/\?/g, "%3F")}`)
                loops: MediaPlayer.Infinite
                videoOutput: videoOut
                audioOutput: null

                onPlaybackStateChanged: {
                    if (playbackState === MediaPlayer.PlayingState && !vidRoot.activeShouldPlay && !pauseRamp.running)
                        vidRoot.syncPlayback();
                }
            }

            NumberAnimation {
                id: playRamp

                target: player
                property: "playbackRate"
                to: 1.0
                duration: Config.background.liveWallpaper.transitionDuration
                easing.type: Easing.OutCubic
            }

            NumberAnimation {
                id: pauseRamp

                target: player
                property: "playbackRate"
                to: 0.15
                duration: Config.background.liveWallpaper.transitionDuration
                easing.type: Easing.OutCubic
                onFinished: {
                    if (!vidRoot.activeShouldPlay) {
                        player.pause();
                        player.playbackRate = 1.0;
                    }
                }
            }

            Anim on opacity {
                id: vidFadeIn

                type: Anim.SlowEffects
                running: false
                from: 0
                to: 1
            }

            Timer {
                running: !vidRoot.isCurrent && (root.current?.isReady ?? true)
                interval: vidFadeIn.duration
                onTriggered: {
                    player.stop();
                    vidRoot.destroy();
                }
            }
        }
    }
}
