//@ pragma Env QS_CRASHREPORT_URL=https://github.com/OVERxPOWERED/op-caelestia-shell/issues/new?template=crash.yml
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import "modules"
import "modules/drawers"
import "modules/background"
import "modules/areapicker"
import "modules/displays"
import "modules/bluetooth"
import "modules/overview"
import "modules/quicknote"
import "modules/clipboard"
import "modules/voice"
import "modules/lock"
import "modules/polkit"
import QtQuick
import Quickshell
import qs.services

ShellRoot {
    id: root

    settings.watchFiles: true

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    GSFLoader {}
    ServiceLoader {}

    Background {}
    Drawers {}
    AreaPicker {}
    DisplayConfirm {}
    DisplayChooser {}
    DisplayProfileAsk {}
    BluetoothPairingOverlay {
        suppressed: lock.lock.locked
    }
    Overview {}
    QuickNote {}
    Clipboard {}
    VoicePill {}
    ThemeSpreadOverlay {}
    Lock {
        id: lock
    }
    PolkitModule {}

    Shortcuts {}
    BatteryMonitor {}
    IdleMonitors {
        lock: lock
    }

    // Force BtAgent singleton to initialize at startup
    // so the Bluetooth pairing agent is always running
    Component.onCompleted: void(BtAgent.active)
}

