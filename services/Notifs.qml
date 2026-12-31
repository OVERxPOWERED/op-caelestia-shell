pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Services.SystemTray
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components.misc
import qs.services
import qs.utils

Singleton {
    id: root

    property list<NotifData> list: []
    readonly property list<NotifData> notClosed: list.filter(n => !n.closed)
    readonly property list<NotifData> popups: list.filter(n => n.popup)
    property alias dnd: props.dnd

    property bool loaded
    property var appRules: ({})
    property list<var> knownApps: []

    readonly property var appAliases: ({
            discord: ["discord", "vesktop", "equibop", "webcord", "legcord", "armcord"],
            vesktop: ["vesktop", "discord", "equibop", "webcord"],
            equibop: ["equibop", "discord", "vesktop", "webcord"],
            whatsie: ["whatsie", "com.ktechpit.whatsie", "whatsapp", "whatsapp-for-linux", "zapzap", "wasistlos"],
            whatsapp: ["whatsapp", "whatsie", "com.ktechpit.whatsie", "whatsapp-for-linux", "zapzap", "wasistlos"],
            agy: ["agy", "antigravity", "antigravity-ide"],
            antigravity: ["antigravity", "antigravity-ide", "agy"],
            "antigravity cli": ["agy", "antigravity", "antigravity-ide"]
        })
    readonly property var terminalApps: ["foot", "kitty", "alacritty", "wezterm", "ghostty", "konsole", "gnome-terminal"]
    readonly property var ignoredGenericNames: ["shell", "notify-send", "caelestia", "caelestia-cli", "system"]

    function normalizeId(s: string): string {
        return (s ?? "").trim().toLowerCase().replace(/\.desktop$/, "");
    }

    function normalizeAddr(addr: string): string {
        const s = (addr ?? "").trim().toLowerCase();
        return s.startsWith("0x") ? s.slice(2) : s;
    }

    function isTerminalName(name: string): bool {
        return terminalApps.includes(normalizeId(name));
    }

    function addUniqueCandidate(list: var, value: string): void {
        const norm = normalizeId(value);
        if (norm && !ignoredGenericNames.includes(norm) && !list.includes(norm))
            list.push(norm);
    }

    function resolveDesktopEntry(notif: var): var {
        const de = (notif?.desktopEntry ?? "").trim();
        if (de) {
            const exact = DesktopEntries.byId(de) ?? DesktopEntries.heuristicLookup(de);
            if (exact)
                return exact;
        }
        const appName = (notif?.appName ?? "").trim();
        if (appName && !isTerminalName(appName)) {
            const byName = DesktopEntries.heuristicLookup(appName);
            if (byName)
                return byName;
        }
        const appIcon = (notif?.appIcon ?? "").trim();
        if (appIcon && !isTerminalName(appIcon)) {
            const byIcon = DesktopEntries.heuristicLookup(appIcon);
            if (byIcon)
                return byIcon;
        }
        return null;
    }

    function getNotifCandidates(notif: var): var {
        const candidates = [];
        addUniqueCandidate(candidates, notif?.desktopEntry ?? "");
        const entry = resolveDesktopEntry(notif);
        if (entry) {
            addUniqueCandidate(candidates, entry.id ?? "");
            addUniqueCandidate(candidates, entry.startupClass ?? "");
            addUniqueCandidate(candidates, entry.name ?? "");
        }
        addUniqueCandidate(candidates, notif?.appIcon ?? "");
        addUniqueCandidate(candidates, notif?.appName ?? "");

        const expanded = [...candidates];
        for (const c of candidates) {
            const aliases = appAliases[c];
            if (aliases) {
                for (const alias of aliases)
                    addUniqueCandidate(expanded, alias);
            }
        }
        return expanded;
    }

    function isWhatsAppNotif(notif: var): bool {
        return getNotifCandidates(notif).some(c => c.includes("whatsie") || c.includes("whatsapp"));
    }

    function findToplevelForNotif(notif: var): var {
        const toplevels = Hypr.toplevels.values.filter(t => t && (t.lastIpcObject?.mapped ?? true));
        if (toplevels.length === 0)
            return null;

        if (notif?.sourceAddress) {
            const targetAddr = normalizeAddr(notif.sourceAddress);
            const byAddr = toplevels.find(t => normalizeAddr(t.address) === targetAddr);
            if (byAddr)
                return byAddr;
        }

        if ((notif?.sourcePid ?? 0) > 0) {
            const byPid = toplevels.find(t => t.lastIpcObject?.pid === notif.sourcePid);
            if (byPid)
                return byPid;
        }

        const appLower = normalizeId(notif?.appName ?? "");
        const textBlob = `${notif?.summary ?? ""} ${notif?.body ?? ""}`.toLowerCase();
        const isTerminal = isTerminalName(appLower);

        if ((isTerminal || !appLower) && (textBlob.includes("antigravity") || textBlob.includes("agy"))) {
            const activeAddr = normalizeAddr(Hypr.activeToplevel?.address ?? "");
            const termToplevels = toplevels.filter(t => {
                const cls = normalizeId(t.lastIpcObject?.class ?? "");
                const initCls = normalizeId(t.lastIpcObject?.initialClass ?? "");
                return !appLower || cls === appLower || initCls === appLower;
            }).sort((a, b) => {
                const aFocused = normalizeAddr(a.address) === activeAddr ? 1 : 0;
                const bFocused = normalizeAddr(b.address) === activeAddr ? 1 : 0;
                return aFocused - bFocused;
            });

            const termPids = termToplevels.map(t => t.lastIpcObject?.pid ?? 0).filter(p => p > 0);
            const matchedPid = Hypr.extras.findWindowByDescendantProcess(termPids, ["agy", "antigravity"]);
            if (matchedPid > 0) {
                const byDesc = termToplevels.find(t => t.lastIpcObject?.pid === matchedPid);
                if (byDesc)
                    return byDesc;
            }
        }

        const candidates = getNotifCandidates(notif);
        if (candidates.length > 0) {
            const pickMatch = matches => {
                if (notif?.sourceWorkspace) {
                    const sameWs = matches.find(t => t.workspace?.name === notif.sourceWorkspace);
                    if (sameWs)
                        return sameWs;
                }
                const activeAddr = normalizeAddr(Hypr.activeToplevel?.address ?? "");
                return matches.find(t => t.workspace?.name?.startsWith("special:"))
                    ?? matches.find(t => normalizeAddr(t.address) !== activeAddr)
                    ?? matches[0];
            };

            const exactMatches = toplevels.filter(t => {
                const cls = normalizeId(t.lastIpcObject?.class ?? "");
                const initCls = normalizeId(t.lastIpcObject?.initialClass ?? "");
                return candidates.some(c => cls === c || initCls === c);
            });
            if (exactMatches.length > 0)
                return pickMatch(exactMatches);

            const fuzzyMatches = toplevels.filter(t => {
                const cls = normalizeId(t.lastIpcObject?.class ?? "");
                const initCls = normalizeId(t.lastIpcObject?.initialClass ?? "");
                return candidates.some(c => c.length >= 4 && (cls.includes(c) || initCls.includes(c)));
            });
            if (fuzzyMatches.length > 0)
                return pickMatch(fuzzyMatches);
        }

        if (appLower.length >= 3 && !isTerminal && !ignoredGenericNames.includes(appLower)) {
            const titleMatch = toplevels.find(t => (t.title ?? "").toLowerCase().includes(appLower));
            if (titleMatch)
                return titleMatch;
        }

        return null;
    }

    function focusToplevel(toplevel: var): void {
        if (!toplevel)
            return;

        const rawAddr = toplevel.address ?? "";
        const addr = rawAddr.startsWith("0x") ? rawAddr : `0x${rawAddr}`;
        const wsName = toplevel.workspace?.name ?? "";
        const wsId = toplevel.workspace?.id;
        const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";

        if (wsName.startsWith("special:")) {
            if (focusedSpecial !== wsName)
                Hypr.toggleSpecial(Hypr.trimWsName(wsName));
        } else {
            if (focusedSpecial.startsWith("special:"))
                Hypr.toggleSpecial(Hypr.trimWsName(focusedSpecial));

            const targetWs = wsId !== undefined && wsId > 0 ? wsId : wsName;
            if (targetWs !== "" && targetWs !== undefined)
                Hypr.focusWorkspace(targetWs);
        }

        if (rawAddr) {
            Hypr.dispatch(Hypr.usingLua
                ? `hl.dsp.focus({ window = "address:${addr}" })`
                : `focuswindow address:${addr}`);
        }
    }

    function findTrayItemForNotif(notif: var): var {
        const candidates = getNotifCandidates(notif);
        if (candidates.length === 0)
            return null;

        for (const item of SystemTray.items.values) {
            if (!item)
                continue;
            const id = normalizeId(item.id ?? "");
            const title = normalizeId(item.title ?? "");
            const tip = normalizeId(item.tooltipTitle ?? "");
            const icon = normalizeId(item.iconName ?? "");
            if (candidates.some(c => (id && (id === c || id.includes(c)))
                || (title && (title === c || title.includes(c)))
                || (tip && tip === c)
                || (icon && icon === c))) {
                return item;
            }
        }
        return null;
    }

    function snapshotNotif(notif: var): var {
        return {
            appName: notif?.appName ?? "",
            appIcon: notif?.appIcon ?? "",
            desktopEntry: notif?.desktopEntry ?? "",
            summary: notif?.summary ?? "",
            body: notif?.body ?? "",
            sourceAddress: notif?.sourceAddress ?? "",
            sourcePid: notif?.sourcePid ?? 0,
            sourceWorkspace: notif?.sourceWorkspace ?? ""
        };
    }

    function restoreMinimizedOrLaunch(snapshot: var, scheduleFollowup: bool): void {
        if (isWhatsAppNotif(snapshot) && CUtils.findExecutable("whatsie")) {
            Quickshell.execDetached(["whatsie", "--show-window"]);
            if (scheduleFollowup) {
                restoreCheckTimer.pendingNotif = snapshot;
                restoreCheckTimer.triedFallback = true;
                restoreCheckTimer.interval = 250;
                restoreCheckTimer.restart();
            }
            return;
        }

        const trayItem = findTrayItemForNotif(snapshot);
        if (trayItem) {
            trayItem.activate();
            if (scheduleFollowup) {
                restoreCheckTimer.pendingNotif = snapshot;
                restoreCheckTimer.triedFallback = true;
                restoreCheckTimer.interval = 250;
                restoreCheckTimer.restart();
            }
            return;
        }

        if (snapshot?.sourceWorkspace?.startsWith("special:")) {
            const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";
            if (focusedSpecial !== snapshot.sourceWorkspace)
                Hypr.toggleSpecial(Hypr.trimWsName(snapshot.sourceWorkspace));
            return;
        }

        if (!isTerminalName(snapshot?.appName ?? "")) {
            const entry = resolveDesktopEntry(snapshot);
            if (entry && !entry.runInTerminal) {
                entry.execute();
                if (scheduleFollowup) {
                    restoreCheckTimer.pendingNotif = snapshot;
                    restoreCheckTimer.triedFallback = true;
                    restoreCheckTimer.interval = 400;
                    restoreCheckTimer.restart();
                }
                return;
            }
        }

        if (snapshot?.sourceWorkspace) {
            const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";
            if (focusedSpecial.startsWith("special:"))
                Hypr.toggleSpecial(Hypr.trimWsName(focusedSpecial));
            Hypr.focusWorkspace(snapshot.sourceWorkspace);
        }
    }

    function activate(notif: NotifData, dismissPopup = true): void {
        if (!notif || notif.closed)
            return;

        if (dismissPopup)
            notif.popup = false;

        const snapshot = snapshotNotif(notif);
        const action = notif.openAction;
        const canInvoke = Boolean(action && typeof action.invoke === "function");
        const toplevel = findToplevelForNotif(snapshot);

        if (toplevel) {
            if (canInvoke)
                action.invoke();
            focusToplevel(toplevel);
            return;
        }

        if (canInvoke) {
            action.invoke();
            restoreCheckTimer.pendingNotif = snapshot;
            restoreCheckTimer.triedFallback = false;
            restoreCheckTimer.interval = 220;
            restoreCheckTimer.restart();
            return;
        }

        restoreMinimizedOrLaunch(snapshot, true);
    }

    function hasFullscreen(): bool {
        for (const monitor of Hypr.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }

    function shouldShowPopup(): bool {
        if (props.dnd || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        return true;
    }

    function isAppEnabled(appName: string): bool {
        if (!appName)
            return true;
        const rule = root.appRules[appName];
        return rule ? rule.enabled !== false : true;
    }

    function isAppPopups(appName: string): bool {
        if (!appName)
            return true;
        const rule = root.appRules[appName];
        return rule ? rule.popups !== false : true;
    }

    function setAppEnabled(appName: string, enabled: bool): void {
        if (!appName)
            return;
        const updated = Object.assign({}, root.appRules);
        const existing = updated[appName] || {};
        updated[appName] = Object.assign({}, existing, { enabled });
        root.appRules = updated;
        appRulesFile.setText(JSON.stringify(updated, null, 2));
        updateKnownApps();
    }

    function setAppPopups(appName: string, popups: bool): void {
        if (!appName)
            return;
        const updated = Object.assign({}, root.appRules);
        const existing = updated[appName] || {};
        updated[appName] = Object.assign({}, existing, { popups });
        root.appRules = updated;
        appRulesFile.setText(JSON.stringify(updated, null, 2));
        updateKnownApps();
    }

    function updateKnownApps(): void {
        const appMap = {};

        for (const notif of root.list) {
            const name = (notif.appName || notif.notification?.appName || "").trim();
            if (!name)
                continue;
            if (!appMap[name]) {
                const icon = (notif.appIcon || notif.notification?.appIcon || "").trim();
                appMap[name] = {
                    appName: name,
                    appIcon: icon,
                    count: 1
                };
            } else {
                appMap[name].count++;
                if (!appMap[name].appIcon && notif.appIcon)
                    appMap[name].appIcon = notif.appIcon;
            }
        }

        for (const name of Object.keys(root.appRules)) {
            if (!appMap[name]) {
                appMap[name] = {
                    appName: name,
                    appIcon: root.appRules[name]?.appIcon || "",
                    count: 0
                };
            }
        }

        const result = Object.values(appMap).map(app => {
            const rule = root.appRules[app.appName] || {};
            return {
                appName: app.appName,
                appIcon: app.appIcon || rule.appIcon || "",
                count: app.count,
                enabled: rule.enabled !== false,
                popups: rule.popups !== false
            };
        });

        result.sort((a, b) => a.appName.localeCompare(b.appName));
        root.knownApps = result;
    }

    property string _lastBellValue: ""

    function setBellSound(value: string): void {
        _lastBellValue = value;
        Hypr.extras.message(Hypr.usingLua
            ? `eval hl.config({ misc = { bell_sound = ${JSON.stringify(value)} } })`
            : `keyword misc:bell_sound ${value}`);
    }

    function syncBellMute(reapply = false): void {
        if (props.dnd) {
            if (!props.bellMuted) {
                if (Hypr.options["misc:bell_sound"] === undefined)
                    return;
                const current = _lastBellValue || Hypr.options["misc:bell_sound"];
                const currentStr = String(current);
                if (!currentStr || currentStr === "none")
                    return;
                props.savedBellSound = currentStr;
                props.bellMuted = true;
                setBellSound("none");
            } else if (reapply) {
                setBellSound("none");
            }
        } else if (props.bellMuted) {
            const restore = props.savedBellSound || "default";
            props.bellMuted = false;
            props.savedBellSound = "";
            setBellSound(restore);
        }
    }

    onDndChanged: {
        syncBellMute();

        if (!GlobalConfig.utilities.toasts.dndChanged)
            return;

        if (dnd)
            Toaster.toast(Tr.tr("Do not disturb enabled"), Tr.tr("Popup notifications are now disabled"), "do_not_disturb_on");
        else
            Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications are now enabled"), "do_not_disturb_off");
    }

    Component.onCompleted: syncBellMute(true)

    onListChanged: {
        if (loaded)
            saveTimer.restart();
    }

    Timer {
        id: saveTimer

        interval: 1000
        onTriggered: storage.setText(JSON.stringify(root.notClosed.map(n => ({
                    time: n.time,
                    id: n.id,
                    summary: n.summary,
                    body: n.body,
                    appIcon: n.appIcon,
                    appName: n.appName,
                    desktopEntry: n.desktopEntry,
                    sourceAddress: n.sourceAddress,
                    sourcePid: n.sourcePid,
                    sourceWorkspace: n.sourceWorkspace,
                    image: n.image,
                    expireTimeout: n.expireTimeout,
                    urgency: n.urgency,
                    resident: n.resident,
                    hasActionIcons: n.hasActionIcons,
                    actions: n.actions
                }))))
    }

    Timer {
        id: restoreCheckTimer

        property var pendingNotif: null
        property bool triedFallback: false

        onTriggered: {
            const snap = pendingNotif;
            if (!snap)
                return;

            const toplevel = root.findToplevelForNotif(snap);
            if (toplevel) {
                pendingNotif = null;
                root.focusToplevel(toplevel);
                return;
            }

            if (!triedFallback) {
                root.restoreMinimizedOrLaunch(snap, true);
            } else {
                pendingNotif = null;
                if (snap.sourceWorkspace?.startsWith("special:")) {
                    const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";
                    if (focusedSpecial !== snap.sourceWorkspace)
                        Hypr.toggleSpecial(Hypr.trimWsName(snap.sourceWorkspace));
                }
            }
        }
    }

    PersistentProperties {
        id: props

        property bool dnd
        property bool bellMuted
        property string savedBellSound

        reloadableId: "notifs"
    }

    Connections {
        function onConfigReloaded(): void {
            root._lastBellValue = "";
            if (props.dnd)
                root.syncBellMute(true);
        }

        target: Hypr
    }

    Connections {
        function onOptionsChanged(): void {
            if (props.dnd && !props.bellMuted)
                root.syncBellMute();
        }

        target: Hypr.extras
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: notif => {
            notif.tracked = true;

            const name = (notif.appName || "").trim();
            if (name && !root.isAppEnabled(name)) {
                notif.close();
                return;
            }

            const canPopup = root.shouldShowPopup() && (name ? root.isAppPopups(name) : true);
            const toplevels = Hypr.toplevels.values;
            const windowPids = [];
            for (const t of toplevels) {
                const pid = t?.lastIpcObject?.pid;
                if (pid > 0)
                    windowPids.push(pid);
            }
            const hintPid = Number(notif.hints?.["sender-pid"] ?? notif.hints?.["pid"] ?? 0) || 0;
            const excluded = root.list.map(n => n.notifierPid).filter(p => p > 0);
            const resolved = Hypr.extras.resolveNotificationSource(windowPids, name, notif.summary ?? "", hintPid, excluded);

            let sourceToplevel = null;
            let notifierPid = 0;
            const summaryStr = notif.summary ?? "";
            const bodyStr = notif.body ?? "";
            const textLower = `${summaryStr} ${bodyStr}`.toLowerCase();
            if ((resolved?.windowPid ?? 0) > 0) {
                sourceToplevel = toplevels.find(t => t?.lastIpcObject?.pid === resolved.windowPid) ?? null;
                notifierPid = resolved.notifierPid ?? 0;
            } else if (!root.isTerminalName(name) || textLower.includes("antigravity") || textLower.includes("agy")) {
                sourceToplevel = root.findToplevelForNotif({
                    appName: name,
                    appIcon: notif.appIcon ?? "",
                    desktopEntry: notif.desktopEntry ?? "",
                    summary: summaryStr,
                    body: bodyStr
                });
            }

            const comp = notifComp.createObject(root, {
                popup: canPopup,
                notification: notif,
                sourceAddress: sourceToplevel?.address ?? "",
                sourcePid: sourceToplevel?.lastIpcObject?.pid ?? 0,
                notifierPid: notifierPid,
                sourceWorkspace: sourceToplevel?.workspace?.name ?? ""
            });
            root.list = [comp, ...root.list];
            root.updateKnownApps();
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/notifs.json`
        onLoaded: {
            let data = [];
            try {
                const content = text().trim();
                if (content.length > 0)
                    data = JSON.parse(content);
            } catch (e) {
                console.warn("Failed to parse notifications JSON:", e);
                data = [];
            }
            if (Array.isArray(data)) {
                for (const notif of data) {
                    if (!notif)
                        continue;
                    const properties = Object.assign({}, notif);

                    // Backwards compatibility for old notifications
                    if (properties.notificationId === undefined && properties.id !== undefined)
                        properties.notificationId = properties.id;

                    delete properties.id;
                    root.list.push(notifComp.createObject(root, properties));
                }
                root.list.sort((a, b) => (b?.time ?? 0) - (a?.time ?? 0));
            }
            root.loaded = true;
            root.updateKnownApps();
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                root.updateKnownApps();
                Qt.callLater(() => setText("[]"));
            }
        }
    }

    FileView {
        id: appRulesFile

        printErrors: false
        path: `${Paths.state}/notif-apps.json`
        onLoaded: {
            try {
                const content = text().trim();
                if (content.length > 0)
                    root.appRules = JSON.parse(content);
            } catch (e) {
                root.appRules = ({});
            }
            root.updateKnownApps();
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.appRules = ({});
                root.updateKnownApps();
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: {
            for (const notif of root.list.slice())
                notif.close();
        }
    }

    IpcHandler {
        function clear(): void {
            for (const notif of root.list.slice())
                notif.close();
        }

        function isDndEnabled(): bool {
            return props.dnd;
        }

        function toggleDnd(): void {
            props.dnd = !props.dnd;
        }

        function enableDnd(): void {
            props.dnd = true;
        }

        function disableDnd(): void {
            props.dnd = false;
        }

        target: "notifs"
    }

    Component {
        id: notifComp

        NotifData {}
    }
}
