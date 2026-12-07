pragma Singleton

import Quickshell

Singleton {
    readonly property list<string> validImageTypes: ["jpeg", "png", "webp", "tiff", "svg"]
    readonly property list<string> validImageExtensions: ["jpg", "jpeg", "png", "webp", "tif", "tiff", "svg"]
    readonly property list<string> validVideoExtensions: ["mp4", "webm", "mkv", "mov", "m4v", "avi"]
    readonly property list<string> validAnimatedExtensions: ["gif"]
    readonly property list<string> validLiveExtensions: [...validVideoExtensions, ...validAnimatedExtensions]

    function hasExtension(name: string, extensions: list<string>): bool {
        if (!name)
            return false;
        const lower = name.toLowerCase();
        return extensions.some(ext => lower.endsWith(`.${ext}`));
    }

    function isValidImageByName(name: string): bool {
        return hasExtension(name, validImageExtensions);
    }

    function isVideoByName(name: string): bool {
        return hasExtension(name, validVideoExtensions);
    }

    function isAnimatedImageByName(name: string): bool {
        return hasExtension(name, validAnimatedExtensions);
    }

    function isLiveByName(name: string): bool {
        return hasExtension(name, validLiveExtensions);
    }
}
