pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils

Item {
    id: root

    required property var content
    required property ScreenState screenState
    required property var panels
    required property real maxHeight
    required property SearchBar search
    required property int padding
    required property int rounding

    readonly property bool showAi: screenState.launcherAiMode
    readonly property bool showStaticWallpapers: !showAi && search.text.startsWith(`${GlobalConfig.launcher.actionPrefix}wallpaper `)
    readonly property bool showLiveWallpapers: !showAi && search.text.startsWith(`${GlobalConfig.launcher.actionPrefix}livewallpaper `)
    readonly property bool showWallpapers: showStaticWallpapers || showLiveWallpapers
    readonly property var currentList: showAi ? null : (showWallpapers ? wallpaperList.item : appList.item) // Can be either ListView or PathView, so can't type properly
    readonly property var aiView: aiChat.item
    property string animState: showAi ? "ai" : (showWallpapers ? "wallpapers" : "apps")

    function switchWallpaperMode(live: bool): void {
        const prefix = GlobalConfig.launcher.actionPrefix;
        const idx = search.text.indexOf(" ");
        const query = idx >= 0 ? search.text.slice(idx + 1) : "";
        search.text = `${prefix}${live ? "livewallpaper" : "wallpaper"} ${query}`;
        search.forceActiveFocus();
    }

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom

    clip: true
    state: animState

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, appList.implicitHeight > 0 ? appList.implicitHeight : empty.implicitHeight)
                appList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "wallpapers"

            PropertyChanges {
                root.implicitWidth: Math.max(root.Tokens.sizes.launcher.itemWidth * 1.2, wallpaperList.implicitWidth, wallModeBar.implicitWidth + root.padding * 2)
                root.implicitHeight: root.Tokens.sizes.launcher.wallpaperHeight + wallModeBar.implicitHeight + root.Tokens.spacing.small
                wallpaperList.active: true
            }
        },
        State {
            name: "ai"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, (root.Tokens.sizes.launcher.itemHeight + root.Tokens.spacing.small) * (root.Config.launcher?.maxShown ?? 7) - root.Tokens.spacing.small)
                aiChat.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        }
    ]

    Behavior on animState {
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 1
                    to: 0
                    type: Anim.FastEffects
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 1
                    to: 0.985
                    type: Anim.FastEffects
                }
            }
            PropertyAction {}
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 0
                    to: 1
                    type: Anim.FastEffects
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 0.985
                    to: 1
                    type: Anim.FastSpatial
                }
            }
        }
    }

    Loader {
        id: appList

        active: false

        anchors.fill: parent

        sourceComponent: AppList {
            objectName: "launcherAppList"

            search: root.search
            screenState: root.screenState
        }
    }

    Row {
        id: wallModeBar

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Tokens.spacing.small
        visible: root.state === "wallpapers"

        IconTextButton {
            icon: "wallpaper"
            text: Tr.tr("Static (%1)").arg(Wallpapers.staticList.length)
            font: Tokens.font.label.large
            isRound: true
            shapeMorph: true
            type: root.showLiveWallpapers ? IconTextButton.Tonal : IconTextButton.Filled
            horizontalPadding: Tokens.padding.large
            verticalPadding: Tokens.padding.small
            onClicked: root.switchWallpaperMode(false)
        }

        IconTextButton {
            icon: "motion_photos_on"
            text: Tr.tr("Live (%1)").arg(Wallpapers.liveList.length)
            font: Tokens.font.label.large
            isRound: true
            shapeMorph: true
            type: root.showLiveWallpapers ? IconTextButton.Filled : IconTextButton.Tonal
            horizontalPadding: Tokens.padding.large
            verticalPadding: Tokens.padding.small
            onClicked: root.switchWallpaperMode(true)
        }
    }

    Loader {
        id: wallpaperList

        asynchronous: true
        active: false

        anchors.top: wallModeBar.bottom
        anchors.topMargin: Tokens.spacing.small
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: WallpaperList {
            objectName: "launcherWallpaperList"

            search: root.search
            screenState: root.screenState
            panels: root.panels
            content: root.content
        }
    }

    Loader {
        id: aiChat

        active: false

        anchors.fill: parent

        sourceComponent: AiChatView {
            objectName: "launcherAiChat"

            screenState: root.screenState
            composer: root.content.aiComposer
            launcher: root.content
        }
    }

    Row {
        id: empty

        visible: root.state !== "ai"
        opacity: root.state !== "ai" && root.currentList?.count === 0 ? 1 : 0
        scale: root.state !== "ai" && root.currentList?.count === 0 ? 1 : 0.5

        spacing: Tokens.spacing.medium
        padding: Tokens.padding.large

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.state === "wallpapers" ? (wallModeBar.implicitHeight + Tokens.spacing.small) / 2 : 0

        MaterialIcon {
            text: root.state === "wallpapers" ? (root.showLiveWallpapers ? "motion_photos_on" : "wallpaper_slideshow") : "manage_search"
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.extraLarge

            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                text: root.state === "wallpapers" ? (root.showLiveWallpapers ? Tr.tr("No live wallpapers found") : Tr.tr("No wallpapers found")) : Tr.tr("No results")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.builders.large.weight(Font.Medium).build()
            }

            StyledText {
                text: {
                    if (root.state !== "wallpapers")
                        return Tr.tr("Try searching for something else");
                    if (root.showLiveWallpapers)
                        return Wallpapers.liveList.length === 0 ? Tr.tr("Try putting some videos or GIFs in %1").arg(Paths.shortenHome(Paths.liveWallsdir)) : Tr.tr("Try searching for something else");
                    return Wallpapers.staticList.length === 0 ? Tr.tr("Try putting some wallpapers in %1").arg(Paths.shortenHome(Paths.wallsdir)) : Tr.tr("Try searching for something else");
                }
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.medium
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on scale {
            Anim {}
        }
    }

    Behavior on implicitWidth {
        enabled: root.screenState.launcher

        Anim {}
    }

    Behavior on implicitHeight {
        enabled: root.screenState.launcher

        Anim {}
    }
}
