pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit 0.1
import qs.services

Scope {
    id: root

    readonly property ShellScreen targetScreen: Screens.screens.find(s => s.name === Hypr.focusedMonitor?.name) ?? Screens.screens[0] ?? Quickshell.screens[0] ?? null

    PolkitAgent {
        id: agent
    }

    Loader {
        active: Boolean(root.targetScreen)

        sourceComponent: PolkitDialog {
            agent: agent
            screen: root.targetScreen
        }
    }

    IpcHandler {
        target: "polkit"

        function isRegistered(): bool {
            return agent.isRegistered;
        }

        function isActive(): bool {
            return agent.isActive;
        }
    }
}
