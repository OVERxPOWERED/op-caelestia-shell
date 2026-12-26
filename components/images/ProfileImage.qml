import QtQuick
import Caelestia.Images
import qs.utils

/** The user's profile picture. A new picture often has the same path as the old one, so it is loaded again. */
CachingImage {
    id: root

    function restore(): void {
        source = Qt.binding(() => IUtils.urlForPath(path, fillMode));
    }

    path: Paths.profilePic
    cache: false

    Connections {
        function onProfileRevisionChanged(): void {
            root.source = "";
            Qt.callLater(root.restore);
        }

        target: Paths
    }
}
