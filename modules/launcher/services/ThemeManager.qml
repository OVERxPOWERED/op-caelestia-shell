pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Models
import qs.services
import qs.utils
import ".."

Searcher {
    id: root

    readonly property string themesDir: Quickshell.shellPath("assets/themes")
    // Themes the user added; they live outside the install so a packaged (read-only) install can have them too
    readonly property string userThemesDir: Paths.themes

    function prettyName(folder: string): string {
        return folder.replace(/[_-]+/g, " ").replace(/\b\w/g, c => c.toUpperCase());
    }

    function transformSearch(search: string): string {
        return search.slice(`${GlobalConfig.launcher.actionPrefix}theme `.length);
    }

    function reload(): void {
        themeDirs.path = "";
        themeDirs.path = root.themesDir;
        userThemeDirs.path = "";
        userThemeDirs.path = root.userThemesDir;
        Paths.refreshProfilePic();
    }

    list: [...userThemes.instances, ...themes.instances]
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions
    keys: ["name", "folder"]
    weights: [0.8, 0.2]

    FileSystemModel {
        id: themeDirs

        path: root.themesDir
        filter: FileSystemModel.Dirs
        watchChanges: true
    }

    FileSystemModel {
        id: userThemeDirs

        path: root.userThemesDir
        filter: FileSystemModel.Dirs
        watchChanges: true
    }

    Variants {
        id: themes

        model: themeDirs.entries
        Theme {}
    }

    Variants {
        id: userThemes

        model: userThemeDirs.entries
        Theme {}
    }

    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", root.userThemesDir])

    component Theme: QtObject {
        required property FileSystemEntry modelData
        readonly property string folder: modelData?.name ?? ""
        readonly property string name: root.prettyName(folder)
        readonly property string desc: qsTr("Apply theme assets and wallpaper")
        readonly property string wallpaperPath: modelData ? `${modelData.path}/wallpaper.jpg` : ""
        readonly property string liveWallpaperPath: modelData && CUtils.fileExists(`${modelData.path}/wallpaper.mp4`) ? `${modelData.path}/wallpaper.mp4` : ""
        readonly property string effectiveWallpaperPath: liveWallpaperPath || wallpaperPath

        function onClicked(list: AppList): void {
            list.screenState.launcher = false;
            // The delay lets the launcher close first, or it would be frozen in the old picture
            ThemeSpread.apply(() => {
                GlobalConfig.paths.themeName = folder;
                if (typeof GlobalConfig.save === "function")
                    GlobalConfig.save();
                Wallpapers.setWallpaper(effectiveWallpaperPath);
            }, 320);
        }
    }
}
