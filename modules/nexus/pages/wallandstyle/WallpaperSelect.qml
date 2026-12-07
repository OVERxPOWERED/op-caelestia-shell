pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    property string viewMode: "all"

    function buildGridItems(entries, baseDir: string, categoryFn): var {
        const categories = {};
        const list = [];
        for (const w of entries) {
            if (w.parentDir !== baseDir) {
                const category = categoryFn(w);
                if (category && (!(category in categories) || categories[category].name.localeCompare(w.name) > 0))
                    categories[category] = w;
            } else {
                list.push(w);
            }
        }
        list.push(...Object.values(categories));
        list.sort((a, b) => ((a.parentDir === baseDir) - (b.parentDir === baseDir)) || a.name.localeCompare(b.name));
        if (list.length > 0) {
            while (list.length < Config.nexus.wallpapersPerRow)
                list.push(null);
        }
        return list;
    }

    title: Tr.tr("Wallpapers")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "apps"
                text: Tr.tr("All")
                font: Tokens.font.body.medium
                isRound: true
                shapeMorph: true
                type: root.viewMode === "all" ? IconTextButton.Filled : IconTextButton.Tonal
                horizontalPadding: Tokens.padding.large
                verticalPadding: Tokens.padding.small
                onClicked: root.viewMode = "all"
            }

            IconTextButton {
                icon: "motion_photos_on"
                text: Tr.tr("Live (%1)").arg(Wallpapers.liveList.length)
                font: Tokens.font.body.medium
                isRound: true
                shapeMorph: true
                type: root.viewMode === "live" ? IconTextButton.Filled : IconTextButton.Tonal
                horizontalPadding: Tokens.padding.large
                verticalPadding: Tokens.padding.small
                onClicked: root.viewMode = "live"
            }

            IconTextButton {
                icon: "wallpaper"
                text: Tr.tr("Static (%1)").arg(Wallpapers.staticList.length)
                font: Tokens.font.body.medium
                isRound: true
                shapeMorph: true
                type: root.viewMode === "static" ? IconTextButton.Filled : IconTextButton.Tonal
                horizontalPadding: Tokens.padding.large
                verticalPadding: Tokens.padding.small
                onClicked: root.viewMode = "static"
            }
        }

        // Live wallpapers displayer
        StyledRect {
            Layout.fillWidth: true
            visible: root.viewMode !== "static"
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.m3surfaceContainerLow
            border.width: 1
            border.color: Wallpapers.liveActive ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
            implicitHeight: liveCol.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: liveCol

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "motion_photos_on"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.large
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            text: Tr.tr("Live wallpapers")
                            font: Tokens.font.title.medium
                            color: Colours.palette.m3onSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Paths.shortenHome(Paths.liveWallsdir)
                            font: Tokens.font.label.medium
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideMiddle
                        }
                    }

                    IconTextButton {
                        icon: "video_library"
                        text: Tr.tr("Browse")
                        font: Tokens.font.body.medium
                        isRound: true
                        shapeMorph: true
                        type: IconTextButton.Tonal
                        horizontalPadding: Tokens.padding.large
                        verticalPadding: Tokens.padding.small
                        onClicked: liveBrowseDialog.open()

                        FileDialog {
                            id: liveBrowseDialog

                            title: Tr.tr("Select a live wallpaper")
                            cwd: ["Home", "Pictures"]
                            filterLabel: Tr.tr("Video & GIF files")
                            filters: Images.validLiveExtensions
                            onAccepted: path => {
                                Wallpapers.setLiveWallpaper(path);
                                root.nState.closeSubPage();
                            }
                        }
                    }

                    IconTextButton {
                        icon: "shuffle"
                        text: Tr.tr("Random")
                        font: Tokens.font.body.medium
                        isRound: true
                        shapeMorph: true
                        type: IconTextButton.Tonal
                        disabled: Wallpapers.liveList.length === 0
                        horizontalPadding: Tokens.padding.large
                        verticalPadding: Tokens.padding.small
                        onClicked: {
                            Wallpapers.setRandomLive();
                            root.nState.closeSubPage();
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    visible: liveWalls.count > 0

                    columns: Config.nexus.wallpapersPerRow
                    rowSpacing: Tokens.spacing.medium
                    columnSpacing: Tokens.spacing.large

                    Repeater {
                        id: liveWalls

                        model: root.buildGridItems(Wallpapers.liveList, Paths.liveWallsdir, w => Wallpapers.getLiveCategoryFor(w))

                        WallItem {
                            required property FileSystemEntry modelData

                            readonly property bool isCategory: Boolean(modelData && modelData.parentDir !== Paths.liveWallsdir)

                            opacity: modelData ? 1 : 0
                            enabled: modelData

                            source: modelData ? Wallpapers.posterFor(modelData.path) : ""
                            isLive: Boolean(modelData && !isCategory)
                            badgeText: modelData && Images.isVideoByName(modelData.path) ? "VIDEO" : "GIF"
                            isActive: Boolean(modelData && !isCategory && Wallpapers.liveActive && Wallpapers.actualLivePath === modelData.path)
                            text: {
                                if (!modelData)
                                    return "";
                                if (isCategory) {
                                    const category = Wallpapers.getLiveCategoryFor(modelData);
                                    return category.slice(0, 1).toUpperCase() + category.slice(1);
                                }
                                return modelData.name;
                            }
                            onClicked: {
                                if (isCategory) {
                                    root.nState.selectedWallpaperCategory = Wallpapers.getLiveCategoryFor(modelData);
                                    root.nState.selectedWallpaperCategoryKind = "live";
                                    root.nState.openSubPage(2); // Category page
                                } else {
                                    Wallpapers.setLiveWallpaper(modelData.path);
                                    root.nState.closeSubPage();
                                }
                            }
                        }
                    }
                }

                Loader {
                    Layout.fillWidth: true

                    asynchronous: true
                    active: liveWalls.count === 0
                    visible: active

                    sourceComponent: StyledRect {
                        color: Colours.tPalette.m3surfaceContainer
                        radius: Tokens.rounding.large
                        implicitHeight: noLiveLayout.implicitHeight + Tokens.padding.extraLarge * 2

                        ColumnLayout {
                            id: noLiveLayout

                            anchors.centerIn: parent
                            width: parent.width - Tokens.padding.large * 2
                            spacing: Tokens.spacing.extraSmall

                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "movie"
                                color: Colours.palette.m3outline
                                fontStyle: Tokens.font.icon.extraLarge
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Tr.tr("No live wallpapers found")
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.title.small
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: Tr.tr("Put .mp4, .webm, .mkv, .mov, or .gif files in %1, or click Browse.").arg(Paths.shortenHome(Paths.liveWallsdir))
                                color: Colours.palette.m3outline
                                font: Tokens.font.body.small
                            }
                        }
                    }
                }
            }
        }

        // Static wallpapers displayer
        StyledRect {
            Layout.fillWidth: true
            visible: root.viewMode !== "live"
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.m3surfaceContainerLow
            border.width: 1
            border.color: !Wallpapers.liveActive ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
            implicitHeight: staticCol.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: staticCol

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "wallpaper"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.large
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            text: Tr.tr("Static wallpapers")
                            font: Tokens.font.title.medium
                            color: Colours.palette.m3onSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Paths.shortenHome(Paths.wallsdir)
                            font: Tokens.font.label.medium
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideMiddle
                        }
                    }

                    IconTextButton {
                        icon: "photo_library"
                        text: Tr.tr("Browse")
                        font: Tokens.font.body.medium
                        isRound: true
                        shapeMorph: true
                        type: IconTextButton.Tonal
                        horizontalPadding: Tokens.padding.large
                        verticalPadding: Tokens.padding.small
                        onClicked: browseDialog.open()

                        FileDialog {
                            id: browseDialog

                            title: Tr.tr("Select an image")
                            filterLabel: Tr.tr("Image files")
                            filters: Images.validImageExtensions
                            onAccepted: path => {
                                Wallpapers.setStaticWallpaper(path);
                                root.nState.closeSubPage();
                            }
                        }
                    }

                    IconTextButton {
                        icon: "shuffle"
                        text: Tr.tr("Random")
                        font: Tokens.font.body.medium
                        isRound: true
                        shapeMorph: true
                        type: IconTextButton.Tonal
                        horizontalPadding: Tokens.padding.large
                        verticalPadding: Tokens.padding.small
                        onClicked: {
                            Wallpapers.setRandom();
                            root.nState.closeSubPage();
                        }
                    }
                }

                WallItem {
                    imgHeight: Math.round(width * 0.28)
                    radius: Tokens.rounding.large
                    source: Quickshell.shellPath("assets/wallpaper.webp")
                    text: Tr.tr("Featured wallpaper")
                    fillLabel: false
                    isActive: !Wallpapers.liveActive && Wallpapers.actualStaticPath === Quickshell.shellPath("assets/wallpaper.webp")
                    onClicked: {
                        Wallpapers.setStaticWallpaper(Quickshell.shellPath("assets/wallpaper.webp"));
                        root.nState.closeSubPage();
                    }
                }

                StyledText {
                    Layout.topMargin: Tokens.spacing.small
                    text: Tr.tr("Local wallpapers")
                    font: Tokens.font.title.small
                }

                GridLayout {
                    Layout.fillWidth: true
                    visible: localWalls.count > 0

                    columns: Config.nexus.wallpapersPerRow
                    rowSpacing: Tokens.spacing.medium
                    columnSpacing: Tokens.spacing.large

                    Repeater {
                        id: localWalls

                        model: root.buildGridItems(Wallpapers.staticList, Paths.wallsdir, w => Wallpapers.getCategoryFor(w))

                        WallItem {
                            required property FileSystemEntry modelData

                            readonly property bool isCategory: Boolean(modelData && modelData.parentDir !== Paths.wallsdir)

                            // Empty placeholders for sizing
                            opacity: modelData ? 1 : 0
                            enabled: modelData

                            source: String(modelData?.path ?? "")
                            isActive: Boolean(modelData && !isCategory && !Wallpapers.liveActive && Wallpapers.actualStaticPath === modelData.path)
                            text: {
                                if (!modelData)
                                    return "";

                                if (isCategory) {
                                    const category = Wallpapers.getCategoryFor(modelData);
                                    return category.slice(0, 1).toUpperCase() + category.slice(1);
                                }
                                return modelData.name;
                            }
                            onClicked: {
                                if (isCategory) {
                                    root.nState.selectedWallpaperCategory = Wallpapers.getCategoryFor(modelData);
                                    root.nState.selectedWallpaperCategoryKind = "static";
                                    root.nState.openSubPage(2); // Category page
                                } else {
                                    Wallpapers.setStaticWallpaper(modelData.path);
                                    root.nState.closeSubPage();
                                }
                            }
                        }
                    }
                }

                Loader {
                    Layout.fillWidth: true

                    asynchronous: true
                    active: localWalls.count === 0
                    visible: active

                    sourceComponent: StyledRect {
                        color: Colours.tPalette.m3surfaceContainer
                        radius: Tokens.rounding.large
                        implicitHeight: noWallsLayout.implicitHeight + Tokens.padding.extraLarge * 2

                        ColumnLayout {
                            id: noWallsLayout

                            anchors.centerIn: parent
                            spacing: Tokens.spacing.extraSmall

                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "hide_image"
                                color: Colours.palette.m3outline
                                fontStyle: Tokens.font.icon.extraLarge
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Tr.tr("No local wallpapers found")
                                color: Colours.palette.m3outline
                                font: Tokens.font.title.small
                            }
                        }
                    }
                }
            }
        }
    }
}
