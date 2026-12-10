pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.components.misc
import qs.services

Scope {
    id: root

    readonly property string bootLockFlagPath: "/tmp/caelestia_boot_lock"
    property bool bootLockConsumed: false

    property alias lock: lock

    function consumeBootLockFlag(): void {
        if (bootLockConsumed)
            return;

        bootLockConsumed = true;
        bootLockDelay.start();
    }

    WlSessionLock {
        id: lock

        signal unlock

        Binding {
            target: ScreenTime
            property: "sessionLocked"
            value: lock.locked
        }

        Binding {
            target: Wallpapers
            property: "sessionLocked"
            value: lock.locked
        }

        LockSurface {
            lock: lock
            pam: pam
        }
    }

    FileView {
        id: bootLockFlag

        path: root.bootLockFlagPath
        printErrors: false
        watchChanges: true

        onFileChanged: reload()
        onLoaded: root.consumeBootLockFlag()
    }

    Timer {
        id: bootLockDelay

        interval: 900
        onTriggered: {
            lock.locked = true;
            clearBootLockFlag.running = true;
        }
    }

    Process {
        id: clearBootLockFlag

        command: ["rm", "-f", root.bootLockFlagPath]
    }

    Pam {
        id: pam

        lock: lock
    }

    LazyLoader {
        active: ShellState.lockEditorOpen

        LockEditor {
            pamService: pam
        }
    }

    Loader {
        asynchronous: true
        active: true
        onLoaded: active = false

        // Force a load of a screencopy so the one in the lock works
        // My guess is the ICC backend loads async on first request, which if the lock is
        // the first request it fails to capture (because it's async and the compositor
        // refuses capture when locked)
        sourceComponent: ScreencopyView {
            captureSource: Quickshell.screens[0]
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "lock"
        description: "Lock the current session"
        onPressed: lock.locked = true
    }

    IpcHandler {
        function lock(): void {
            lock.locked = true;
        }

        function isLocked(): bool {
            return lock.locked;
        }

        function openEditor(): void {
            ShellState.lockEditorScreen = null;
            ShellState.lockEditorOpen = true;
        }

        function closeEditor(): void {
            ShellState.lockEditorOpen = false;
        }

        target: "lock"
    }
}
