pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.utils
import qs.modules.nexus

// Search across apps, open windows, settings, files and the clipboard.
//
// Apps, windows and settings are ready at once. Files and clipboard come from processes a moment
// later and are only ever added at the end, so they cannot move the row that is selected.
Singleton {
    id: root

    readonly property int minLength: 2

    property string lateFor
    property var files: []
    property var clips: []

    // The rows found at once for the last query, so late rows do not rebuild them
    readonly property var memo: ({})

    function find(text: string): var {
        const query = text.trim().toLowerCase();
        const apps = Apps.search(text);
        if (!Features.searchEverything || query.length < minLength || text.startsWith(GlobalConfig.launcher.specialPrefix))
            return apps;

        if (memo.query !== query) {
            const strong = apps.filter(a => a.name.toLowerCase().includes(query));
            const weak = apps.filter(a => !strong.includes(a));
            memo.query = query;
            memo.now = [...strong.slice(0, 5), ...windows(query), ...settings(query), ...weak.slice(0, 3)];
        }
        return lateFor === query ? [...memo.now, ...files, ...clips] : memo.now;
    }

    function windows(query: string): var {
        return Hypr.toplevels.values.filter(t => {
            return `${t.title} ${t.lastIpcObject?.class ?? ""}`.toLowerCase().includes(query);
        }).slice(0, 4).map(t => ({
                    kind: "window",
                    title: t.title,
                    subtitle: t.workspace?.name?.startsWith("special:") ? Tr.tr("On the %1 scratchpad").arg(t.workspace.name.slice(8)) : Tr.tr("On workspace %1").arg(t.workspace?.name ?? "?"),
                    tag: Tr.tr("Window"),
                    image: Icons.getAppIcon(t.lastIpcObject?.class ?? "", "image-missing"),
                    address: t.address
                }));
    }

    function settings(query: string): var {
        return SearchEngine.search(query, PageRegistry.pages.map(p => p.label)).slice(0, 3).map(r => ({
                    kind: "setting",
                    title: r.entry.label,
                    subtitle: r.entry.subtext || [PageRegistry.pages[r.entry.page]?.label, r.entry.subTitle].filter((s, i, a) => s && a.indexOf(s) === i && s !== r.entry.label).join(" › "),
                    tag: Tr.tr("Setting"),
                    icon: PageRegistry.pages[r.entry.page]?.icon ?? "settings",
                    entry: r.entry
                }));
    }

    // Called when the typed text changes. An empty text drops everything that was found.
    function start(text: string): void {
        const query = text.trim().toLowerCase();
        if (query === lateFor && query)
            return;
        debounce.stop();
        proc.running = false;
        if (!Features.searchEverything || query.length < minLength || [GlobalConfig.launcher.specialPrefix, GlobalConfig.launcher.actionPrefix, GlobalConfig.launcher.calcPrefix, GlobalConfig.launcher.aiPrefix].some(p => p && query.startsWith(p))) {
            if (!query) {
                memo.query = "";
                lateFor = "";
                files = [];
                clips = [];
            }
            return;
        }
        debounce.query = query;
        debounce.start();
    }

    function activate(item: var): void {
        switch (item.kind) {
        case "window":
            Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ window = "address:0x${item.address}" })` : `focuswindow address:0x${item.address}`);
            break;
        case "setting":
            WindowFactory.pendingEntry = item.entry;
            WindowFactory.create();
            break;
        case "file":
            Quickshell.execDetached(["xdg-open", item.path]);
            break;
        case "clip":
            Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", item.clipId]);
            break;
        }
    }

    function iconFor(name: string, dir: bool): string {
        if (dir)
            return "folder";
        const ext = name.includes(".") ? name.split(".").pop().toLowerCase() : "";
        const groups = {
            image: "png jpg jpeg webp gif svg avif bmp",
            movie: "mp4 mkv webm mov avi",
            music_note: "mp3 flac ogg opus wav m4a",
            picture_as_pdf: "pdf",
            folder_zip: "zip tar gz xz zst 7z rar",
            code: "py js ts tsx jsx qml cpp hpp c h rs go java kt sh lua html css json toml yaml yml",
            table: "xlsx xls csv ods",
            slideshow: "pptx ppt odp",
            article: "docx doc odt md txt"
        };
        for (const icon in groups)
            if (groups[icon].split(" ").includes(ext))
                return icon;
        return "draft";
    }

    function parse(output: string): void {
        const lines = output.split("\n");
        const query = lines.shift();
        if (query !== debounce.query)
            return;

        const foundFiles = [];
        const foundClips = [];
        for (const line of lines) {
            const [tag, a, b] = [line[0], line.slice(1, line.indexOf("\t", 1)), line.slice(line.indexOf("\t", 1) + 1)];
            if (tag === "C" && b)
                foundClips.push({
                    kind: "clip",
                    clipId: a,
                    title: b.trim(),
                    subtitle: Tr.tr("Copy again"),
                    tag: Tr.tr("Clipboard"),
                    icon: "content_paste"
                });
            else if (tag === "F" && b)
                foundFiles.push({
                    time: Number(a),
                    dir: b.endsWith("/"),
                    path: b.replace(/\/$/, "")
                });
        }

        const now = Date.now() / 1000;
        for (const f of foundFiles) {
            const name = f.path.split("/").pop().toLowerCase();
            const stem = name.replace(/\.[^.]+$/, "");
            // Better name match first, then shallow and recent files
            f.score = (name === query || stem === query ? 60 : name.startsWith(query) ? 35 : 0) - f.path.split("/").length * 4 + Math.max(0, 25 - Math.log2(1 + (now - f.time) / 86400) * 4);
        }
        foundFiles.sort((x, y) => y.score - x.score);

        files = foundFiles.slice(0, 8).map(f => {
            const name = f.path.split("/").pop();
            const icon = iconFor(name, f.dir);
            return {
                kind: "file",
                path: f.path,
                title: name,
                subtitle: Paths.shortenHome(f.path.slice(0, -name.length - 1)) || "/",
                tag: f.dir ? Tr.tr("Folder") : Tr.tr("File"),
                icon: icon,
                image: icon === "image" ? `file://${f.path.split("/").map(encodeURIComponent).join("/")}` : ""
            };
        });
        clips = foundClips;
        lateFor = query;
    }

    Timer {
        id: debounce

        property string query

        interval: 90
        onTriggered: {
            // Words may be separated by anything in the file name
            const pattern = query.split(/\s+/).map(w => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join(".*");
            proc.command = ["sh", "-c", `printf '%s\\n' "$1"
                fd -i -a --color never -t f -t d -E node_modules -E '*.pyc' -E go/pkg -E google-cloud-sdk -E Android/Sdk -- "$2" "$HOME" 2>/dev/null | head -n 1500 | tr '\\n' '\\0' | xargs -0r stat --printf 'F%Y\\t%n\\n' -- 2>/dev/null
                [ \${#1} -ge 3 ] && cliphist list 2>/dev/null | grep -iF -- "$1" | grep -vF '[[ binary data' | head -n 4 | cut -c 1-300 | sed 's/^/C/'
                exit 0`, "sh", query, pattern];
            proc.running = true;
        }
    }

    Process {
        id: proc

        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }
}
