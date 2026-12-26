pragma ComponentBehavior: Bound
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.services

Singleton {
    id: root

    // --- Public properties for UI binding ---
    property bool active: false
    property bool suppressed: false
    property string requestType: ""    // "confirmation", "passkey", "pin", "display", "authorization"
    property string deviceName: ""
    property string devicePath: ""
    property string passkey: ""
    property int entered: 0
    property int timeoutSeconds: 0
    property int remainingSeconds: 0

    readonly property bool hasTimeout: active && timeoutSeconds > 0 && requestType !== "display"

    // --- Public methods for UI actions ---
    function confirm(): void {
        sendMessage({"type": "confirm"});
        resetState();
    }

    function reject(): void {
        sendMessage({"type": "reject"});
        resetState();
    }

    function sendPasskey(value: string): void {
        sendMessage({"type": "passkey", "value": value});
        resetState();
    }

    function sendPin(value: string): void {
        sendMessage({"type": "pin", "value": value});
        resetState();
    }

    function resetState(): void {
        countdownTimer.stop();
        active = false;
        requestType = "";
        deviceName = "";
        devicePath = "";
        passkey = "";
        entered = 0;
        timeoutSeconds = 0;
        remainingSeconds = 0;
    }

    // --- Internal ---
    function macFromPath(path: string): string {
        const match = path.match(/dev_([0-9A-Fa-f_]{17})$/);
        return match ? match[1].replace(/_/g, ":").toUpperCase() : "";
    }

    function startTimeout(seconds: int): void {
        const dur = seconds > 0 ? seconds : 30;
        timeoutSeconds = dur;
        remainingSeconds = dur;
        countdownTimer.restart();
    }

    function maybeToastWhenSuppressed(message: string): void {
        if (root.suppressed)
            Toaster.toast(Tr.tr("Bluetooth pairing"), message, "bluetooth", Toast.Info, 8000);
    }

    function sendMessage(msg: var): void {
        if (sock.connected) {
            sock.write(JSON.stringify(msg) + "\n");
            sock.flush();
        }
    }

    function handleMessage(data: string): void {
        let msg;
        try {
            msg = JSON.parse(data);
        } catch (e) {
            console.warn("[BtAgent] Failed to parse message:", data);
            return;
        }

        const timeout = Number(msg.timeout ?? 30);

        switch (msg.type) {
        case "request_confirmation":
            root.devicePath = msg.device ?? "";
            root.deviceName = msg.name ?? Tr.tr("Unknown device");
            root.passkey = msg.passkey ?? "";
            root.requestType = "confirmation";
            root.active = true;
            root.startTimeout(timeout);
            root.maybeToastWhenSuppressed(Tr.tr("Unlock to confirm pairing with %1").arg(root.deviceName));
            break;
        case "request_passkey":
            root.devicePath = msg.device ?? "";
            root.deviceName = msg.name ?? Tr.tr("Unknown device");
            root.passkey = "";
            root.requestType = "passkey";
            root.active = true;
            root.startTimeout(timeout);
            root.maybeToastWhenSuppressed(Tr.tr("Unlock to enter passkey for %1").arg(root.deviceName));
            break;
        case "request_pin":
            root.devicePath = msg.device ?? "";
            root.deviceName = msg.name ?? Tr.tr("Unknown device");
            root.passkey = "";
            root.requestType = "pin";
            root.active = true;
            root.startTimeout(timeout);
            root.maybeToastWhenSuppressed(Tr.tr("Unlock to enter PIN for %1").arg(root.deviceName));
            break;
        case "request_authorization":
            root.devicePath = msg.device ?? "";
            root.deviceName = msg.name ?? Tr.tr("Unknown device");
            root.passkey = "";
            root.requestType = "authorization";
            root.active = true;
            root.startTimeout(timeout);
            root.maybeToastWhenSuppressed(Tr.tr("Unlock to respond to pairing request from %1").arg(root.deviceName));
            break;
        case "display_passkey":
            countdownTimer.stop();
            root.timeoutSeconds = 0;
            root.remainingSeconds = 0;
            root.devicePath = msg.device ?? "";
            root.deviceName = msg.name ?? Tr.tr("Unknown device");
            root.passkey = msg.passkey ?? "";
            root.entered = msg.entered ?? 0;
            root.requestType = "display";
            root.active = true;
            break;
        case "cancel": {
            const wasActive = root.active;
            const prevName = msg.name || root.deviceName;
            const reason = msg.reason ?? "remote";
            root.resetState();
            if (reason === "timeout") {
                Toaster.toast(
                    Tr.tr("Bluetooth pairing timed out"),
                    prevName ? Tr.tr("Pairing request for %1 expired").arg(prevName) : Tr.tr("Pairing request expired"),
                    "bluetooth_disabled",
                    Toast.Warning
                );
            } else if (wasActive) {
                Toaster.toast(
                    Tr.tr("Bluetooth pairing canceled"),
                    prevName || Tr.tr("The pairing request was canceled"),
                    "bluetooth_disabled",
                    Toast.Info
                );
            }
            break;
        }
        default:
            console.warn("[BtAgent] Unknown message type:", msg.type);
        }
    }

    Timer {
        id: countdownTimer

        interval: 1000
        repeat: true
        onTriggered: {
            if (root.remainingSeconds > 0)
                root.remainingSeconds--;
            else
                stop();
        }
    }

    // Auto-close DisplayPasskey overlay once the device finishes pairing
    Instantiator {
        active: root.active && root.requestType === "display"
        model: Bluetooth.devices

        delegate: Connections {
            required property BluetoothDevice modelData

            function onPairedChanged(): void {
                if (root.requestType !== "display" || !modelData?.paired)
                    return;
                const targetMac = root.macFromPath(root.devicePath);
                if (!targetMac || (modelData.address ?? "").toUpperCase() === targetMac)
                    root.resetState();
            }

            target: modelData
        }
    }

    // --- Agent process lifecycle ---
    Process {
        id: agentProc

        command: ["python3", "-u", Quickshell.shellPath("scripts/bt-agent.py")]
        running: true

        stdout: SplitParser {
            onRead: data => console.log("[bt-agent/out]", data)
        }

        stderr: SplitParser {
            onRead: data => console.warn("[bt-agent/err]", data)
        }

        onStarted: { // qmllint disable signal-handler-parameters
            console.log("[BtAgent] Agent process started");
            socketConnectTimer.start();
        }

        onExited: (exitCode, exitStatus) => { // qmllint disable signal-handler-parameters
            console.warn("[BtAgent] Agent exited with code", exitCode, "- restarting in 3s");
            root.resetState();
            sock.connected = false;
            restartTimer.start();
        }
    }

    Timer {
        id: restartTimer

        interval: 3000
        onTriggered: agentProc.running = true
    }

    // Delay socket connection until agent has time to create the socket
    Timer {
        id: socketConnectTimer

        interval: 1000
        onTriggered: sock.connected = true
    }

    // --- Socket connection to agent ---
    Socket {
        id: sock

        path: (Quickshell.env("XDG_RUNTIME_DIR") ?? ("/run/user/" + Quickshell.env("UID"))) + "/caelestia-bt-agent.sock"
        connected: false // Will be set to true by socketConnectTimer

        parser: SplitParser {
            splitMarker: "\n"
            onRead: data => root.handleMessage(data)
        }

        onConnectionStateChanged: {
            if (!connected) {
                console.warn("[BtAgent] Socket disconnected, reconnecting in 2s");
                root.resetState();
                reconnectTimer.start();
            } else {
                reconnectTimer.stop();
                console.log("[BtAgent] Socket connected to agent");
            }
        }
    }

    Timer {
        id: reconnectTimer

        interval: 2000
        onTriggered: sock.connected = true
    }
}
