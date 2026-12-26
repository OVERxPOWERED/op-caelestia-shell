pragma Singleton

import ".."
import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.services
import qs.utils

Searcher {
    id: root

    readonly property var themeAction: ({
            name: Tr.tr("Theme"),
            description: Tr.tr("Change the current theme"),
            icon: "palette",
            command: ["autocomplete", "theme"]
        })

    readonly property var aiAction: ({
            name: Tr.tr("AI Chat"),
            description: Tr.tr("Chat with local Ollama or cloud AI models"),
            icon: "auto_awesome",
            command: ["openAi"]
        })

    readonly property var liveWallpaperAction: ({
            name: Tr.tr("Live Wallpaper"),
            description: Tr.tr("Choose a live video or GIF wallpaper"),
            icon: "motion_photos_on",
            command: ["autocomplete", "livewallpaper"]
        })

    function hasAutocomplete(actions: var, name: string): bool {
        return actions.some(a => a.command?.[0] === "autocomplete" && a.command?.[1] === name);
    }

    function hasCommand(actions: var, cmd: string): bool {
        return actions.some(a => a.command?.[0] === cmd);
    }

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: {
            const enableDangerous = GlobalConfig.launcher.enableDangerousActions;
            const actions = [...GlobalConfig.launcher.actions.values];
            let allActions = root.hasAutocomplete(actions, "theme") ? actions : [...actions, root.themeAction];
            if (!root.hasCommand(allActions, "openAi"))
                allActions = [...allActions, root.aiAction];
            if (!root.hasAutocomplete(allActions, "livewallpaper"))
                allActions = [...allActions, root.liveWallpaperAction];
            return allActions.filter(a => (a.enabled ?? true) && (enableDangerous || !(a.dangerous ?? false)));
        }

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "openAi") {
                list.search.text = "";
                list.screenState.launcherAiMode = true;
            } else if (command[0] === "toggleTransparency" || (command[0] === "autocomplete" && command[1] === "transparency")) {
                list.screenState.launcher = false;
                Colours.toggleTransparency(true);
            } else if (command[0] === "autocomplete" && command.length > 1) {
                if (command[1] === "calc" && GlobalConfig.launcher.calcPrefix)
                    list.search.text = GlobalConfig.launcher.calcPrefix;
                else
                    list.search.text = `${GlobalConfig.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "setMode" && command.length > 1) {
                list.screenState.launcher = false;
                // The delay lets the launcher close first, or it would be frozen in the old picture
                Colours.setMode(command[1], 320);
            } else {
                list.screenState.launcher = false;
                if (!SessionManager.exec(command))
                    Quickshell.execDetached(command);
            }
        }
    }
}
