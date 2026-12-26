pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config

Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string pictures: Quickshell.env("XDG_PICTURES_DIR") || `${home}/Pictures`
    readonly property string videos: Quickshell.env("XDG_VIDEOS_DIR") || `${home}/Videos`

    readonly property string data: `${Quickshell.env("XDG_DATA_HOME") || `${home}/.local/share`}/caelestia`
    readonly property string assetsdir: `${data}/assets`
    readonly property string themes: `${Quickshell.env("XDG_DATA_HOME") || `${home}/.local/share`}/op-caelestia/themes`
    readonly property string state: `${Quickshell.env("XDG_STATE_HOME") || `${home}/.local/state`}/caelestia`
    readonly property string cache: `${Quickshell.env("XDG_CACHE_HOME") || `${home}/.cache`}/caelestia`
    readonly property string config: `${Quickshell.env("XDG_CONFIG_HOME") || `${home}/.config`}/caelestia`

    readonly property string imagecache: `${cache}/imagecache`
    readonly property string liveWallThumbCache: `${cache}/livewallthumbs`
    readonly property string notifimagecache: `${imagecache}/notifs`
    readonly property string wallsdir: Quickshell.env("CAELESTIA_WALLPAPERS_DIR") || absolutePath(GlobalConfig.paths.wallpaperDir)
    readonly property string liveWallsdir: Quickshell.env("CAELESTIA_LIVE_WALLPAPERS_DIR") || absolutePath(GlobalConfig.paths.liveWallpaperDir)
    readonly property string recsdir: Quickshell.env("CAELESTIA_RECORDINGS_DIR") || `${videos}/Recordings`
    readonly property string libdir: Quickshell.env("CAELESTIA_LIB_DIR") || "/usr/lib/caelestia"

    property int profileRevision: 0
    // Name of the theme the user picked a profile picture in
    property string profilePickedIn
    readonly property string profilePic: {
        void profileRevision;
        const theme = GlobalConfig.paths.themeName || "Nebula";
        // Picked by hand while this theme was on: that beats the picture the theme brings
        if (profilePickedIn === theme && CUtils.fileExists(`${home}/.face`))
            return `${home}/.face`;
        if (GlobalConfig.paths.profilePic)
            return GlobalConfig.paths.profilePic;
        for (const ext of ["png", "jpg", "jpeg", "webp"]) {
            const bundled = Quickshell.shellPath(`assets/themes/${theme}/profile.${ext}`);
            if (CUtils.fileExists(bundled))
                return bundled;
        }
        return `${home}/.face`;
    }

    function refreshProfilePic(): void {
        profileRevision++;
    }

    // Call after the user has put a new picture at ~/.face
    function profilePicked(): void {
        profilePickedIn = GlobalConfig.paths.themeName || "Nebula";
        profileChoice.setText(profilePickedIn);
        refreshProfilePic();
    }

    function toLocalFile(path: url): string {
        if (!path)
            return "";
        const str = path.toString();
        if (str.startsWith("root:"))
            return Quickshell.shellPath(str.replace(/^root:\/*/, ""));
        path = Qt.resolvedUrl(path);
        return path.toString() ? CUtils.toLocalFile(path) : "";
    }

    function absolutePath(path: string): string {
        if (!path)
            return "";
        if (path.startsWith("root:"))
            return Quickshell.shellPath(path.replace(/^root:\/*/, ""));
        return toLocalFile(path.replace(/~|(\$({?)HOME(}?))+/, home));
    }

    /** The image for an empty notification list: the picked one, or else the picture of the theme. */
    function emptyNotifsPic(picked: string, themed: string): string {
        return absolutePath(!picked || picked === "root:/assets/dino.png" ? themed : picked);
    }

    function shortenHome(path: string): string {
        return path ? path.replace(home, "~") : "";
    }

    FileView {
        id: profileChoice

        path: `${root.state}/profile-choice.txt`
        printErrors: false
        onLoaded: root.profilePickedIn = text().trim()
    }
}
