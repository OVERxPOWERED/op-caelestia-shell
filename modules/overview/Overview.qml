pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import qs.services

Scope {
    id: root

    IpcHandler {
        function open(): void {
            const s = ShellState.forActive();
            if (s && !s.overview)
                s.overview = true;
        }

        function close(): void {
            for (const screen of Quickshell.screens) {
                const s = ShellState.forScreen(screen);
                if (s)
                    s.overview = false;
            }
        }

        function toggle(): void {
            const s = ShellState.forActive();
            if (s)
                s.overview = !s.overview;
        }

        function tab(tabIndex: int): void {
            OverviewState.activeTab = tabIndex === 2 ? 2 : 0;
        }

        target: "overview"
    }
}
