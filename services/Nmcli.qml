pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n

Singleton {
    id: root

    property var deviceStatus: null
    property var wirelessInterfaces: []
    property var ethernetInterfaces: []
    property bool isConnected: false
    readonly property bool connecting: wirelessInterfaces.some(i => isConnectingState(i.state))
    property string activeInterface: ""
    property string activeConnection: ""
    property bool wifiEnabled: true
    readonly property bool scanning: rescanProc.running
    readonly property list<AccessPoint> networks: []
    readonly property AccessPoint active: networks.find(n => n.active) ?? null
    property list<string> savedConnections: []
    property list<string> savedConnectionSsids: []
    // Map of saved Wi-Fi SSID (lowercased) -> security type
    property var savedConnectionSecurity: ({})
    // Map of saved Wi-Fi SSID (lowercased) -> { uuid, keyMgmt, timestamp }
    property var savedWifiUuidBySsid: ({})
    // All NetworkManager connection profiles: [{ name, uuid, type, device, active, timestamp }]
    property var allConnections: []
    readonly property var nmVpnConnections: allConnections.filter(c => c.type === "vpn" || c.type === "wireguard")
    property bool networkingEnabled: true
    property string connectivity: "full"
    property string hostname: ""
    readonly property string currentUser: Quickshell.env("USER") || ""

    // Time an access point may go unseen in passive scans before it is dropped from the list
    readonly property int apGraceMs: 15000
    readonly property var apLastSeen: new Map()

    // True once the saved Wi-Fi profiles have been read at least once
    property bool savedProfilesLoaded: false
    property var pendingConnection: null
    property var wirelessDeviceDetails: null
    property var ethernetDeviceDetails: null
    property string ethernetDataUsage: ""
    // Link speed of the active ethernet interface (from sysfs), e.g. "1 Gbps".
    property string ethernetSpeed: ""
    readonly property list<EthernetDevice> ethernetDevices: []
    readonly property EthernetDevice activeEthernet: ethernetDevices.find(d => d.connected) ?? null
    // True when at least one wired device has a carrier (cable plugged in).
    // nmcli reports "unavailable" for ethernet NICs with no link, so we treat
    // anything other than that as a usable connection.
    readonly property bool hasAvailableEthernet: ethernetDevices.some(d => d.state !== "unavailable")
    readonly property bool hasEthernetDevice: ethernetDevices.length > 0
    property list<var> activeProcesses: []

    readonly property alias connectionCheckTimer: connectionCheckTimer
    readonly property alias immediateCheckTimer: immediateCheckTimer

    // Constants
    readonly property string deviceTypeWifi: "wifi"
    readonly property string deviceTypeEthernet: "ethernet"
    readonly property string connectionTypeWireless: "802-11-wireless"
    readonly property string nmcliCommandDevice: "device"
    readonly property string nmcliCommandConnection: "connection"
    readonly property string nmcliCommandWifi: "wifi"
    readonly property string nmcliCommandRadio: "radio"
    readonly property string deviceStatusFields: "DEVICE,TYPE,STATE,CONNECTION"
    readonly property string connectionListFields: "NAME,UUID,TYPE,DEVICE,ACTIVE,TIMESTAMP"
    readonly property string wirelessSsidField: "802-11-wireless.ssid"
    readonly property string networkListFields: "SSID,SIGNAL,SECURITY"
    readonly property string networkDetailFields: "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY"
    readonly property string securityKeyMgmt: "802-11-wireless-security.key-mgmt"
    readonly property string securityPsk: "802-11-wireless-security.psk"
    readonly property string keyMgmtWpaPsk: "wpa-psk"
    readonly property string connectionParamType: "type"
    readonly property string connectionParamConName: "con-name"
    readonly property string connectionParamIfname: "ifname"
    readonly property string connectionParamSsid: "ssid"
    readonly property string connectionParamPassword: "password"
    readonly property string connectionParamBssid: "802-11-wireless.bssid"
    readonly property string connectionParamHidden: "802-11-wireless.hidden"

    signal connectionFailed(string ssid)

    function splitNmcliLine(line: string): var {
        if (!line || line.length === 0)
            return [];
        const parts = [];
        let current = "";
        let escaped = false;
        for (let i = 0; i < line.length; i++) {
            const ch = line[i];
            if (escaped) {
                current += ch;
                escaped = false;
            } else if (ch === "\\") {
                escaped = true;
            } else if (ch === ":") {
                parts.push(current);
                current = "";
            } else {
                current += ch;
            }
        }
        parts.push(current);
        return parts;
    }

    function parseNmcliRoutes(raw: string): string {
        if (!raw || raw === "--")
            return "";
        const trimmed = raw.trim();
        if (!trimmed)
            return "";
        const routes = [];
        const braceRe = /\{([^}]+)\}/g;
        let match;
        while ((match = braceRe.exec(trimmed)) !== null) {
            const body = match[1];
            const ipMatch = body.match(/ip\s*=\s*([^,\s]+)/);
            const nhMatch = body.match(/nh\s*=\s*([^,\s]+)/);
            const mtMatch = body.match(/mt\s*=\s*(\d+)/);
            if (ipMatch) {
                let entry = ipMatch[1];
                if (nhMatch && nhMatch[1] !== "0.0.0.0" && nhMatch[1] !== "::")
                    entry += ` ${nhMatch[1]}`;
                if (mtMatch)
                    entry += ` ${mtMatch[1]}`;
                routes.push(entry);
            }
        }
        if (routes.length > 0)
            return routes.join(", ");
        return trimmed.replace(/;\s*$/, "").split(/[;,]/).map(r => r.trim()).filter(r => r.length > 0).join(", ");
    }

    function resolveWifiUuid(ssid: string): string {
        if (!ssid || ssid.length === 0)
            return "";
        const entry = root.savedWifiUuidBySsid[ssid.toLowerCase()];
        return entry ? (entry.uuid || "") : "";
    }

    function connectionRefArgs(idOrUuid: string, isUuid: bool): list<string> {
        return isUuid ? ["uuid", idOrUuid] : [idOrUuid];
    }

    function isEnterpriseSecurity(security: string): bool {
        return /802\.1X|EAP/i.test(security || "");
    }

    function detectPasswordRequired(error: string): bool {
        if (!error || error.length === 0) {
            return false;
        }

        return (error.includes("Secrets were required") || error.includes("Secrets were required, but not provided") || error.includes("No secrets provided") || error.includes("802-11-wireless-security.psk") || error.includes("password for") || (error.includes("password") && !error.includes("Connection activated") && !error.includes("successfully")) || (error.includes("Secrets") && !error.includes("Connection activated") && !error.includes("successfully")) || (error.includes("802.11") && !error.includes("Connection activated") && !error.includes("successfully"))) && !error.includes("Connection activated") && !error.includes("successfully");
    }

    function parseNetworkOutput(output: string): list<var> {
        if (!output || output.length === 0) {
            return [];
        }

        const PLACEHOLDER = "STRINGWHICHHOPEFULLYWONTBEUSED";
        const rep = new RegExp("\\\\:", "g");
        const rep2 = new RegExp(PLACEHOLDER, "g");

        const allNetworks = output.trim().split("\n").filter(line => line && line.length > 0).map(n => {
            const net = n.replace(rep, PLACEHOLDER).split(":");
            return {
                active: net[0] === "yes",
                strength: parseInt(net[1] || "0", 10) || 0,
                frequency: parseInt(net[2] || "0", 10) || 0,
                ssid: net[3]?.replace(rep2, ":") ?? "",
                bssid: (net[4]?.replace(rep2, ":") ?? "").trim(),
                security: (net[5] ?? "").trim()
            };
        }).filter(n => n.ssid && n.ssid.length > 0);

        return allNetworks;
    }

    function deduplicateNetworks(networks: list<var>): list<var> {
        if (!networks || networks.length === 0) {
            return [];
        }

        const networkMap = new Map();
        for (const network of networks) {
            const existing = networkMap.get(network.ssid);
            if (!existing) {
                networkMap.set(network.ssid, network);
            } else {
                if (network.active && !existing.active) {
                    networkMap.set(network.ssid, network);
                } else if (!network.active && !existing.active) {
                    if (network.strength > existing.strength) {
                        networkMap.set(network.ssid, network);
                    }
                }
            }
        }

        return Array.from(networkMap.values());
    }

    function isConnectionCommand(command: list<string>): bool {
        if (!command || command.length === 0) {
            return false;
        }

        return command[0] === "nmcli" && (command.includes(root.nmcliCommandWifi) || command.includes(root.nmcliCommandConnection));
    }

    function parseDeviceStatusOutput(output: string, filterType: string): list<var> {
        if (!output || output.length === 0) {
            return [];
        }

        const interfaces = [];
        const lines = output.trim().split("\n");

        for (const line of lines) {
            const parts = line.split(":");
            if (parts.length >= 2) {
                const deviceType = parts[1];
                let shouldInclude = false;

                if (filterType === root.deviceTypeWifi && deviceType === root.deviceTypeWifi) {
                    shouldInclude = true;
                } else if (filterType === root.deviceTypeEthernet && deviceType === root.deviceTypeEthernet) {
                    shouldInclude = true;
                } else if (filterType === "both" && (deviceType === root.deviceTypeWifi || deviceType === root.deviceTypeEthernet)) {
                    shouldInclude = true;
                }

                if (shouldInclude) {
                    interfaces.push({
                        device: parts[0] || "",
                        type: parts[1] || "",
                        state: parts[2] || "",
                        connection: parts[3] || ""
                    });
                }
            }
        }

        return interfaces;
    }

    function isConnectedState(state: string): bool {
        if (!state || state.length === 0) {
            return false;
        }

        return state === "100 (connected)" || state === "connected" || state.startsWith("connected");
    }

    function isConnectingState(state: string): bool {
        return !!state && state.startsWith("connecting");
    }

    function connectingSsid(): string {
        const iface = root.wirelessInterfaces.find(i => isConnectingState(i.state));
        return iface ? iface.connection : "";
    }

    function executeCommand(args: list<string>, callback: var): void {
        runCommand(["nmcli", ...args], null, callback);
    }

    // Runs an arbitrary command through the same result handling as nmcli
    // calls; env holds extra environment variables (e.g. secrets kept out of argv).
    function runCommand(cmdArgs: list<string>, env: var, callback: var): void {
        const proc = commandProc.createObject(root);
        proc.cmdArgs = cmdArgs;
        proc.callback = callback;
        if (env)
            proc.environment = Object.assign({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8"
            }, env);

        activeProcesses.push(proc);

        proc.processFinished.connect(() => {
            const index = activeProcesses.indexOf(proc);
            if (index >= 0) {
                activeProcesses.splice(index, 1);
            }
            proc.destroy();
        });

        Qt.callLater(() => {
            proc.exec(proc.cmdArgs);
        });
    }

    function getDeviceStatus(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            if (callback)
                callback(result.output);
        });
    }

    function getWirelessInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, root.deviceTypeWifi);
            root.wirelessInterfaces = interfaces;
            if (callback)
                callback(interfaces);
        });
    }

    function getEthernetInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, root.deviceTypeEthernet);
            const applyInterfaces = filtered => {
                const devices = filtered.map(iface => ({
                            interface: iface.device,
                            type: iface.type,
                            state: iface.state,
                            connection: iface.connection,
                            connected: isConnectedState(iface.state),
                            ipAddress: "",
                            gateway: "",
                            dns: [],
                            subnet: "",
                            ipv6Address: "",
                            ipv6Gateway: "",
                            ipv6Dns: [],
                            macAddress: "",
                            speed: ""
                        }));

                root.ethernetInterfaces = filtered;
                syncEthernetDevices(devices);
                if (callback)
                    callback(filtered);
            };

            if (interfaces.length === 0) {
                applyInterfaces([]);
                return;
            }

            // NetworkManager reports container/VM veth pairs (Docker, Podman,
            // etc.) as type "ethernet" too, so they'd show up here like real
            // connections. A physical NIC always has
            // /sys/class/net/<iface>/device; veth/bridge/tun interfaces
            // never do, so that's how we tell them apart.
            const proc = physicalCheckProc.createObject(root);
            proc.callback = result => {
                if (!result.success) {
                    console.warn(lc, `Failed to classify ethernet interfaces (exited: ${result.exitCode}); keeping the unfiltered list.`);
                    applyInterfaces(interfaces);
                    return;
                }

                const physicalSet = result.output.trim().split("\n").filter(l => l.length > 0);
                const filtered = interfaces.filter(iface => physicalSet.includes(iface.device));

                applyInterfaces(filtered);
            };

            proc.exec(["sh", "-c", 'test -d /sys/class/net || exit 1; for i do [ -e "/sys/class/net/$i/device" ] && printf "%s\\n" "$i"; done; exit 0', "sh", ...interfaces.map(iface => iface.device)]);
        });
    }

    // Sync a list of ethernet devices to the existing device list. Same logic as getNetworks
    function syncEthernetDevices(devices: list<var>): void {
        const rDevices = root.ethernetDevices;

        const newMap = new Map();
        for (const d of devices)
            newMap.set(d.interface, d);

        for (let i = rDevices.length - 1; i >= 0; i--) {
            if (!newMap.has(rDevices[i].iface)) {
                const removed = rDevices.splice(i, 1)[0];
                removed.destroy();
            }
        }

        const existingMap = new Map();
        for (const rd of rDevices)
            existingMap.set(rd.iface, rd);

        for (const [iface, data] of newMap) {
            const match = existingMap.get(iface);
            if (match)
                match.lastIpcObject = data;
            else
                rDevices.push(ethComp.createObject(root, {
                    lastIpcObject: data
                }));
        }
    }

    function connectEthernet(connectionName: string, interfaceName: string, callback: var): void {
        if (connectionName && connectionName.length > 0) {
            executeCommand([root.nmcliCommandConnection, "up", connectionName], result => {
                if (result.success) {
                    Qt.callLater(() => {
                        getEthernetInterfaces(() => {});
                        if (interfaceName && interfaceName.length > 0) {
                            Qt.callLater(() => {
                                getEthernetDeviceDetails(interfaceName, () => {});
                            }, 1000);
                        }
                    }, 500);
                }
                if (callback)
                    callback(result);
            });
        } else if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "connect", interfaceName], result => {
                if (result.success) {
                    Qt.callLater(() => {
                        getEthernetInterfaces(() => {});
                        Qt.callLater(() => {
                            getEthernetDeviceDetails(interfaceName, () => {});
                        }, 1000);
                    }, 500);
                }
                if (callback)
                    callback(result);
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection name or interface specified",
                    exitCode: -1
                });
        }
    }

    function disconnectEthernet(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection name specified",
                    exitCode: -1
                });
            return;
        }

        executeCommand([root.nmcliCommandConnection, "down", connectionName], result => {
            if (result.success) {
                root.ethernetDeviceDetails = null;
                Qt.callLater(() => {
                    getEthernetInterfaces(() => {});
                }, 500);
            }
            if (callback)
                callback(result);
        });
    }

    function ensureEthernetConnection(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            if (callback)
                callback("");
            return;
        }

        const device = root.ethernetDevices.find(d => d.iface === interfaceName);
        if (device && device.connection && device.connection.length > 0) {
            if (callback)
                callback(device.connection);
            return;
        }

        executeCommand(["-t", "-f", "NAME,TYPE,DEVICE", root.nmcliCommandConnection, "show"], result => {
            if (result.success && result.output) {
                const lines = result.output.trim().split("\n");
                let matchedName = "";
                for (const line of lines) {
                    const parts = line.split(":");
                    if (parts.length >= 2 && parts[1] === "802-3-ethernet") {
                        const name = parts[0];
                        const dev = parts[2] || "";
                        if (dev === interfaceName) {
                            matchedName = name;
                            break;
                        } else if (!matchedName && (!dev || dev === "--")) {
                            matchedName = name;
                        }
                    }
                }

                if (matchedName) {
                    if (callback)
                        callback(matchedName);
                    return;
                }
            }

            const newConnName = `Wired connection ${interfaceName}`;
            executeCommand([root.nmcliCommandConnection, "add", root.connectionParamType, root.deviceTypeEthernet, root.connectionParamConName, newConnName, root.connectionParamIfname, interfaceName], addResult => {
                loadSavedConnections(() => {});
                getEthernetInterfaces(() => {});
                if (callback)
                    callback(addResult.success ? newConnName : "");
            });
        });
    }

    function getAllInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, "both");
            if (callback)
                callback(interfaces);
        });
    }

    function isInterfaceConnected(interfaceName: string, callback: var): void {
        executeCommand([root.nmcliCommandDevice, "status"], result => {
            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const parts = line.split(/\s+/);
                if (parts.length >= 3 && parts[0] === interfaceName) {
                    const connected = isConnectedState(parts[2]);
                    if (callback)
                        callback(connected);
                    return;
                }
            }
            if (callback)
                callback(false);
        });
    }

    function connectToNetworkWithPasswordCheck(ssid: string, isSecure: bool, callback: var, bssid: string): void {
        if (isSecure) {
            const hasBssid = bssid !== undefined && bssid !== null && bssid.length > 0;
            connectWireless(ssid, "", bssid, result => {
                if (result.success) {
                    if (callback)
                        callback({
                            success: true,
                            usedSavedPassword: true,
                            output: result.output,
                            error: "",
                            exitCode: 0
                        });
                } else if (result.needsPassword) {
                    if (callback)
                        callback({
                            success: false,
                            needsPassword: true,
                            output: result.output,
                            error: result.error,
                            exitCode: result.exitCode
                        });
                } else {
                    if (callback)
                        callback(result);
                }
            });
        } else {
            connectWireless(ssid, "", bssid, callback);
        }
    }

    function connectToNetwork(ssid: string, password: string, bssid: string, callback: var): void {
        connectWireless(ssid, password, bssid, callback);
    }

    // Connects through scripts/wifi-connect.sh, which reuses and updates the
    // saved profile for the SSID instead of creating duplicates. Its exit code
    // tells why a connection failed (10 password needed, 11 password rejected,
    // 12 network not visible).
    function runWifiConnect(ssid: string, password: string, bssid: string, callback: var): void {
        const script = Quickshell.shellPath("scripts/wifi-connect.sh");
        runCommand([script, ssid, bssid ?? ""], password ? {
            WIFI_PASSWORD: password
        } : null, result => {
            result.needsPassword = result.exitCode === 10 || result.exitCode === 11;
            result.wrongPassword = result.exitCode === 11;
            result.notFound = result.exitCode === 12;
            callback(result);
        });
    }

    function connectWireless(ssid: string, password: string, bssid: string, callback: var, retryCount: int): void {
        const hasBssid = bssid !== undefined && bssid !== null && bssid.length > 0;
        const retries = retryCount !== undefined ? retryCount : 0;
        const maxRetries = 1;

        if (callback) {
            root.pendingConnection = {
                ssid: ssid,
                bssid: hasBssid ? bssid : "",
                callback: callback,
                retryCount: retries
            };
            connectionCheckTimer.start();
            immediateCheckTimer.checkCount = 0;
            immediateCheckTimer.start();
        }

        runWifiConnect(ssid, password, hasBssid ? bssid : "", result => {
            if (result.needsPassword) {
                connectionCheckTimer.stop();
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
                root.pendingConnection = null;
                if (callback)
                    callback(result);
                return;
            }

            if (result.success) {
                connectionCheckTimer.stop();
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
                root.pendingConnection = null;
                loadSavedConnections(() => {});
                getNetworks(() => {});
                if (callback)
                    callback(result);
            } else if (root.pendingConnection && retries < maxRetries && !result.notFound) {
                console.warn(lc, "Connection failed, retrying... (attempt " + (retries + 1) + "/" + maxRetries + ")");
                Qt.callLater(() => {
                    connectWireless(ssid, password, bssid, callback, retries + 1);
                }, 1000);
            } else {
                connectionCheckTimer.stop();
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
                root.pendingConnection = null;
                root.connectionFailed(ssid);
                if (callback)
                    callback(result);
            }
        });
    }

    function checkAndDeleteConnection(ssid: string, callback: var): void {
        executeCommand([root.nmcliCommandConnection, "show", ssid], result => {
            if (result.success) {
                executeCommand([root.nmcliCommandConnection, "delete", ssid], deleteResult => {
                    Qt.callLater(() => {
                        if (callback)
                            callback();
                    }, 300);
                });
            } else {
                if (callback)
                    callback();
            }
        });
    }

    function activateConnection(connectionName: string, callback: var): void {
        executeCommand([root.nmcliCommandConnection, "up", connectionName], result => {
            if (callback)
                callback(result);
        });
    }

    function loadSavedConnections(callback: var): void {
        executeCommand(["-t", "-f", root.connectionListFields, root.nmcliCommandConnection, "show"], result => {
            if (!result.success) {
                root.savedConnections = [];
                root.savedConnectionSsids = [];
                root.savedConnectionSecurity = {};
                root.savedWifiUuidBySsid = {};
                root.allConnections = [];
                if (callback)
                    callback([]);
                return;
            }

            parseConnectionList(result.output, callback);
        });
    }

    function parseConnectionList(output: string, callback: var): void {
        const lines = output.trim().split("\n").filter(line => line.length > 0);
        const connections = [];
        const all = [];
        let hasWifi = false;

        for (const line of lines) {
            const parts = splitNmcliLine(line);
            if (parts.length >= 3) {
                const name = parts[0] || "";
                const uuid = parts[1] || "";
                const type = parts[2] || "";
                const device = parts[3] || "";
                const active = parts[4] === "yes";
                const timestamp = parseInt(parts[5] || "0", 10) || 0;

                connections.push(name);
                all.push({
                    name: name,
                    uuid: uuid,
                    type: type,
                    device: device,
                    active: active,
                    timestamp: timestamp
                });

                if (type === root.connectionTypeWireless)
                    hasWifi = true;
            }
        }

        root.savedConnections = connections;
        root.allConnections = all;

        if (hasWifi) {
            loadSavedWifiProfiles(callback);
        } else {
            root.savedConnectionSsids = [];
            root.savedConnectionSecurity = {};
            root.savedWifiUuidBySsid = {};
            root.savedProfilesLoaded = true;
            if (callback)
                callback(root.savedConnectionSsids);
        }
    }

    // Reads every saved Wi-Fi profile's SSID and security with one script call. nmcli
    // can only show those one profile at a time, which took ~40 ms each (2.5 s for 59
    // profiles) run in sequence; the script asks for them side by side. The lists are
    // replaced in one go, so "is this network saved?" never reads as empty mid-load.
    function loadSavedWifiProfiles(callback: var): void {
        runCommand([Quickshell.shellPath("scripts/wifi-profiles.sh")], null, result => {
            if (result.success) {
                const ssids = [];
                const seen = new Set();
                const security = {};
                const bySsid = {};

                for (const line of result.output.split("\n")) {
                    if (!line)
                        continue;
                    const [uuid, tsStr, keyMgmt, ...rest] = line.split("\t");
                    const ssid = rest.join("\t");
                    if (!ssid)
                        continue;

                    const ts = parseInt(tsStr || "0", 10) || 0;
                    const ssidLower = ssid.toLowerCase();
                    if (!seen.has(ssidLower)) {
                        seen.add(ssidLower);
                        ssids.push(ssid);
                    }
                    const existing = bySsid[ssidLower];
                    if (!existing || ts >= existing.timestamp) {
                        bySsid[ssidLower] = {
                            uuid: (uuid ?? "").trim(),
                            keyMgmt: (keyMgmt ?? "").trim(),
                            timestamp: ts
                        };
                        security[ssidLower] = (keyMgmt ?? "").trim();
                    }
                }

                root.savedConnectionSsids = ssids;
                root.savedConnectionSecurity = security;
                root.savedWifiUuidBySsid = bySsid;
                root.savedProfilesLoaded = true;
            }

            if (callback)
                callback(root.savedConnectionSsids);
        });
    }

    function securityLabel(keyMgmt: string): string {
        switch ((keyMgmt || "").trim().toLowerCase()) {
        case "":
        case "none":
            return Tr.trCtx("Open", "wifi security type");
        case "sae":
            return "WPA3";
        case "wpa-psk":
            return "WPA2";
        case "wpa-eap":
        case "wpa-eap-suite-b-192":
            return Tr.tr("Enterprise");
        case "owe":
            return Tr.tr("Enhanced Open");
        case "ieee8021x":
            return "802.1X";
        default:
            return keyMgmt.trim();
        }
    }

    // Cached security label for a saved SSID, or "" if unknown (e.g. not loaded).
    function savedSecurityFor(ssid: string): string {
        if (!ssid || ssid.length === 0)
            return "";
        return root.savedConnectionSecurity[ssid.toLowerCase()] || "";
    }

    function hasSavedProfile(ssid: string): bool {
        if (!ssid || ssid.length === 0) {
            return false;
        }
        const ssidLower = ssid.toLowerCase();

        if (root.active && root.active.ssid) {
            const activeSsidLower = root.active.ssid.toLowerCase();
            if (activeSsidLower === ssidLower) {
                return true;
            }
        }

        const hasSsid = root.savedConnectionSsids.some(savedSsid => savedSsid && savedSsid.toLowerCase() === ssidLower);

        if (hasSsid) {
            return true;
        }

        const hasConnectionName = root.savedConnections.some(connName => connName && connName.toLowerCase() === ssidLower);

        return hasConnectionName;
    }

    // True when connecting to this network can only end in a password prompt: it is
    // protected with a password (WPA or WEP, not 802.1X) and there is no saved profile,
    // so there is no password to try. The caller can then ask straight away instead of
    // running a connection attempt that is bound to fail. False while the saved
    // profiles are still loading, so a saved network is never asked for its password.
    function needsNewPassword(network: var): bool {
        if (!network || !root.savedProfilesLoaded)
            return false;

        const security = network.security ?? "";
        if (!/WPA|WEP/i.test(security) || /802\.1X|EAP/i.test(security))
            return false;

        return !root.hasSavedProfile(network.ssid);
    }

    // Adds and connects to an SSID by name. When hidden is true the profile is
    // created with 802-11-wireless.hidden=yes so NetworkManager actively probes
    // for it.
    function addHiddenNetwork(ssid: string, password: string, security: string, hidden: bool, callback: var): void {
        if (!ssid || ssid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No SSID specified",
                    exitCode: -1
                });
            return;
        }

        const isSecure = security && security !== "none";

        // Remove any stale profile with the same name first so we don't collide.
        checkAndDeleteConnection(ssid, () => {
            let cmd = [root.nmcliCommandConnection, "add", root.connectionParamType, root.deviceTypeWifi, root.connectionParamConName, ssid, root.connectionParamIfname, "*", root.connectionParamSsid, ssid, root.connectionParamHidden, hidden ? "yes" : "no"];

            if (isSecure) {
                cmd.push(root.securityKeyMgmt, root.keyMgmtWpaPsk, root.securityPsk, password);
            }

            executeCommand(cmd, result => {
                if (result.success) {
                    loadSavedConnections(() => {});
                    activateConnection(ssid, callback);
                } else {
                    const hasDuplicateWarning = result.error && (result.error.includes("another connection with the name") || result.error.includes("Reference the connection by its uuid"));

                    if (hasDuplicateWarning) {
                        loadSavedConnections(() => {});
                        activateConnection(ssid, callback);
                    } else if (callback) {
                        callback(result);
                    }
                }
            });
        });
    }

    // Reads whether a saved connection auto-connects.
    function getAutoconnect(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(true);
            return;
        }
        executeCommand(["-t", "-f", "connection.autoconnect", root.nmcliCommandConnection, "show", connectionName], result => {
            let auto = true;
            if (result.success) {
                const line = result.output.trim();
                const idx = line.indexOf(":");
                if (idx >= 0)
                    auto = line.slice(idx + 1).trim() !== "no";
            }
            if (callback)
                callback(auto);
        });
    }

    // Creates and activates a Wi-Fi profile with full security support:
    // none (Open), wpa-psk (WPA/WPA2 Personal), sae (WPA3 Personal), or
    // wpa-eap (WPA/WPA2/WPA3 Enterprise 802.1X).
    function addWifiProfile(opts: var, callback: var): void {
        const ssid = (opts?.ssid ?? "").trim();
        if (ssid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No SSID specified",
                    exitCode: -1
                });
            return;
        }

        const security = opts.security || "wpa-psk";
        const hidden = !!opts.hidden;
        const conName = (opts.conName || ssid).trim();

        checkAndDeleteConnection(conName, () => {
            let cmd = [
                root.nmcliCommandConnection, "add",
                root.connectionParamType, root.deviceTypeWifi,
                root.connectionParamConName, conName,
                root.connectionParamIfname, opts.ifname || "*",
                root.connectionParamSsid, ssid,
                root.connectionParamHidden, hidden ? "yes" : "no"
            ];

            if (security === "wpa-psk" || security === "sae") {
                cmd.push(root.securityKeyMgmt, security);
                if (opts.password)
                    cmd.push(root.securityPsk, opts.password);
            } else if (security === "wpa-eap") {
                const eapMethod = (opts.eapMethod || "peap").toLowerCase();
                cmd.push(root.securityKeyMgmt, "wpa-eap");
                cmd.push("802-1x.eap", eapMethod);
                if (opts.identity)
                    cmd.push("802-1x.identity", opts.identity);
                if (opts.anonymousIdentity)
                    cmd.push("802-1x.anonymous-identity", opts.anonymousIdentity);
                if (eapMethod === "peap" || eapMethod === "ttls") {
                    cmd.push("802-1x.phase2-auth", (opts.phase2Auth || "mschapv2").toLowerCase());
                }
                if (eapMethod === "tls") {
                    if (opts.clientCert)
                        cmd.push("802-1x.client-cert", opts.clientCert);
                    if (opts.privateKey)
                        cmd.push("802-1x.private-key", opts.privateKey);
                    if (opts.privateKeyPassword)
                        cmd.push("802-1x.private-key-password", opts.privateKeyPassword);
                } else if (opts.password) {
                    cmd.push("802-1x.password", opts.password);
                }
                if (opts.caCert) {
                    cmd.push("802-1x.ca-cert", opts.caCert);
                } else {
                    cmd.push("802-1x.system-ca-certs", opts.systemCaCerts !== false ? "yes" : "no");
                }
                if (opts.domainSuffixMatch)
                    cmd.push("802-1x.domain-suffix-match", opts.domainSuffixMatch);
            }

            executeCommand(cmd, result => {
                if (result.success) {
                    loadSavedConnections(() => {});
                    activateConnection(conName, callback);
                } else {
                    const hasDuplicateWarning = result.error && (result.error.includes("another connection with the name") || result.error.includes("Reference the connection by its uuid"));
                    if (hasDuplicateWarning) {
                        loadSavedConnections(() => {});
                        activateConnection(conName, callback);
                    } else if (callback) {
                        callback(result);
                    }
                }
            });
        });
    }

    // Toggles auto-connect for a saved connection without wiping its stored password.
    function setAutoconnect(connectionName: string, enabled: bool, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        const uuid = resolveWifiUuid(connectionName);
        const ref = uuid ? ["uuid", uuid] : [connectionName];
        executeCommand([root.nmcliCommandConnection, "modify", ...ref, "connection.autoconnect", enabled ? "yes" : "no"], result => {
            if (callback)
                callback(result);
        });
    }

    function forgetNetwork(ssid: string, callback: var): void {
        if (!ssid || ssid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No SSID specified",
                    exitCode: -1
                });
            return;
        }

        const uuid = resolveWifiUuid(ssid);
        const ref = uuid ? ["uuid", uuid] : [root.savedConnections.find(conn => conn && conn.toLowerCase() === ssid.toLowerCase()) || ssid];

        executeCommand([root.nmcliCommandConnection, "delete", ...ref], result => {
            if (result.success) {
                Qt.callLater(() => {
                    loadSavedConnections(() => {});
                }, 500);
            }
            if (callback)
                callback(result);
        });
    }

    function activateConnectionByUuid(uuid: string, callback: var): void {
        if (!uuid) {
            if (callback)
                callback({ success: false, output: "", error: "No UUID specified", exitCode: -1 });
            return;
        }
        executeCommand([root.nmcliCommandConnection, "up", "uuid", uuid], result => {
            Qt.callLater(() => {
                loadSavedConnections(() => {});
                refreshOnConnectionChange();
            }, 300);
            if (callback)
                callback(result);
        });
    }

    function deactivateConnectionByUuid(uuid: string, callback: var): void {
        if (!uuid) {
            if (callback)
                callback({ success: false, output: "", error: "No UUID specified", exitCode: -1 });
            return;
        }
        executeCommand([root.nmcliCommandConnection, "down", "uuid", uuid], result => {
            Qt.callLater(() => {
                loadSavedConnections(() => {});
                refreshOnConnectionChange();
            }, 300);
            if (callback)
                callback(result);
        });
    }

    function deleteConnectionByUuid(uuid: string, callback: var): void {
        if (!uuid) {
            if (callback)
                callback({ success: false, output: "", error: "No UUID specified", exitCode: -1 });
            return;
        }
        executeCommand([root.nmcliCommandConnection, "delete", "uuid", uuid], result => {
            if (result.success) {
                Qt.callLater(() => {
                    loadSavedConnections(() => {});
                    refreshOnConnectionChange();
                }, 300);
            }
            if (callback)
                callback(result);
        });
    }

    function createEthernetProfile(name: string, ifaceName: string, callback: var): void {
        const cleanName = (name || "").trim() || (ifaceName ? `Wired ${ifaceName}` : "Wired connection");
        let cmd = [
            root.nmcliCommandConnection, "add",
            root.connectionParamType, root.deviceTypeEthernet,
            root.connectionParamConName, cleanName
        ];
        if (ifaceName && ifaceName.length > 0)
            cmd.push(root.connectionParamIfname, ifaceName);
        executeCommand(cmd, result => {
            loadSavedConnections(() => {
                getEthernetInterfaces(() => {});
                if (callback)
                    callback(result);
            });
        });
    }

    function importVpnConnection(vpnType: string, filePath: string, callback: var): void {
        const cleanPath = (filePath || "").trim().replace(/^file:\/\//, "");
        if (!vpnType || !cleanPath) {
            if (callback)
                callback({ success: false, output: "", error: "Type and file path required", exitCode: -1 });
            return;
        }
        executeCommand([root.nmcliCommandConnection, "import", "type", vpnType, "file", cleanPath], result => {
            if (result.success)
                loadSavedConnections(() => {});
            if (callback)
                callback(result);
        });
    }

    function getNetworkingStatus(callback: var): void {
        executeCommand(["networking"], result => {
            if (result.success)
                root.networkingEnabled = result.output.trim() === "enabled";
            if (callback)
                callback(root.networkingEnabled);
        });
    }

    function enableNetworking(enabled: bool, callback: var): void {
        executeCommand(["networking", enabled ? "on" : "off"], result => {
            if (result.success) {
                getNetworkingStatus(() => {});
                getWifiStatus(() => {});
                getConnectivity(() => {});
            }
            if (callback)
                callback(result);
        });
    }

    function getConnectivity(callback: var): void {
        executeCommand(["networking", "connectivity"], result => {
            if (result.success && result.output.trim().length > 0)
                root.connectivity = result.output.trim();
            if (callback)
                callback(root.connectivity);
        });
    }

    function getHostname(callback: var): void {
        executeCommand(["general", "hostname"], result => {
            if (result.success && result.output.trim().length > 0)
                root.hostname = result.output.trim();
            if (callback)
                callback(root.hostname);
        });
    }

    function setHostname(newHostname: string, callback: var): void {
        const clean = (newHostname || "").trim();
        if (!clean) {
            if (callback)
                callback({ success: false, output: "", error: "Hostname cannot be empty", exitCode: -1 });
            return;
        }
        executeCommand(["general", "hostname", clean], result => {
            if (result.success) {
                root.hostname = clean;
                if (callback)
                    callback(result);
                return;
            }
            // Fallback to hostnamectl (which triggers polkit auth if needed)
            runCommand(["hostnamectl", "set-hostname", clean], null, hcResult => {
                if (hcResult.success)
                    root.hostname = clean;
                if (callback)
                    callback(hcResult);
            });
        });
    }

    function getWifiPassword(idOrUuid: string, isUuid: bool, callback: var): void {
        if (!idOrUuid) {
            if (callback)
                callback({ success: false, password: "", error: "No connection specified" });
            return;
        }
        const ref = connectionRefArgs(idOrUuid, isUuid);
        executeCommand(["-s", "-g", "802-11-wireless-security.psk", root.nmcliCommandConnection, "show", ...ref], result => {
            if (callback) {
                callback({
                    success: result.success,
                    password: result.success ? result.output.replace(/\r?\n$/, "") : "",
                    error: result.error
                });
            }
        });
    }

    function updateWifiPassword(idOrUuid: string, isUuid: bool, password: string, keyMgmt: string, callback: var): void {
        if (!idOrUuid) {
            if (callback)
                callback({ success: false, output: "", error: "No connection specified", exitCode: -1 });
            return;
        }
        const ref = connectionRefArgs(idOrUuid, isUuid);
        let cmd = [root.nmcliCommandConnection, "modify", ...ref, root.securityPsk, password, "802-11-wireless-security.psk-flags", "0"];
        if (keyMgmt && keyMgmt.length > 0 && keyMgmt !== "none")
            cmd.push(root.securityKeyMgmt, keyMgmt);
        executeCommand(cmd, result => {
            if (callback)
                callback(result);
        });
    }

    // Reads full profile settings (General, IPv4, IPv6, and Wi-Fi or Ethernet) in one call.
    function getConnectionProfile(idOrUuid: string, isUuid: bool, isEthernet: bool, callback: var): void {
        if (!idOrUuid) {
            if (callback)
                callback(null);
            return;
        }

        const baseFields = [
            "connection.id", "connection.uuid", "connection.type", "connection.interface-name",
            "connection.autoconnect", "connection.autoconnect-priority", "connection.permissions", "connection.metered",
            "ipv4.method", "ipv4.addresses", "ipv4.gateway", "ipv4.dns", "ipv4.dns-search",
            "ipv4.ignore-auto-dns", "ipv4.routes", "ipv4.ignore-auto-routes", "ipv4.never-default", "ipv4.may-fail", "ipv4.route-metric",
            "ipv6.method", "ipv6.addresses", "ipv6.gateway", "ipv6.dns", "ipv6.dns-search",
            "ipv6.ignore-auto-dns", "ipv6.routes", "ipv6.ignore-auto-routes", "ipv6.never-default", "ipv6.may-fail", "ipv6.route-metric"
        ];
        const extraFields = isEthernet
            ? [
                "802-3-ethernet.cloned-mac-address", "802-3-ethernet.mtu",
                "802-3-ethernet.auto-negotiate", "802-3-ethernet.speed", "802-3-ethernet.duplex", "802-3-ethernet.wake-on-lan"
            ]
            : [
                "802-11-wireless.ssid", "802-11-wireless.mode", "802-11-wireless.band", "802-11-wireless.bssid",
                "802-11-wireless.hidden", "802-11-wireless.cloned-mac-address", "802-11-wireless.mtu",
                "802-11-wireless-security.key-mgmt"
            ];

        const ref = connectionRefArgs(idOrUuid, isUuid);
        executeCommand(["-t", "-f", [...baseFields, ...extraFields].join(","), root.nmcliCommandConnection, "show", ...ref], result => {
            if (!result.success) {
                if (callback)
                    callback(null);
                return;
            }

            const cfg = {
                id: "",
                uuid: "",
                type: "",
                interfaceName: "",
                autoconnect: true,
                autoconnectPriority: 0,
                allUsers: true,
                metered: "unknown",
                ipv4: {
                    method: "auto",
                    addresses: "",
                    gateway: "",
                    dns: "",
                    dnsSearch: "",
                    ignoreAutoDns: false,
                    routes: "",
                    ignoreAutoRoutes: false,
                    neverDefault: false,
                    mayFail: true,
                    routeMetric: -1
                },
                ipv6: {
                    method: "auto",
                    addresses: "",
                    gateway: "",
                    dns: "",
                    dnsSearch: "",
                    ignoreAutoDns: false,
                    routes: "",
                    ignoreAutoRoutes: false,
                    neverDefault: false,
                    mayFail: true,
                    routeMetric: -1
                },
                wifi: {
                    ssid: "",
                    mode: "infrastructure",
                    band: "",
                    bssid: "",
                    hidden: false,
                    clonedMac: "",
                    mtu: "",
                    keyMgmt: ""
                },
                ethernet: {
                    clonedMac: "",
                    mtu: "",
                    autoNegotiate: false,
                    speed: 0,
                    duplex: "",
                    wakeOnLan: "default"
                }
            };

            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const idx = line.indexOf(":");
                if (idx < 0)
                    continue;
                const key = line.slice(0, idx).trim();
                const rawVal = line.slice(idx + 1).trim();
                const value = rawVal.replace(/\\:/g, ":").replace(/\\\\/g, "\\");

                switch (key) {
                case "connection.id": cfg.id = value; break;
                case "connection.uuid": cfg.uuid = value; break;
                case "connection.type": cfg.type = value; break;
                case "connection.interface-name": cfg.interfaceName = value === "--" ? "" : value; break;
                case "connection.autoconnect": cfg.autoconnect = value !== "no"; break;
                case "connection.autoconnect-priority": cfg.autoconnectPriority = parseInt(value, 10) || 0; break;
                case "connection.permissions": cfg.allUsers = !value || value === "--"; break;
                case "connection.metered": cfg.metered = (value && value !== "--") ? value : "unknown"; break;

                case "ipv4.method": if (value && value !== "--") cfg.ipv4.method = value; break;
                case "ipv4.addresses": if (value && value !== "--") cfg.ipv4.addresses = value.replace(/;\s*$/, "").split(/[;,]/).map(s => s.trim()).filter(Boolean).join(", "); break;
                case "ipv4.gateway": if (value && value !== "--") cfg.ipv4.gateway = value; break;
                case "ipv4.dns": if (value && value !== "--") cfg.ipv4.dns = value.replace(/;\s*$/, "").split(/[;,]/).map(s => s.trim()).filter(Boolean).join(", "); break;
                case "ipv4.dns-search": if (value && value !== "--") cfg.ipv4.dnsSearch = value.replace(/;\s*$/, "").split(/[;,]/).map(s => s.trim()).filter(Boolean).join(", "); break;
                case "ipv4.ignore-auto-dns": cfg.ipv4.ignoreAutoDns = value === "yes"; break;
                case "ipv4.routes": cfg.ipv4.routes = parseNmcliRoutes(value); break;
                case "ipv4.ignore-auto-routes": cfg.ipv4.ignoreAutoRoutes = value === "yes"; break;
                case "ipv4.never-default": cfg.ipv4.neverDefault = value === "yes"; break;
                case "ipv4.may-fail": cfg.ipv4.mayFail = value !== "no"; break;
                case "ipv4.route-metric": cfg.ipv4.routeMetric = parseInt(value, 10); if (isNaN(cfg.ipv4.routeMetric)) cfg.ipv4.routeMetric = -1; break;

                case "ipv6.method": if (value && value !== "--") cfg.ipv6.method = value; break;
                case "ipv6.addresses": if (value && value !== "--") cfg.ipv6.addresses = value.replace(/;\s*$/, "").split(/[;,]/).map(s => s.trim()).filter(Boolean).join(", "); break;
                case "ipv6.gateway": if (value && value !== "--") cfg.ipv6.gateway = value; break;
                case "ipv6.dns": if (value && value !== "--") cfg.ipv6.dns = value.replace(/;\s*$/, "").split(/[;,]/).map(s => s.trim()).filter(Boolean).join(", "); break;
                case "ipv6.dns-search": if (value && value !== "--") cfg.ipv6.dnsSearch = value.replace(/;\s*$/, "").split(/[;,]/).map(s => s.trim()).filter(Boolean).join(", "); break;
                case "ipv6.ignore-auto-dns": cfg.ipv6.ignoreAutoDns = value === "yes"; break;
                case "ipv6.routes": cfg.ipv6.routes = parseNmcliRoutes(value); break;
                case "ipv6.ignore-auto-routes": cfg.ipv6.ignoreAutoRoutes = value === "yes"; break;
                case "ipv6.never-default": cfg.ipv6.neverDefault = value === "yes"; break;
                case "ipv6.may-fail": cfg.ipv6.mayFail = value !== "no"; break;
                case "ipv6.route-metric": cfg.ipv6.routeMetric = parseInt(value, 10); if (isNaN(cfg.ipv6.routeMetric)) cfg.ipv6.routeMetric = -1; break;

                case "802-11-wireless.ssid": cfg.wifi.ssid = value; break;
                case "802-11-wireless.mode": if (value && value !== "--") cfg.wifi.mode = value; break;
                case "802-11-wireless.band": cfg.wifi.band = (value && value !== "--") ? value : ""; break;
                case "802-11-wireless.bssid": cfg.wifi.bssid = (value && value !== "--") ? value : ""; break;
                case "802-11-wireless.hidden": cfg.wifi.hidden = value === "yes"; break;
                case "802-11-wireless.cloned-mac-address": cfg.wifi.clonedMac = (value && value !== "--") ? value : ""; break;
                case "802-11-wireless.mtu": cfg.wifi.mtu = (value && value !== "--" && value !== "auto" && value !== "0") ? value : ""; break;
                case "802-11-wireless-security.key-mgmt": cfg.wifi.keyMgmt = (value && value !== "--") ? value : ""; break;

                case "802-3-ethernet.cloned-mac-address": cfg.ethernet.clonedMac = (value && value !== "--") ? value : ""; break;
                case "802-3-ethernet.mtu": cfg.ethernet.mtu = (value && value !== "--" && value !== "auto" && value !== "0") ? value : ""; break;
                case "802-3-ethernet.auto-negotiate": cfg.ethernet.autoNegotiate = value === "yes"; break;
                case "802-3-ethernet.speed": cfg.ethernet.speed = parseInt(value, 10) || 0; break;
                case "802-3-ethernet.duplex": cfg.ethernet.duplex = (value && value !== "--") ? value : ""; break;
                case "802-3-ethernet.wake-on-lan": cfg.ethernet.wakeOnLan = (value && value !== "--") ? value : "default"; break;
                }
            }

            if (cfg.ipv4.method === "auto" && cfg.ipv4.ignoreAutoDns)
                cfg.ipv4.method = "auto-dns";
            if (cfg.ipv6.method === "auto" && cfg.ipv6.ignoreAutoDns)
                cfg.ipv6.method = "auto-dns";

            if (callback)
                callback(cfg);
        });
    }

    // Applies general, Wi-Fi, Ethernet, IPv4, and IPv6 settings in a single nmcli call.
    function modifyConnectionProfile(idOrUuid: string, isUuid: bool, changes: var, reactivate: bool, callback: var): void {
        if (!idOrUuid) {
            if (callback)
                callback({ success: false, output: "", error: "No connection specified", exitCode: -1 });
            return;
        }

        const ref = connectionRefArgs(idOrUuid, isUuid);
        let cmd = [root.nmcliCommandConnection, "modify", ...ref];

        if (changes.id !== undefined)
            cmd.push("connection.id", changes.id);
        if (changes.autoconnect !== undefined)
            cmd.push("connection.autoconnect", changes.autoconnect ? "yes" : "no");
        if (changes.autoconnectPriority !== undefined)
            cmd.push("connection.autoconnect-priority", String(changes.autoconnectPriority));
        if (changes.allUsers !== undefined)
            cmd.push("connection.permissions", changes.allUsers ? "" : (root.currentUser ? `user:${root.currentUser}` : ""));
        if (changes.metered !== undefined)
            cmd.push("connection.metered", changes.metered || "unknown");

        if (changes.wifi) {
            const w = changes.wifi;
            if (w.hidden !== undefined)
                cmd.push("802-11-wireless.hidden", w.hidden ? "yes" : "no");
            if (w.band !== undefined)
                cmd.push("802-11-wireless.band", w.band);
            if (w.bssid !== undefined)
                cmd.push("802-11-wireless.bssid", w.bssid);
            if (w.clonedMac !== undefined)
                cmd.push("802-11-wireless.cloned-mac-address", w.clonedMac);
            if (w.mtu !== undefined)
                cmd.push("802-11-wireless.mtu", w.mtu ? String(w.mtu) : "0");
        }

        if (changes.ethernet) {
            const e = changes.ethernet;
            if (e.clonedMac !== undefined)
                cmd.push("802-3-ethernet.cloned-mac-address", e.clonedMac);
            if (e.mtu !== undefined)
                cmd.push("802-3-ethernet.mtu", e.mtu ? String(e.mtu) : "0");
            if (e.linkMode !== undefined) {
                if (e.linkMode === "manual") {
                    cmd.push("802-3-ethernet.auto-negotiate", "no");
                    cmd.push("802-3-ethernet.speed", String(e.speed || 1000));
                    cmd.push("802-3-ethernet.duplex", e.duplex || "full");
                } else if (e.linkMode === "auto-negotiate") {
                    cmd.push("802-3-ethernet.auto-negotiate", "yes");
                    cmd.push("802-3-ethernet.speed", "0");
                    cmd.push("802-3-ethernet.duplex", "");
                } else {
                    cmd.push("802-3-ethernet.auto-negotiate", "no");
                    cmd.push("802-3-ethernet.speed", "0");
                    cmd.push("802-3-ethernet.duplex", "");
                }
            }
            if (e.wakeOnLan !== undefined)
                cmd.push("802-3-ethernet.wake-on-lan", e.wakeOnLan || "default");
        }

        const pushIp = (family, cfg) => {
            if (!cfg)
                return;
            const dnsList = (cfg.dns ?? "").split(",").map(s => s.trim()).filter(Boolean).join(" ");
            const dnsSearchList = (cfg.dnsSearch ?? "").split(",").map(s => s.trim()).filter(Boolean).join(" ");
            const addrList = (cfg.addresses ?? "").split(",").map(s => s.trim()).filter(Boolean).join(", ");
            const routeList = (cfg.routes ?? "").split(",").map(s => s.trim()).filter(Boolean).join(", ");
            const isDisabled = cfg.method === "disabled" || cfg.method === "ignore";
            const isManual = cfg.method === "manual";
            const isAutoDns = cfg.method === "auto-dns";
            const nmMethod = isAutoDns ? "auto" : (cfg.method || "auto");

            cmd.push(`${family}.method`, nmMethod);
            cmd.push(`${family}.addresses`, isManual ? addrList : "");
            cmd.push(`${family}.gateway`, isManual ? (cfg.gateway ?? "") : "");
            cmd.push(`${family}.dns`, (isManual || isAutoDns) ? dnsList : "");
            cmd.push(`${family}.ignore-auto-dns`, (isManual || isAutoDns) ? "yes" : "no");
            cmd.push(`${family}.dns-search`, isDisabled ? "" : dnsSearchList);
            cmd.push(`${family}.routes`, isDisabled ? "" : routeList);
            cmd.push(`${family}.ignore-auto-routes`, (!isDisabled && cfg.ignoreAutoRoutes) ? "yes" : "no");
            cmd.push(`${family}.never-default`, (!isDisabled && cfg.neverDefault) ? "yes" : "no");
            cmd.push(`${family}.may-fail`, (cfg.mayFail !== false) ? "yes" : "no");
            if (cfg.routeMetric !== undefined)
                cmd.push(`${family}.route-metric`, String(cfg.routeMetric));
        };

        pushIp("ipv4", changes.ipv4);
        pushIp("ipv6", changes.ipv6);

        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback(result);
                return;
            }
            const isActiveConn = reactivate && root.allConnections.some(c => c.active && (isUuid ? c.uuid === idOrUuid : c.name === idOrUuid));
            if (isActiveConn) {
                executeCommand([root.nmcliCommandConnection, "up", ...ref], upResult => {
                    Qt.callLater(() => {
                        loadSavedConnections(() => {});
                        refreshOnConnectionChange();
                    });
                    if (callback)
                        callback(upResult);
                });
            } else {
                Qt.callLater(() => {
                    loadSavedConnections(() => {});
                    refreshOnConnectionChange();
                });
                if (callback)
                    callback(result);
            }
        });
    }

    function disconnect(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "disconnect", interfaceName], result => {
                if (callback)
                    callback(result.success ? result.output : "");
            });
        } else {
            executeCommand([root.nmcliCommandDevice, "disconnect", root.deviceTypeWifi], result => {
                if (callback)
                    callback(result.success ? result.output : "");
            });
        }
    }

    function disconnectFromNetwork(): void {
        if (active && active.ssid) {
            executeCommand([root.nmcliCommandConnection, "down", active.ssid], result => {
                if (result.success) {
                    getNetworks(() => {});
                }
            });
        } else {
            executeCommand([root.nmcliCommandDevice, "disconnect", root.deviceTypeWifi], result => {
                if (result.success) {
                    getNetworks(() => {});
                }
            });
        }
    }

    function getDeviceDetails(interfaceName: string, callback: var): void {
        executeCommand([root.nmcliCommandDevice, "show", interfaceName], result => {
            if (callback)
                callback(result.output);
        });
    }

    function refreshStatus(callback: var): void {
        getDeviceStatus(output => {
            const lines = output.trim().split("\n");
            let connected = false;
            let activeIf = "";
            let activeConn = "";

            for (const line of lines) {
                const parts = line.split(":");
                if (parts.length >= 4) {
                    const state = parts[2] || "";
                    if (isConnectedState(state)) {
                        connected = true;
                        activeIf = parts[0] || "";
                        activeConn = parts[3] || "";
                        break;
                    }
                }
            }

            root.isConnected = connected;
            root.activeInterface = activeIf;
            root.activeConnection = activeConn;

            if (callback)
                callback({
                    connected,
                    interface: activeIf,
                    connection: activeConn
                });
        });
    }

    function bringInterfaceUp(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "connect", interfaceName], result => {
                if (callback) {
                    callback(result);
                }
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No interface specified",
                    exitCode: -1
                });
        }
    }

    function bringInterfaceDown(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "disconnect", interfaceName], result => {
                if (callback) {
                    callback(result);
                }
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No interface specified",
                    exitCode: -1
                });
        }
    }

    function scanWirelessNetworks(interfaceName: string, callback: var): void {
        let cmd = [root.nmcliCommandDevice, root.nmcliCommandWifi, "rescan"];
        if (interfaceName && interfaceName.length > 0) {
            cmd.push(root.connectionParamIfname, interfaceName);
        }
        executeCommand(cmd, result => {
            if (callback) {
                callback(result);
            }
        });
    }

    function rescanWifi(): void {
        rescanProc.running = true;
    }

    function enableWifi(enabled: bool, callback: var): void {
        const cmd = enabled ? "on" : "off";
        executeCommand([root.nmcliCommandRadio, root.nmcliCommandWifi, cmd], result => {
            if (result.success) {
                getWifiStatus(status => {
                    root.wifiEnabled = status;
                    if (!status)
                        clearNetworks();
                    if (callback)
                        callback(result);
                });
            } else {
                if (callback)
                    callback(result);
            }
        });
    }

    function toggleWifi(callback: var): void {
        const newState = !root.wifiEnabled;
        enableWifi(newState, callback);
    }

    function getWifiStatus(callback: var): void {
        executeCommand([root.nmcliCommandRadio, root.nmcliCommandWifi], result => {
            if (result.success) {
                const enabled = result.output.trim() === "enabled";
                root.wifiEnabled = enabled;
                if (!enabled)
                    clearNetworks();
                if (callback)
                    callback(enabled);
            } else {
                if (callback)
                    callback(root.wifiEnabled);
            }
        });
    }

    function clearNetworks(): void {
        apPruneTimer.stop();
        root.apLastSeen.clear();
        const rNetworks = root.networks;
        for (let i = rNetworks.length - 1; i >= 0; i--) {
            const rn = rNetworks.splice(i, 1)[0];
            rn.destroy();
        }
    }

    function scheduleApPrune(now: real): void {
        if (root.apLastSeen.size === 0) {
            apPruneTimer.stop();
            return;
        }
        let earliestExpiry = Infinity;
        for (const missingSince of root.apLastSeen.values()) {
            const expiry = missingSince + root.apGraceMs;
            if (expiry < earliestExpiry)
                earliestExpiry = expiry;
        }
        apPruneTimer.interval = Math.max(50, Math.ceil(earliestExpiry - now));
        apPruneTimer.restart();
    }

    function pruneExpiredNetworks(): void {
        const now = Date.now();
        const rNetworks = root.networks;
        for (let i = rNetworks.length - 1; i >= 0; i--) {
            const rn = rNetworks[i];
            const missingSince = root.apLastSeen.get(rn.ssid);
            if (missingSince !== undefined && now - missingSince >= root.apGraceMs) {
                root.apLastSeen.delete(rn.ssid);
                rNetworks.splice(i, 1);
                rn.destroy();
            }
        }
        scheduleApPrune(now);
    }

    function findNetwork(ssid: string): var {
        return networks.find(n => n.ssid === ssid) ?? null;
    }

    function getNetworks(callback: var, fromRescan: bool): void {
        // Read the cached scan results. Plain `d w` rescans (and waits ~4 s) whenever they are
        // older than 30 s, and this runs on every NetworkManager event, even mid-connection.
        // Scans are started on purpose by rescanWifi() and by the rescan timer.
        executeCommand(["-g", root.networkDetailFields, root.nmcliCommandDevice, root.nmcliCommandWifi, "list", "--rescan", "no"], result => {
            if (!result.success) {
                if (callback)
                    callback([]);
                return;
            }

            if (!root.wifiEnabled) {
                clearNetworks();
                if (callback)
                    callback([]);
                return;
            }

            const allNetworks = parseNetworkOutput(result.output);
            const networks = deduplicateNetworks(allNetworks);
            const rNetworks = root.networks;

            // Key by SSID (matching deduplicateNetworks) so switching BSSID or band for the
            // same network updates the existing entry in place instead of creating duplicates.
            const newMap = new Map();
            for (const n of networks)
                newMap.set(n.ssid, n);

            const now = Date.now();
            const seenExisting = new Set();
            for (let i = rNetworks.length - 1; i >= 0; i--) {
                const rn = rNetworks[i];
                const key = rn.ssid;
                if (seenExisting.has(key)) {
                    rNetworks.splice(i, 1);
                    rn.destroy();
                    continue;
                }
                if (newMap.has(key)) {
                    seenExisting.add(key);
                    root.apLastSeen.delete(key);
                    continue;
                }
                if (fromRescan || rn.active) {
                    root.apLastSeen.delete(key);
                    rNetworks.splice(i, 1);
                    rn.destroy();
                    continue;
                }
                const missingSince = root.apLastSeen.get(key) ?? now;
                root.apLastSeen.set(key, missingSince);
                if (now - missingSince >= root.apGraceMs) {
                    root.apLastSeen.delete(key);
                    rNetworks.splice(i, 1);
                    rn.destroy();
                } else {
                    seenExisting.add(key);
                }
            }

            const existingMap = new Map();
            for (const rn of rNetworks)
                existingMap.set(rn.ssid, rn);

            for (const [key, network] of newMap) {
                const match = existingMap.get(key);
                if (match) {
                    match.lastIpcObject = network;
                } else {
                    rNetworks.push(apComp.createObject(root, {
                        lastIpcObject: network
                    }));
                }
            }

            scheduleApPrune(now);

            if (callback)
                callback(root.networks);
            checkPendingConnection();
        });
    }

    function getWirelessSSIDs(interfaceName: string, callback: var): void {
        let cmd = ["-t", "-f", root.networkListFields, root.nmcliCommandDevice, root.nmcliCommandWifi, "list", "--rescan", "no"];
        if (interfaceName && interfaceName.length > 0) {
            cmd.push(root.connectionParamIfname, interfaceName);
        }
        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback([]);
                return;
            }

            const ssids = [];
            const lines = result.output.trim().split("\n");
            const seenSSIDs = new Set();

            for (const line of lines) {
                if (!line || line.length === 0)
                    continue;

                const parts = line.split(":");
                if (parts.length >= 1) {
                    const ssid = parts[0];
                    if (ssid && ssid.length > 0 && !seenSSIDs.has(ssid)) {
                        seenSSIDs.add(ssid);
                        const signalStr = parts.length >= 2 ? parts[1].trim() : "";
                        const signal = signalStr ? parseInt(signalStr, 10) : 0;
                        const security = parts.length >= 3 ? parts[2].trim() : "";
                        ssids.push({
                            ssid: ssid,
                            signal: signalStr,
                            signalValue: isNaN(signal) ? 0 : signal,
                            security: security
                        });
                    }
                }
            }

            ssids.sort((a, b) => {
                return b.signalValue - a.signalValue;
            });

            if (callback)
                callback(ssids);
        });
    }

    function handlePasswordRequired(proc: var, error: string, output: string, exitCode: int): bool {
        if (!proc || !error || error.length === 0) {
            return false;
        }

        if (!isConnectionCommand(proc.cmdArgs) || !root.pendingConnection || !root.pendingConnection.callback) {
            return false;
        }

        const needsPassword = detectPasswordRequired(error);

        if (needsPassword && !proc.callbackCalled && root.pendingConnection) {
            connectionCheckTimer.stop();
            immediateCheckTimer.stop();
            immediateCheckTimer.checkCount = 0;
            const pending = root.pendingConnection;
            root.pendingConnection = null;
            proc.callbackCalled = true;
            const result = {
                success: false,
                output: output || "",
                error: error,
                exitCode: exitCode,
                needsPassword: true
            };
            if (pending.callback) {
                pending.callback(result);
            }
            if (proc.callback && proc.callback !== pending.callback) {
                proc.callback(result);
            }
            return true;
        }

        return false;
    }

    function checkPendingConnection(): void {
        if (root.pendingConnection) {
            Qt.callLater(() => {
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;
                if (connected) {
                    connectionCheckTimer.stop();
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                    if (root.pendingConnection.callback) {
                        root.pendingConnection.callback({
                            success: true,
                            output: "Connected",
                            error: "",
                            exitCode: 0
                        });
                    }
                    root.pendingConnection = null;
                } else {
                    if (!immediateCheckTimer.running) {
                        immediateCheckTimer.start();
                    }
                }
            });
        }
    }

    function cidrToSubnetMask(cidr: string): string {
        const cidrNum = parseInt(cidr, 10);
        if (isNaN(cidrNum) || cidrNum < 0 || cidrNum > 32) {
            return "";
        }

        const mask = (0xffffffff << (32 - cidrNum)) >>> 0;
        const octet1 = (mask >>> 24) & 0xff;
        const octet2 = (mask >>> 16) & 0xff;
        const octet3 = (mask >>> 8) & 0xff;
        const octet4 = mask & 0xff;

        return `${octet1}.${octet2}.${octet3}.${octet4}`;
    }

    function getWirelessDeviceDetails(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            const activeInterface = root.wirelessInterfaces.find(iface => {
                return isConnectedState(iface.state);
            });
            if (activeInterface && activeInterface.device) {
                interfaceName = activeInterface.device;
            } else {
                if (callback)
                    callback(null);
                return;
            }
        }

        executeCommand(["device", "show", interfaceName], result => {
            if (!result.success || !result.output) {
                root.wirelessDeviceDetails = null;
                if (callback)
                    callback(null);
                return;
            }

            const details = parseDeviceDetails(result.output, false);
            root.wirelessDeviceDetails = details;
            if (callback)
                callback(details);
        });
    }

    // Reads the IPv4 configuration (method, address, gateway, DNS, autoconnect)
    // of a connection profile for the ethernet detail page.
    function getIpv4Config(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(null);
            return;
        }

        executeCommand(["-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns,connection.autoconnect", root.nmcliCommandConnection, "show", connectionName], result => {
            if (!result.success) {
                if (callback)
                    callback(null);
                return;
            }

            const cfg = {
                method: "auto",
                address: "",
                gateway: "",
                dns: "",
                ignoreAutoDns: false,
                autoconnect: true
            };

            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const idx = line.indexOf(":");
                if (idx < 0)
                    continue;
                const key = line.slice(0, idx).trim();
                const value = line.slice(idx + 1).trim();

                if (key === "ipv4.ignore-auto-dns")
                    cfg.ignoreAutoDns = value === "yes";
                else if (key === "connection.autoconnect")
                    cfg.autoconnect = value !== "no";

                if (value === "" || value === "--")
                    continue;

                if (key === "ipv4.method")
                    cfg.method = value;
                else if (key === "ipv4.addresses")
                    cfg.address = value.split(",")[0].trim();
                else if (key === "ipv4.gateway")
                    cfg.gateway = value;
                else if (key === "ipv4.dns")
                    cfg.dns = value.replace(/;\s*$/, "").split(/[;,]/).map(d => d.trim()).filter(d => d.length > 0).join(", ");
            }

            // Distinguish "automatic + custom DNS only" from plain DHCP.
            if (cfg.method === "auto" && cfg.ignoreAutoDns)
                cfg.method = "auto-dns";

            if (callback)
                callback(cfg);
        });
    }

    // Writes an IPv4 configuration to a connection profile and reactivates it so
    // the change takes effect immediately.
    function setIpv4Config(connectionName: string, config: var, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        const dnsList = (config.dns ?? "").split(",").map(d => d.trim()).filter(d => d.length > 0).join(" ");
        let cmd = [root.nmcliCommandConnection, "modify", connectionName];

        if (config.method === "manual") {
            cmd.push("ipv4.method", "manual");
            cmd.push("ipv4.addresses", config.address ?? "");
            cmd.push("ipv4.gateway", config.gateway ?? "");
            cmd.push("ipv4.dns", dnsList);
            cmd.push("ipv4.ignore-auto-dns", "yes");
        } else if (config.method === "auto-dns") {
            // DHCP addressing, custom DNS only.
            cmd.push("ipv4.method", "auto");
            cmd.push("ipv4.addresses", "");
            cmd.push("ipv4.gateway", "");
            cmd.push("ipv4.dns", dnsList);
            cmd.push("ipv4.ignore-auto-dns", "yes");
        } else {
            // Full DHCP: clear manual fields and re-enable auto DNS.
            cmd.push("ipv4.method", "auto");
            cmd.push("ipv4.addresses", "");
            cmd.push("ipv4.gateway", "");
            cmd.push("ipv4.dns", "");
            cmd.push("ipv4.ignore-auto-dns", "no");
        }

        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback(result);
                return;
            }
            // Only reactivate if connection is currently active.
            const isActive = root.ethernetDevices.some(d => d.connection === connectionName && d.connected)
                || (root.active !== null && root.active.ssid === connectionName);
            if (isActive) {
                executeCommand([root.nmcliCommandConnection, "up", connectionName], upResult => {
                    Qt.callLater(() => {
                        refreshOnConnectionChange();
                    });
                    if (callback)
                        callback(upResult);
                });
            } else {
                Qt.callLater(() => {
                    refreshOnConnectionChange();
                });
                if (callback)
                    callback(result);
            }
        });
    }

    // Reads the IPv6 configuration (method, address, gateway, DNS, autoconnect)
    // of a connection profile for the ethernet detail page.
    function getIpv6Config(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(null);
            return;
        }

        executeCommand(["-t", "-f", "ipv6.method,ipv6.addresses,ipv6.gateway,ipv6.dns,ipv6.ignore-auto-dns,connection.autoconnect", root.nmcliCommandConnection, "show", connectionName], result => {
            if (!result.success) {
                if (callback)
                    callback(null);
                return;
            }

            const cfg = {
                method: "auto",
                address: "",
                gateway: "",
                dns: "",
                ignoreAutoDns: false,
                autoconnect: true
            };

            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const idx = line.indexOf(":");
                if (idx < 0)
                    continue;
                const key = line.slice(0, idx).trim();
                const value = line.slice(idx + 1).trim();

                if (key === "ipv6.ignore-auto-dns")
                    cfg.ignoreAutoDns = value === "yes";
                else if (key === "connection.autoconnect")
                    cfg.autoconnect = value !== "no";

                if (value === "" || value === "--")
                    continue;

                if (key === "ipv6.method")
                    cfg.method = value;
                else if (key === "ipv6.addresses")
                    cfg.address = value.split(",")[0].trim();
                else if (key === "ipv6.gateway")
                    cfg.gateway = value;
                else if (key === "ipv6.dns")
                    cfg.dns = value.replace(/;\s*$/, "").split(/[;,]/).map(d => d.trim()).filter(d => d.length > 0).join(", ");
            }

            // Distinguish "automatic + custom DNS only" from plain DHCPv6/SLAAC.
            if (cfg.method === "auto" && cfg.ignoreAutoDns)
                cfg.method = "auto-dns";

            if (callback)
                callback(cfg);
        });
    }

    // Writes an IPv6 configuration to a connection profile and reactivates it if active.
    function setIpv6Config(connectionName: string, config: var, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        const dnsList = (config.dns ?? "").split(",").map(d => d.trim()).filter(d => d.length > 0).join(" ");
        let cmd = [root.nmcliCommandConnection, "modify", connectionName];

        if (config.method === "manual") {
            cmd.push("ipv6.method", "manual");
            cmd.push("ipv6.addresses", config.address ?? "");
            cmd.push("ipv6.gateway", config.gateway ?? "");
            cmd.push("ipv6.dns", dnsList);
            cmd.push("ipv6.ignore-auto-dns", "yes");
        } else if (config.method === "auto-dns") {
            // SLAAC/DHCPv6 addressing, custom DNS only.
            cmd.push("ipv6.method", "auto");
            cmd.push("ipv6.addresses", "");
            cmd.push("ipv6.gateway", "");
            cmd.push("ipv6.dns", dnsList);
            cmd.push("ipv6.ignore-auto-dns", "yes");
        } else if (config.method === "link-local") {
            cmd.push("ipv6.method", "link-local");
            cmd.push("ipv6.addresses", "");
            cmd.push("ipv6.gateway", "");
            cmd.push("ipv6.dns", "");
            cmd.push("ipv6.ignore-auto-dns", "no");
        } else if (config.method === "disabled") {
            cmd.push("ipv6.method", "disabled");
            cmd.push("ipv6.addresses", "");
            cmd.push("ipv6.gateway", "");
            cmd.push("ipv6.dns", "");
            cmd.push("ipv6.ignore-auto-dns", "no");
        } else {
            // Full auto (SLAAC / DHCPv6)
            cmd.push("ipv6.method", "auto");
            cmd.push("ipv6.addresses", "");
            cmd.push("ipv6.gateway", "");
            cmd.push("ipv6.dns", "");
            cmd.push("ipv6.ignore-auto-dns", "no");
        }

        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback(result);
                return;
            }
            // If connection is active, reactivate so changes take effect immediately.
            const isActive = root.ethernetDevices.some(d => d.connection === connectionName && d.connected)
                || (root.active !== null && root.active.ssid === connectionName);
            if (isActive) {
                executeCommand([root.nmcliCommandConnection, "up", connectionName], upResult => {
                    Qt.callLater(() => {
                        refreshOnConnectionChange();
                    });
                    if (callback)
                        callback(upResult);
                });
            } else {
                Qt.callLater(() => {
                    refreshOnConnectionChange();
                });
                if (callback)
                    callback(result);
            }
        });
    }

    // Reads cumulative since-boot byte counters from sysfs for an interface and
    // returns a human-readable total via the callback.
    // Reads the negotiated link speed (Mbit/s) from sysfs and stores a
    // human-readable form in ethernetSpeed. nmcli `device show` doesn't expose
    // link speed, so sysfs is the root-free source.
    function getEthernetSpeed(interfaceName: string): void {
        if (!interfaceName || interfaceName.length === 0) {
            root.ethernetSpeed = "";
            return;
        }
        speedProc.command = ["sh", "-c", `cat /sys/class/net/${interfaceName}/speed 2>/dev/null`];
        speedProc.running = true;
    }

    function getEthernetDataUsage(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            if (callback)
                callback("");
            return;
        }
        dataUsageProc.iface = interfaceName;
        dataUsageProc.cb = callback;
        dataUsageProc.command = ["sh", "-c", `cat /sys/class/net/${interfaceName}/statistics/rx_bytes /sys/class/net/${interfaceName}/statistics/tx_bytes 2>/dev/null`];
        dataUsageProc.running = true;
    }

    function getEthernetDeviceDetails(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            const activeInterface = root.ethernetInterfaces.find(iface => {
                return isConnectedState(iface.state);
            });
            if (activeInterface && activeInterface.device) {
                interfaceName = activeInterface.device;
            } else {
                if (callback)
                    callback(null);
                return;
            }
        }

        executeCommand(["device", "show", interfaceName], result => {
            if (!result.success || !result.output) {
                // Transient failure (e.g. nmcli busy during a toggle). Keep the
                // previous details so dependent UI (gateway, IP/DNS) doesn't
                // blink out and back.
                if (callback)
                    callback(root.ethernetDeviceDetails);
                return;
            }

            const details = parseDeviceDetails(result.output, true);
            root.ethernetDeviceDetails = details;
            if (callback)
                callback(details);
        });
    }

    function parseDeviceDetails(output: string, isEthernet: bool): var {
        const details = {
            ipAddress: "",
            gateway: "",
            dns: [],
            subnet: "",
            ipv6Address: "",
            ipv6Gateway: "",
            ipv6Dns: [],
            macAddress: "",
            speed: ""
        };

        if (!output || output.length === 0) {
            return details;
        }

        const lines = output.trim().split("\n");

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const parts = line.split(":");
            if (parts.length >= 2) {
                const key = parts[0].trim();
                const value = parts.slice(1).join(":").trim();

                if (key.startsWith("IP4.ADDRESS")) {
                    const ipParts = value.split("/");
                    details.ipAddress = ipParts[0] || "";
                    if (ipParts[1]) {
                        details.subnet = cidrToSubnetMask(ipParts[1]);
                    } else {
                        details.subnet = "";
                    }
                } else if (key === "IP4.GATEWAY") {
                    if (value !== "--") {
                        details.gateway = value;
                    }
                } else if (key.startsWith("IP4.DNS")) {
                    if (value !== "--" && value.length > 0) {
                        details.dns.push(value);
                    }
                } else if (key.startsWith("IP6.ADDRESS")) {
                    if (!details.ipv6Address && value !== "--") {
                        details.ipv6Address = value;
                    }
                } else if (key === "IP6.GATEWAY") {
                    if (value !== "--") {
                        details.ipv6Gateway = value;
                    }
                } else if (key.startsWith("IP6.DNS")) {
                    if (value !== "--" && value.length > 0) {
                        details.ipv6Dns.push(value);
                    }
                } else if (key === "GENERAL.HWADDR") {
                    details.macAddress = value;
                }
            }
        }

        return details;
    }

    function refreshOnConnectionChange(): void {
        getNetworks(networks => {
            const newActive = root.active;

            if (newActive && newActive.active) {
                Qt.callLater(() => {
                    if (root.wirelessInterfaces.length > 0) {
                        const activeWireless = root.wirelessInterfaces.find(iface => {
                            return isConnectedState(iface.state);
                        });
                        if (activeWireless && activeWireless.device) {
                            getWirelessDeviceDetails(activeWireless.device, () => {});
                        }
                    }

                    if (root.ethernetInterfaces.length > 0) {
                        const activeEthernet = root.ethernetInterfaces.find(iface => {
                            return isConnectedState(iface.state);
                        });
                        if (activeEthernet && activeEthernet.device) {
                            getEthernetDeviceDetails(activeEthernet.device, () => {});
                        }
                    }
                }, 500);
            } else {
                root.wirelessDeviceDetails = null;
                root.ethernetDeviceDetails = null;
            }

            getWirelessInterfaces(() => {});
            getConnectivity(() => {});
            getNetworkingStatus(() => {});
            getEthernetInterfaces(() => {
                if (root.activeEthernet && root.activeEthernet.connected) {
                    Qt.callLater(() => {
                        getEthernetDeviceDetails(root.activeEthernet.iface, () => {});
                    }, 500);
                }
            });
        });
    }

    Component.onCompleted: {
        getWifiStatus(() => {});
        getNetworkingStatus(() => {});
        getConnectivity(() => {});
        getHostname(() => {});
        getNetworks(() => {});
        loadSavedConnections(() => {});
        getEthernetInterfaces(() => {});

        Qt.callLater(() => {
            if (root.wirelessInterfaces.length > 0) {
                const activeWireless = root.wirelessInterfaces.find(iface => {
                    return isConnectedState(iface.state);
                });
                if (activeWireless && activeWireless.device) {
                    getWirelessDeviceDetails(activeWireless.device, () => {});
                }
            }

            if (root.ethernetInterfaces.length > 0) {
                const activeEthernet = root.ethernetInterfaces.find(iface => {
                    return isConnectedState(iface.state);
                });
                if (activeEthernet && activeEthernet.device) {
                    getEthernetDeviceDetails(activeEthernet.device, () => {});
                }
            }
        }, 2000);
    }

    Component {
        id: commandProc

        CommandProcess {}
    }

    Component {
        id: apComp

        AccessPoint {}
    }

    Component {
        id: ethComp

        EthernetDevice {}
    }

    Component {
        id: physicalCheckProc

        Process {
            id: proc

            property var callback: null

            stdout: StdioCollector {
                id: stdoutCollector
            }

            stderr: StdioCollector {
                id: stderrCollector
            }

            onExited: code => { // qmllint disable signal-handler-parameters
                Qt.callLater(() => {
                    const callback = proc.callback;
                    const result = {
                        success: code === 0,
                        output: stdoutCollector.text ?? "",
                        error: stderrCollector.text ?? "",
                        exitCode: code
                    };

                    proc.destroy();
                    callback?.(result);
                });
            }
        }
    }

    Timer {
        id: connectionCheckTimer

        interval: 25000
        onTriggered: {
            if (root.pendingConnection) {
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;

                if (!connected && root.pendingConnection.callback) {
                    let foundPasswordError = false;
                    for (let i = 0; i < root.activeProcesses.length; i++) {
                        const proc = root.activeProcesses[i];
                        if (proc && proc.stderr && proc.stderr.text) {
                            const error = proc.stderr.text.trim();
                            if (error && error.length > 0) {
                                if (root.isConnectionCommand(proc.cmdArgs)) {
                                    const needsPassword = root.detectPasswordRequired(error);

                                    if (needsPassword && !proc.callbackCalled && root.pendingConnection) {
                                        const pending = root.pendingConnection;
                                        root.pendingConnection = null;
                                        immediateCheckTimer.stop();
                                        immediateCheckTimer.checkCount = 0;
                                        proc.callbackCalled = true;
                                        const result = {
                                            success: false,
                                            output: (proc.stdout && proc.stdout.text) ? proc.stdout.text : "",
                                            error: error,
                                            exitCode: -1,
                                            needsPassword: true
                                        };
                                        if (pending.callback) {
                                            pending.callback(result);
                                        }
                                        if (proc.callback && proc.callback !== pending.callback) {
                                            proc.callback(result);
                                        }
                                        foundPasswordError = true;
                                        break;
                                    }
                                }
                            }
                        }
                    }

                    if (!foundPasswordError) {
                        const pending = root.pendingConnection;
                        const failedSsid = pending.ssid;
                        root.pendingConnection = null;
                        immediateCheckTimer.stop();
                        immediateCheckTimer.checkCount = 0;
                        root.connectionFailed(failedSsid);
                        pending.callback({
                            success: false,
                            output: "",
                            error: "Connection timeout",
                            exitCode: -1,
                            needsPassword: false
                        });
                    }
                } else if (connected) {
                    root.pendingConnection = null;
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                }
            }
        }
    }

    Timer {
        id: immediateCheckTimer

        property int checkCount: 0

        interval: 500
        repeat: true
        triggeredOnStart: false

        onTriggered: {
            if (root.pendingConnection) {
                checkCount++;
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;

                if (connected) {
                    connectionCheckTimer.stop();
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                    if (root.pendingConnection.callback) {
                        root.pendingConnection.callback({
                            success: true,
                            output: "Connected",
                            error: "",
                            exitCode: 0
                        });
                    }
                    root.pendingConnection = null;
                } else {
                    for (let i = 0; i < root.activeProcesses.length; i++) {
                        const proc = root.activeProcesses[i];
                        if (proc && proc.stderr && proc.stderr.text) {
                            const error = proc.stderr.text.trim();
                            if (error && error.length > 0) {
                                if (root.isConnectionCommand(proc.cmdArgs)) {
                                    const needsPassword = root.detectPasswordRequired(error);

                                    if (needsPassword && !proc.callbackCalled && root.pendingConnection && root.pendingConnection.callback) {
                                        connectionCheckTimer.stop();
                                        immediateCheckTimer.stop();
                                        immediateCheckTimer.checkCount = 0;
                                        const pending = root.pendingConnection;
                                        root.pendingConnection = null;
                                        proc.callbackCalled = true;
                                        const result = {
                                            success: false,
                                            output: (proc.stdout && proc.stdout.text) ? proc.stdout.text : "",
                                            error: error,
                                            exitCode: -1,
                                            needsPassword: true
                                        };
                                        if (pending.callback) {
                                            pending.callback(result);
                                        }
                                        if (proc.callback && proc.callback !== pending.callback) {
                                            proc.callback(result);
                                        }
                                        return;
                                    }
                                }
                            }
                        }
                    }

                    if (checkCount >= 50) {
                        immediateCheckTimer.stop();
                        immediateCheckTimer.checkCount = 0;
                    }
                }
            } else {
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
            }
        }
    }

    Process {
        id: dataUsageProc

        property string iface
        property var cb

        stdout: StdioCollector {
            onStreamFinished: {
                const nums = text.trim().split("\n").map(n => parseInt(n.trim(), 10)).filter(n => !isNaN(n));
                if (nums.length < 2) {
                    if (dataUsageProc.cb)
                        dataUsageProc.cb("");
                    return;
                }
                const human = Units.formatBytes(nums[0] + nums[1]);
                root.ethernetDataUsage = human;
                if (dataUsageProc.cb)
                    dataUsageProc.cb(human);
            }
        }
    }

    Process {
        id: speedProc

        stdout: StdioCollector {
            onStreamFinished: {
                const mbit = parseInt(text.trim(), 10);
                // Disconnected/virtual interfaces report -1 or nothing.
                if (isNaN(mbit) || mbit <= 0) {
                    root.ethernetSpeed = "";
                } else if (mbit >= 1000) {
                    const gbps = mbit / 1000;
                    // TRANSLATORS: %1 = a number
                    root.ethernetSpeed = Tr.tr("%1 Gbps").arg(Number.isInteger(gbps) ? gbps : gbps.toFixed(1));
                } else {
                    // TRANSLATORS: %1 = a number
                    root.ethernetSpeed = Tr.tr("%1 Mbps").arg(mbit);
                }
            }
        }
    }

    Timer {
        id: apPruneTimer

        onTriggered: root.pruneExpiredNetworks()
    }

    Process {
        id: rescanProc

        command: ["nmcli", "dev", root.nmcliCommandWifi, "list", "--rescan", "yes"]
        onExited: root.getNetworks(undefined, true) // qmllint disable signal-handler-parameters
    }

    Process {
        id: monitorProc

        running: true
        command: ["nmcli", "monitor"]
        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8"
            })
        stdout: SplitParser {
            onRead: root.refreshOnConnectionChange()
        }
        onExited: monitorRestartTimer.start() // qmllint disable signal-handler-parameters
    }

    Timer {
        id: monitorRestartTimer

        interval: 2000
        onTriggered: {
            monitorProc.running = true;
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.nmcli"
        defaultLogLevel: LoggingCategory.Info
    }

    component CommandProcess: Process {
        id: proc

        property var callback: null
        property list<string> cmdArgs: []
        property bool callbackCalled: false
        property int exitCode: 0

        signal processFinished

        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8"
            })

        stdout: StdioCollector {
            id: stdoutCollector
        }

        stderr: StdioCollector {
            id: stderrCollector

            onStreamFinished: {
                const error = text.trim();
                if (error && error.length > 0) {
                    const output = (stdoutCollector && stdoutCollector.text) ? stdoutCollector.text : "";
                    root.handlePasswordRequired(proc, error, output, -1);
                }
            }
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            exitCode = code;

            Qt.callLater(() => {
                if (callbackCalled) {
                    processFinished();
                    return;
                }

                if (proc.callback) {
                    const output = (stdoutCollector && stdoutCollector.text) ? stdoutCollector.text : "";
                    const error = (stderrCollector && stderrCollector.text) ? stderrCollector.text : "";
                    const success = exitCode === 0;
                    const cmdIsConnection = isConnectionCommand(proc.cmdArgs);

                    if (root.handlePasswordRequired(proc, error, output, exitCode)) {
                        processFinished();
                        return;
                    }

                    const needsPassword = cmdIsConnection && root.detectPasswordRequired(error);

                    if (!success && cmdIsConnection && root.pendingConnection) {
                        const failedSsid = root.pendingConnection.ssid;
                        root.connectionFailed(failedSsid);
                    }

                    callbackCalled = true;
                    callback({
                        success: success,
                        output: output,
                        error: error,
                        exitCode: proc.exitCode,
                        needsPassword: needsPassword || false
                    });
                    processFinished();
                } else {
                    processFinished();
                }
            });
        }
    }

    component AccessPoint: QtObject {
        required property var lastIpcObject
        readonly property string ssid: lastIpcObject.ssid
        readonly property string bssid: lastIpcObject.bssid
        readonly property int strength: lastIpcObject.strength
        readonly property int frequency: lastIpcObject.frequency
        readonly property bool active: lastIpcObject.active
        readonly property string security: lastIpcObject.security
        readonly property bool isSecure: security.length > 0
    }

    component EthernetDevice: QtObject {
        required property var lastIpcObject
        readonly property string iface: lastIpcObject.interface
        readonly property string type: lastIpcObject.type
        readonly property string state: lastIpcObject.state
        readonly property string connection: lastIpcObject.connection
        readonly property bool connected: lastIpcObject.connected
        readonly property string ipAddress: lastIpcObject.ipAddress ?? ""
        readonly property string gateway: lastIpcObject.gateway ?? ""
        readonly property var dns: lastIpcObject.dns ?? []
        readonly property string ipv6Address: lastIpcObject.ipv6Address ?? ""
        readonly property string ipv6Gateway: lastIpcObject.ipv6Gateway ?? ""
        readonly property var ipv6Dns: lastIpcObject.ipv6Dns ?? []
        readonly property string subnet: lastIpcObject.subnet ?? ""
        readonly property string macAddress: lastIpcObject.macAddress ?? ""
        readonly property string speed: lastIpcObject.speed ?? ""
    }
}
