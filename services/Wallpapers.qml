pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.Models
import qs.services
import qs.utils

Searcher {
    id: root

    readonly property string currentNamePath: `${Paths.state}/wallpaper/path.txt`
    readonly property string liveStatePath: `${Paths.state}/wallpaper/live.json`
    readonly property list<string> smartArg: GlobalConfig.services.smartScheme ? [] : ["--no-smart"]
    readonly property string fallback: Paths.absolutePath(GlobalConfig.paths.defaultWall)

    readonly property alias staticList: wallpapers.entries
    readonly property alias liveList: liveWallpapers.entries

    property bool showPreview: false
    property string previewPath
    property string actualCurrent
    property string actualStaticPath
    property string actualLivePath
    property string actualLivePosterPath
    property bool liveActive: false
    property bool sessionLocked: false
    property bool previewColourLock
    property bool pendingPreviewClear

    property var posterMap: ({})
    property list<string> _posterQueue: []
    property string _pendingLiveForPoster: ""
    property string _activePosterSrc: ""
    property string _activePosterDst: ""
    property bool _pathLoaded: false
    property bool _liveStateLoaded: false

    readonly property string _liveDirReady: {
        CUtils.ensureDir(Paths.liveWallsdir);
        return Paths.liveWallsdir;
    }

    readonly property string effectiveActual: (liveActive && GlobalConfig.background.liveWallpaper.enabled && actualLivePath) ? actualLivePath : (actualStaticPath || actualCurrent)
    readonly property string current: showPreview ? previewPath : effectiveActual
    readonly property bool currentIsVideo: Images.isVideoByName(current)
    readonly property bool currentIsLive: Images.isLiveByName(current)
    readonly property string currentPoster: posterFor(current) || actualStaticPath || fallback

    function getCategoryFor(w: FileSystemEntry): string {
        return getCategoryInDir(w, Paths.wallsdir);
    }

    function getLiveCategoryFor(w: FileSystemEntry): string {
        return getCategoryInDir(w, Paths.liveWallsdir);
    }

    function getCategoryInDir(w: FileSystemEntry, baseDir: string): string {
        if (!w || !baseDir)
            return "";
        let category = w.parentDir.slice(baseDir.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function posterCachePath(path: string): string {
        if (!path)
            return "";
        return `${Paths.liveWallThumbCache}/${Qt.md5(path)}.jpg`;
    }

    function posterFor(path: string): string {
        if (!path)
            return "";
        if (!Images.isVideoByName(path))
            return path;
        if (posterMap[path])
            return posterMap[path];
        const cached = posterCachePath(path);
        if (CUtils.fileExists(cached))
            return cached;
        return "";
    }

    function ensurePoster(path: string): void {
        if (!path || !Images.isVideoByName(path))
            return;

        const cached = posterCachePath(path);
        if (CUtils.fileExists(cached)) {
            if (posterMap[path] !== cached) {
                const next = Object.assign({}, posterMap);
                next[path] = cached;
                posterMap = next;
            }
            if (_pendingLiveForPoster === path) {
                _pendingLiveForPoster = "";
                applyLiveWithPoster(path, cached);
            }
            return;
        }

        if (_activePosterSrc !== path && !_posterQueue.includes(path)) {
            _posterQueue.push(path);
            processNextPoster();
        }
    }

    function processNextPoster(): void {
        if (posterProc.running || _posterQueue.length === 0)
            return;

        const nextPath = _posterQueue[0];
        _posterQueue = _posterQueue.slice(1);
        if (!nextPath || !Images.isVideoByName(nextPath)) {
            processNextPoster();
            return;
        }

        const target = posterCachePath(nextPath);
        if (CUtils.fileExists(target)) {
            const next = Object.assign({}, posterMap);
            next[nextPath] = target;
            posterMap = next;
            if (_pendingLiveForPoster === nextPath) {
                _pendingLiveForPoster = "";
                applyLiveWithPoster(nextPath, target);
            }
            processNextPoster();
            return;
        }

        CUtils.ensureDir(Paths.liveWallThumbCache);
        _activePosterSrc = nextPath;
        _activePosterDst = target;
        posterProc.command = [
            "sh",
            "-c",
            "ffmpeg -y -loglevel error -ss 1 -i \"$1\" -frames:v 1 -q:v 2 \"$2\" 2>/dev/null && [ -s \"$2\" ] || ffmpeg -y -loglevel error -ss 0 -i \"$1\" -frames:v 1 -q:v 2 \"$2\"",
            "poster-extract",
            nextPath,
            target
        ];
        posterProc.running = true;
    }

    function saveLiveState(): void {
        CUtils.ensureDir(`${Paths.state}/wallpaper`);
        liveStateFile.setText(JSON.stringify({
            active: root.liveActive,
            livePath: root.actualLivePath,
            posterPath: root.actualLivePosterPath,
            staticPath: root.actualStaticPath
        }, null, 2));
    }

    function reconcileState(): void {
        if (!_pathLoaded || !_liveStateLoaded)
            return;

        if (liveActive) {
            if (!actualLivePath || (actualCurrent && actualCurrent !== actualLivePosterPath && actualCurrent !== actualLivePath)) {
                liveActive = false;
                actualStaticPath = actualCurrent;
                saveLiveState();
            } else if (Images.isVideoByName(actualLivePath)) {
                ensurePoster(actualLivePath);
            }
        } else {
            actualStaticPath = actualCurrent;
        }
    }

    function applyLiveWithPoster(videoPath: string, posterPath: string): void {
        actualLivePosterPath = posterPath;
        actualCurrent = posterPath;
        saveLiveState();
        Quickshell.execDetached(["caelestia", "wallpaper", "-f", posterPath, ...smartArg]);
    }

    function setRandom(): void {
        liveActive = false;
        saveLiveState();
        Quickshell.execDetached(["caelestia", "wallpaper", "-r", ...smartArg]);
    }

    function setRandomLive(): void {
        const entries = liveWallpapers.entries;
        if (!entries || entries.length === 0)
            return;
        const pool = entries.length > 1 ? entries.filter(e => e.path !== actualLivePath) : entries;
        const pick = pool[Math.floor(Math.random() * pool.length)];
        if (pick)
            setLiveWallpaper(pick.path);
    }

    function setStaticWallpaper(path: string): void {
        if (!path)
            return;
        _pendingLiveForPoster = "";
        // In this order, or the previous still wallpaper would be loaded for a moment
        actualStaticPath = path;
        actualCurrent = path;
        liveActive = false;
        saveLiveState();
        Quickshell.execDetached(["caelestia", "wallpaper", "-f", path, ...smartArg]);
    }

    function setLiveWallpaper(path: string): void {
        if (!path)
            return;
        actualLivePath = path;
        liveActive = true;
        if (!GlobalConfig.background.liveWallpaper.enabled)
            GlobalConfig.background.liveWallpaper.enabled = true;

        if (Images.isVideoByName(path)) {
            const cached = posterFor(path);
            if (cached) {
                _pendingLiveForPoster = "";
                applyLiveWithPoster(path, cached);
            } else {
                _pendingLiveForPoster = path;
                saveLiveState();
                ensurePoster(path);
            }
        } else {
            _pendingLiveForPoster = "";
            actualLivePosterPath = path;
            actualCurrent = path;
            saveLiveState();
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", path, ...smartArg]);
        }
    }

    function setWallpaper(path: string): void {
        if (!path)
            return;
        if (Images.isLiveByName(path))
            setLiveWallpaper(path);
        else
            setStaticWallpaper(path);
    }

    function preview(path: string): void {
        previewPath = path;
        showPreview = true;
        if (Images.isVideoByName(path))
            ensurePoster(path);

        if (Colours.scheme === "dynamic") {
            if (!Images.isVideoByName(path) || posterFor(path))
                getPreviewColoursProc.running = true;
        }
    }

    function stopPreview(): void {
        showPreview = false;
        if (previewColourLock)
            pendingPreviewClear = true;
        else
            Colours.showPreview = false;
    }

    function queryLive(search: string): list<var> {
        return liveSearcher.query(search);
    }

    onPreviewColourLockChanged: {
        if (!previewColourLock && pendingPreviewClear)
            Colours.showPreview = false;
    }

    Component.onCompleted: {
        CUtils.ensureDir(Paths.liveWallsdir);
        CUtils.ensureDir(Paths.liveWallThumbCache);
    }

    list: wallpapers.entries
    key: "relativePath"
    useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    Searcher {
        id: liveSearcher

        list: liveWallpapers.entries
        key: "relativePath"
        useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
        extraOpts: useFuzzy ? ({}) : ({
                forward: false
            })
    }

    IpcHandler {
        function get(): string {
            return root.effectiveActual;
        }

        function set(path: string): void {
            root.setWallpaper(path);
        }

        function list(): string {
            return root.list.map(w => w.path).join("\n");
        }

        target: "wallpaper"
    }

    FileView {
        path: root.currentNamePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let wall = text().trim();
            if (!wall) {
                wall = root.fallback;
                Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
            }
            root.actualCurrent = wall;
            root.previewColourLock = false;
            root._pathLoaded = true;
            root.reconcileState();
        }
        onLoadFailed: {
            root.actualCurrent = root.fallback;
            root.previewColourLock = false;
            root._pathLoaded = true;
            root.reconcileState();
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
        }
    }

    FileView {
        id: liveStateFile

        path: root.liveStatePath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const state = JSON.parse(text());
                root.liveActive = Boolean(state.active);
                root.actualLivePath = String(state.livePath ?? "");
                root.actualLivePosterPath = String(state.posterPath ?? "");
                if (state.staticPath)
                    root.actualStaticPath = String(state.staticPath);
            } catch (e) {
                root.liveActive = false;
            }
            root._liveStateLoaded = true;
            root.reconcileState();
        }
        onLoadFailed: {
            root.liveActive = false;
            root._liveStateLoaded = true;
            root.reconcileState();
        }
    }

    FileSystemModel {
        id: wallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Images
    }

    FileSystemModel {
        id: liveWallpapers

        recursive: true
        path: root._liveDirReady
        filter: FileSystemModel.Files
        nameFilters: Images.validLiveExtensions.map(ext => `*.${ext}`).concat(Images.validLiveExtensions.map(ext => `*.${ext.toUpperCase()}`))
        onEntriesChanged: {
            for (const entry of entries) {
                if (Images.isVideoByName(entry.path))
                    root.ensurePoster(entry.path);
            }
        }
    }

    Process {
        id: posterProc

        onExited: {
            const src = root._activePosterSrc;
            const dst = root._activePosterDst;
            root._activePosterSrc = "";
            root._activePosterDst = "";

            if (src && dst && CUtils.fileExists(dst)) {
                const next = Object.assign({}, root.posterMap);
                next[src] = dst;
                root.posterMap = next;

                if (root._pendingLiveForPoster === src) {
                    root._pendingLiveForPoster = "";
                    root.applyLiveWithPoster(src, dst);
                }
                if (root.showPreview && root.previewPath === src && Colours.scheme === "dynamic")
                    getPreviewColoursProc.running = true;
            }

            root.processNextPoster();
        }
    }

    Process {
        id: getPreviewColoursProc

        command: ["caelestia", "wallpaper", "-p", root.posterFor(root.previewPath) || root.previewPath, ...root.smartArg]
        stdout: StdioCollector {
            onStreamFinished: {
                Colours.load(text, true);
                Colours.showPreview = true;
            }
        }
    }
}
