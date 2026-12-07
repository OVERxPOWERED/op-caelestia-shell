pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Models
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property bool isLiveMode: nState.selectedWallpaperCategoryKind === "live"

    title: {
        const c = nState.selectedWallpaperCategory;
        return c.slice(0, 1).toUpperCase() + c.slice(1);
    }
    isSubPage: true

    GridLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        columns: Config.nexus.wallpapersPerRow
        rowSpacing: Tokens.spacing.medium
        columnSpacing: Tokens.spacing.large

        Repeater {
            model: {
                const src = root.isLiveMode ? Wallpapers.liveList : Wallpapers.staticList;
                const walls = src.filter(w => (root.isLiveMode ? Wallpapers.getLiveCategoryFor(w) : Wallpapers.getCategoryFor(w)) === root.nState.selectedWallpaperCategory).sort((a, b) => a.name.localeCompare(b.name));
                while (walls.length < Config.nexus.wallpapersPerRow)
                    walls.push(null);
                return walls;
            }

            WallItem {
                required property FileSystemEntry modelData

                // Empty placeholders for sizing
                opacity: modelData ? 1 : 0
                enabled: modelData

                source: modelData ? (root.isLiveMode ? Wallpapers.posterFor(modelData.path) : String(modelData.path)) : ""
                text: modelData?.name ?? ""
                isLive: root.isLiveMode && Boolean(modelData)
                badgeText: modelData && Images.isVideoByName(modelData.path) ? "VIDEO" : "GIF"
                isActive: Boolean(modelData && (root.isLiveMode ? (Wallpapers.liveActive && Wallpapers.actualLivePath === modelData.path) : (!Wallpapers.liveActive && Wallpapers.actualStaticPath === modelData.path)))
                onClicked: {
                    if (root.isLiveMode)
                        Wallpapers.setLiveWallpaper(modelData.path);
                    else
                        Wallpapers.setStaticWallpaper(modelData.path);
                    root.nState.closeSubPage();
                    root.nState.closeSubPage();
                }
            }
        }
    }
}
