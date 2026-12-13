pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.utils

Singleton {
    id: root

    property bool initialized: false
    property bool available: true
    property var missingDeps: []

    property bool active: false
    property bool starting: false
    property bool stopping: false
    readonly property bool busy: starting || stopping

    property bool daemonRunning: false
    property string apInterface: ""
    property string activeSsid: ""
    property string wifiInterface: "wlo1"
    property string activeInternetIface: ""
    property string detectedInternetIface: ""
    property var availableInternetIfaces: []
    property int channel: 0
    property int frequency: 0
    property int staChannel: 0
    property int staFrequency: 0
    property bool staNoIr: false
    property string staSsid: ""
    property bool kernelModulesPresent: true
    property string gateway: "192.168.12.1"
    property var clients: []
    property string lastError: ""
    property string hostname: ""

    property alias ssid: storeAdapter.ssid
    property alias password: storeAdapter.password
    property alias open: storeAdapter.open
    property alias band: storeAdapter.band
    property alias internetIface: storeAdapter.internetIface
    property alias bypassDnsRedirect: storeAdapter.bypassDnsRedirect

    readonly property string logPath: `${Paths.state}/hotspot.log`
    property bool _retryWithoutDns: false
    property bool _pendingStartAfterStop: false
    property int _startPollCount: 0
    property int _stopPollCount: 0
    property string _pendingResolvedIface: ""
    property bool _pendingNoDns: false
    property bool _storeLoaded: false
    property var _probeCallbacks: []
    property var _ifaceDns: ({})
    property var _resolvDns: []

    function generatePassword(): string {
        const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
        let out = "";
        for (let i = 0; i < 12; i++)
            out += chars.charAt(Math.floor(Math.random() * chars.length));
        return out;
    }

    function regeneratePassword(): void {
        storeAdapter.password = generatePassword();
        saveSettings();
    }

    function saveSettings(): void {
        saveTimer.restart();
    }

    function updateSettings(newSsid: string, newPassword: string, newOpen: bool, newBand: string, newInternetIface: string, newBypassDns: bool): void {
        storeAdapter.ssid = newSsid.trim();
        storeAdapter.password = newPassword;
        storeAdapter.open = newOpen;
        storeAdapter.band = newBand || "auto";
        storeAdapter.internetIface = newInternetIface || "";
        storeAdapter.bypassDnsRedirect = newBypassDns;
        saveTimer.stop();
        hotspotStore.writeAdapter();
    }

    function copyPassword(): void {
        if (root.open || !root.password)
            return;
        Quickshell.execDetached(["wl-copy", "--", root.password]);
        Toaster.toast(Tr.tr("Password copied"), Tr.tr("Hotspot password copied to clipboard"), "content_copy", Toast.Success);
    }

    function copyCredentials(): void {
        const text = root.open
            ? `SSID: ${root.ssid}`
            : `SSID: ${root.ssid}\nPassword: ${root.password}`;
        Quickshell.execDetached(["wl-copy", "--", text]);
        Toaster.toast(Tr.tr("Hotspot details copied"), root.ssid, "content_copy", Toast.Success);
    }

    function refreshStatus(callback: var): void {
        if (probeProc.running) {
            if (callback)
                _probeCallbacks.push(callback);
            return;
        }
        if (callback)
            _probeCallbacks.push(callback);
        probeProc.running = true;
    }

    function refreshClients(): void {
        if (!root.active || !root.apInterface || clientsProc.running)
            return;
        clientsProc.command = ["pkexec", "/usr/bin/create_ap", "--list-clients", root.apInterface];
        clientsProc.running = true;
    }

    function start(): void {
        if (root.busy)
            return;

        if (!root.available) {
            const msg = Tr.tr("Missing required tools: %1").arg(root.missingDeps.join(", "));
            root.lastError = msg;
            Toaster.toast(Tr.tr("Hotspot unavailable"), msg, "wifi_tethering_off", Toast.Error);
            return;
        }

        const cleanSsid = root.ssid.trim();
        if (cleanSsid.length === 0 || cleanSsid.length > 32) {
            const msg = Tr.tr("SSID must be between 1 and 32 characters");
            root.lastError = msg;
            Toaster.toast(Tr.tr("Invalid hotspot SSID"), msg, "wifi_tethering_off", Toast.Error);
            return;
        }

        if (!root.open && (root.password.length < 8 || root.password.length > 63)) {
            const msg = Tr.tr("WPA2 password must be 8–63 characters");
            root.lastError = msg;
            Toaster.toast(Tr.tr("Invalid hotspot password"), msg, "wifi_tethering_off", Toast.Error);
            return;
        }

        root.lastError = "";
        root.starting = true;
        root._retryWithoutDns = false;

        refreshStatus(() => {
            if (!root.starting)
                return;

            if (root.active || root.daemonRunning) {
                root.starting = false;
                return;
            }

            if (root.staFrequency >= 5000 && root.staNoIr && root.band !== "5") {
                const msg = Tr.tr("Wi-Fi is on 5 GHz DFS/No-IR channel %1. Switch to a 2.4 GHz network to share Wi-Fi simultaneously.").arg(root.staChannel);
                root.starting = false;
                root.lastError = msg;
                Toaster.toast(Tr.tr("Cannot share 5 GHz DFS channel"), msg, "wifi_tethering_off", Toast.Warning, 7000);
                return;
            }

            _launchDaemon(false);
        });
    }

    function stop(): void {
        if (root.stopping || (!root.active && !root.starting && !root.daemonRunning))
            return;

        root.starting = false;
        startPollTimer.stop();
        stopPollTimer.stop();
        root.stopping = true;
        root.lastError = "";
        const target = root.wifiInterface || root.apInterface || "wlo1";
        stopProc.command = ["pkexec", "/usr/bin/create_ap", "--stop", target];
        stopProc.running = true;
    }

    function toggle(): void {
        if (root.active)
            stop();
        else
            start();
    }

    function restart(): void {
        if (!root.active) {
            start();
            return;
        }
        root._pendingStartAfterStop = true;
        stop();
    }

    function _launchDaemon(forceNoDns: bool): void {
        const wifiIf = root.wifiInterface || "wlo1";
        const inetIf = root.internetIface || root.detectedInternetIface || wifiIf;
        const useNoDns = forceNoDns || root.bypassDnsRedirect || !root.kernelModulesPresent;

        let targetBand = root.band;
        if (targetBand === "auto") {
            if (root.staFrequency >= 5000 && !root.staNoIr)
                targetBand = "5";
            else
                targetBand = "2.4";
        }

        const args = [
            "pkexec",
            "/usr/bin/create_ap",
            "--daemon",
            "--logfile", root.logPath,
            "--freq-band", targetBand
        ];

        if (targetBand === "2.4")
            args.push("--ieee80211n");
        else
            args.push("--ieee80211ac");

        if (root.staChannel > 0) {
            const staIs24 = root.staFrequency > 0 && root.staFrequency < 3000;
            if ((targetBand === "2.4" && staIs24) || (targetBand === "5" && !staIs24))
                args.push("-c", String(root.staChannel));
        }

        if (useNoDns)
            args.push("--no-dns", "--dhcp-dns", root._resolveDhcpDns(inetIf));

        args.push(wifiIf, inetIf, root.ssid.trim());
        if (!root.open)
            args.push(root.password);

        root._pendingResolvedIface = inetIf;
        root._pendingNoDns = useNoDns;

        prepLogProc.pendingArgs = args;
        prepLogProc.command = ["sh", "-c", 'mkdir -p "$1" && rm -f "$2" && : > "$2" && chmod 644 "$2"', "sh", Paths.state, root.logPath];
        prepLogProc.running = true;
    }

    function _resolveDhcpDns(inetIf: string): string {
        const list = [];
        const addAll = items => {
            if (!items)
                return;
            for (const ip of items) {
                if (ip && !list.includes(ip))
                    list.push(ip);
            }
        };
        addAll(root._ifaceDns[inetIf]);
        addAll(root._resolvDns);
        addAll(["1.1.1.1", "8.8.8.8"]);
        return list.slice(0, 3).join(",");
    }

    function _ensureDefaults(): void {
        if (!root._storeLoaded)
            return;
        let changed = false;
        if (!storeAdapter.ssid || storeAdapter.ssid.trim().length === 0 || (!root.initialized && storeAdapter.ssid === "Caelestia-Hotspot" && root.hostname)) {
            const base = root.hostname ? `${root.hostname}-Hotspot` : "Caelestia-Hotspot";
            storeAdapter.ssid = base.slice(0, 32);
            changed = true;
        }
        if (!storeAdapter.password || storeAdapter.password.length < 8) {
            storeAdapter.password = generatePassword();
            changed = true;
        }
        if (changed)
            hotspotStore.writeAdapter();
        if (root.hostname || !probeProc.running)
            root.initialized = true;
    }

    function _extractLogError(logText: string): string {
        if (!logText)
            return Tr.tr("Failed to start hotspot");
        const lines = logText.trim().split("\n").map(l => l.trim()).filter(l => l.length > 0);
        for (let i = lines.length - 1; i >= 0; i--) {
            const l = lines[i];
            if (l.startsWith("ERROR:") || l.startsWith("Error:") || l.includes("RULE_INSERT failed") || l.includes("Warning:") || l.includes("Failed") || l.includes("failed"))
                return l.replace(/^ERROR:\s*/i, "");
        }
        return lines[lines.length - 1] || Tr.tr("Failed to start hotspot");
    }

    Component.onCompleted: refreshStatus(null)

    Component.onDestruction: {
        if (saveTimer.running) {
            saveTimer.stop();
            hotspotStore.writeAdapter();
        }
    }

    Connections {
        function onActiveChanged(): void {
            if (!root.busy)
                root.refreshStatus(null);
        }

        function onWifiEnabledChanged(): void {
            if (!root.busy)
                root.refreshStatus(null);
        }

        target: Nmcli
    }

    Timer {
        id: saveTimer

        interval: 250
        repeat: false
        onTriggered: hotspotStore.writeAdapter()
    }

    Timer {
        id: stopPollTimer

        interval: 400
        repeat: true
        onTriggered: {
            root._stopPollCount++;
            root.refreshStatus(() => {
                if (!root.stopping) {
                    stopPollTimer.stop();
                    return;
                }
                if ((!root.active && !root.daemonRunning) || root._stopPollCount >= 15) {
                    stopPollTimer.stop();
                    root.stopping = false;
                    if (root._pendingStartAfterStop) {
                        root._pendingStartAfterStop = false;
                        if (!root.active && !root.daemonRunning)
                            root.start();
                    }
                }
            });
        }
    }

    Timer {
        id: startPollTimer

        interval: 600
        repeat: true
        onTriggered: {
            root._startPollCount++;
            root.refreshStatus(() => {
                if (!root.starting) {
                    startPollTimer.stop();
                    return;
                }
                if (root.active && (root.channel > 0 || root._startPollCount >= 25)) {
                    startPollTimer.stop();
                    root.starting = false;
                    root.activeInternetIface = root._pendingResolvedIface;
                    root.refreshClients();
                    Toaster.toast(
                        Tr.tr("Hotspot enabled"),
                        Tr.tr("%1 (%2)").arg(root.activeSsid || root.ssid).arg(root.activeInternetIface || root.wifiInterface),
                        "wifi_tethering",
                        Toast.Success
                    );
                    return;
                }
                if (root._startPollCount >= 25 || (root._startPollCount >= 3 && !root.daemonRunning && !root.active)) {
                    startPollTimer.stop();
                    logReadProc.running = true;
                } else if (root._startPollCount >= 3) {
                    logCheckEarlyProc.running = true;
                }
            });
        }
    }

    FileView {
        id: hotspotStore

        path: `${Paths.state}/hotspot.json`
        printErrors: false
        onLoaded: {
            root._storeLoaded = true;
            root._ensureDefaults();
        }
        onLoadFailed: err => { // qmllint disable signal-handler-parameters
            if (err === FileViewError.FileNotFound) {
                root._storeLoaded = true;
                root._ensureDefaults();
            }
        }

        JsonAdapter {
            id: storeAdapter

            property string ssid: ""
            property string password: ""
            property bool open: false
            property string band: "auto"
            property string internetIface: ""
            property bool bypassDnsRedirect: false
        }
    }

    Process {
        id: prepLogProc

        property var pendingArgs: []

        onExited: code => { // qmllint disable signal-handler-parameters
            if (code !== 0) {
                root.starting = false;
                root.lastError = Tr.tr("Failed to prepare hotspot log");
                Toaster.toast(Tr.tr("Hotspot failed"), root.lastError, "wifi_tethering_off", Toast.Error);
                return;
            }
            launchProc.command = prepLogProc.pendingArgs;
            launchProc.running = true;
        }
    }

    Process {
        id: launchProc

        stderr: StdioCollector {
            id: launchErr
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            if (code !== 0) {
                root.starting = false;
                root.lastError = launchErr.text.trim() || Tr.tr("Authentication failed or cancelled");
                Toaster.toast(Tr.tr("Hotspot failed"), root.lastError, "wifi_tethering_off", Toast.Error);
                return;
            }
            root._startPollCount = 0;
            startPollTimer.start();
        }
    }

    Process {
        id: logCheckEarlyProc

        command: ["cat", root.logPath]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.starting)
                    return;
                if (text.includes("Doing cleanup.. done") || text.includes("ERROR:") || text.includes("Error:") || text.includes("RULE_INSERT failed")) {
                    startPollTimer.stop();
                    if (!root._pendingNoDns && !root._retryWithoutDns && (text.includes("REDIRECT") || text.includes("RULE_INSERT failed"))) {
                        root._retryWithoutDns = true;
                        root._launchDaemon(true);
                        return;
                    }
                    root.starting = false;
                    root.lastError = root._extractLogError(text);
                    Toaster.toast(Tr.tr("Hotspot failed"), root.lastError, "wifi_tethering_off", Toast.Error);
                }
            }
        }
    }

    Process {
        id: logReadProc

        command: ["cat", root.logPath]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root._pendingNoDns && !root._retryWithoutDns && (text.includes("REDIRECT") || text.includes("RULE_INSERT failed"))) {
                    root._retryWithoutDns = true;
                    root._launchDaemon(true);
                    return;
                }
                root.starting = false;
                root.lastError = root._extractLogError(text);
                Toaster.toast(Tr.tr("Hotspot failed"), root.lastError, "wifi_tethering_off", Toast.Error);
            }
        }
    }

    Process {
        id: stopProc

        stderr: StdioCollector {
            id: stopErr
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            root.clients = [];
            const prevSsid = root.activeSsid || root.ssid;
            if (code !== 0 && stopErr.text.trim().length > 0) {
                root.stopping = false;
                root._pendingStartAfterStop = false;
                root.lastError = stopErr.text.trim();
                Toaster.toast(Tr.tr("Failed to stop hotspot"), root.lastError, "wifi_tethering_off", Toast.Error);
                root.refreshStatus(null);
                return;
            }
            Toaster.toast(Tr.tr("Hotspot disabled"), prevSsid, "wifi_tethering_off", Toast.Info);
            root._stopPollCount = 0;
            stopPollTimer.start();
        }
    }

    Process {
        id: clientsProc

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const list = [];
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim();
                    if (!line || line.startsWith("MAC"))
                        continue;
                    const parts = line.split(/\s+/);
                    if (parts.length >= 3) {
                        list.push({
                            mac: parts[0],
                            ip: parts[1] === "*" ? "" : parts[1],
                            hostname: parts[2] === "*" ? "" : parts.slice(2).join(" ")
                        });
                    }
                }
                root.clients = list;
            }
        }
    }

    Process {
        id: probeProc

        command: [
            "python3", "-c",
            "import json, os, re, shutil, subprocess\n" +
            "def run(cmd):\n" +
            "    try:\n" +
            "        p = subprocess.run(cmd, capture_output=True, text=True, timeout=3)\n" +
            "        return p.returncode, p.stdout\n" +
            "    except Exception:\n" +
            "        return 1, ''\n" +
            "missing = [b for b in ('create_ap', 'hostapd', 'dnsmasq') if not shutil.which(b)]\n" +
            "_, iw_out = run(['iw', 'dev'])\n" +
            "ifaces = []\n" +
            "cur = None\n" +
            "phy = None\n" +
            "for raw in iw_out.splitlines():\n" +
            "    s = raw.strip()\n" +
            "    if s.startswith('phy#'):\n" +
            "        phy = s.split('#', 1)[1]\n" +
            "    elif s.startswith('Interface '):\n" +
            "        cur = {'iface': s.split()[1], 'phy': phy or '0', 'type': '', 'ssid': '', 'channel': 0, 'freq': 0}\n" +
            "        ifaces.append(cur)\n" +
            "    elif raw.startswith('\\t') and not raw.startswith('\\t\\t'):\n" +
            "        cur = None\n" +
            "    elif cur is not None:\n" +
            "        if s.startswith('type '):\n" +
            "            cur['type'] = s.split()[1]\n" +
            "        elif s.startswith('ssid '):\n" +
            "            cur['ssid'] = s[5:]\n" +
            "        elif s.startswith('channel '):\n" +
            "            m = re.search(r'channel\\s+(\\d+)\\s+\\((\\d+)\\s+MHz', s)\n" +
            "            if m:\n" +
            "                cur['channel'] = int(m.group(1))\n" +
            "                cur['freq'] = int(m.group(2))\n" +
            "ap = next((i for i in ifaces if i['type'] == 'AP'), None)\n" +
            "sta = next((i for i in ifaces if i['type'] == 'managed'), None)\n" +
            "sta_no_ir = False\n" +
            "if sta and sta['freq'] > 0:\n" +
            "    _, ch_out = run(['iw', 'phy' + sta['phy'], 'channels'])\n" +
            "    in_freq = False\n" +
            "    for raw in ch_out.splitlines():\n" +
            "        s = raw.strip()\n" +
            "        if s.startswith('* '):\n" +
            "            in_freq = (str(sta['freq']) + ' MHz') in s\n" +
            "        elif in_freq:\n" +
            "            if 'No IR' in s or 'Radar detection' in s:\n" +
            "                sta_no_ir = True\n" +
            "_, rt_out = run(['ip', '-o', 'route', 'get', '1.1.1.1'])\n" +
            "m_dev = re.search(r'\\bdev\\s+(\\S+)', rt_out)\n" +
            "det_inet = m_dev.group(1) if m_dev else ''\n" +
            "skip = {'lo', 'docker0'}\n" +
            "if ap:\n" +
            "    skip.add(ap['iface'])\n" +
            "net_ifaces = []\n" +
            "try:\n" +
            "    for n in sorted(os.listdir('/sys/class/net')):\n" +
            "        if n in skip or n.startswith('veth') or n.startswith('br-') or n.startswith('p2p-'):\n" +
            "            continue\n" +
            "        net_ifaces.append(n)\n" +
            "except Exception:\n" +
            "    pass\n" +
            "_, uname_rel = run(['uname', '-r'])\n" +
            "_, uname_node = run(['uname', '-n'])\n" +
            "def valid_client_dns(ip):\n" +
            "    m = re.match(r'^(\\d+)\\.(\\d+)\\.(\\d+)\\.(\\d+)$', ip)\n" +
            "    if not m:\n" +
            "        return False\n" +
            "    a, b, c, d = (int(x) for x in m.groups())\n" +
            "    if any(x > 255 for x in (a, b, c, d)):\n" +
            "        return False\n" +
            "    if a in (0, 127) or (a == 169 and b == 254) or (a == 100 and 64 <= b <= 127):\n" +
            "        return False\n" +
            "    return True\n" +
            "iface_dns = {}\n" +
            "rc_nm, nm_out = run(['nmcli', '-t', '-f', 'GENERAL.DEVICE,IP4.DNS', 'dev', 'show'])\n" +
            "if rc_nm == 0:\n" +
            "    cur_dev = ''\n" +
            "    for raw in nm_out.splitlines():\n" +
            "        s = raw.strip()\n" +
            "        if s.startswith('GENERAL.DEVICE:'):\n" +
            "            cur_dev = s.split(':', 1)[1].strip()\n" +
            "        elif cur_dev and s.startswith('IP4.DNS'):\n" +
            "            val = s.split(':', 1)[1].strip()\n" +
            "            for ip in val.replace('|', ',').split(','):\n" +
            "                ip = ip.strip()\n" +
            "                if valid_client_dns(ip):\n" +
            "                    iface_dns.setdefault(cur_dev, [])\n" +
            "                    if ip not in iface_dns[cur_dev]:\n" +
            "                        iface_dns[cur_dev].append(ip)\n" +
            "resolv_dns = []\n" +
            "try:\n" +
            "    with open('/etc/resolv.conf', 'r', encoding='utf-8', errors='ignore') as f:\n" +
            "        for line in f:\n" +
            "            parts = line.strip().split()\n" +
            "            if len(parts) >= 2 and parts[0] == 'nameserver' and valid_client_dns(parts[1]) and parts[1] not in resolv_dns:\n" +
            "                resolv_dns.append(parts[1])\n" +
            "except Exception:\n" +
            "    pass\n" +
            "my_pid = os.getpid()\n" +
            "daemon_running = False\n" +
            "ctrl_flags = {'--stop', '--list-clients', '--list-running', '--fix-unmanaged', '--help', '-h', '--version'}\n" +
            "try:\n" +
            "    for p in os.listdir('/proc'):\n" +
            "        if not p.isdigit() or int(p) == my_pid:\n" +
            "            continue\n" +
            "        try:\n" +
            "            with open('/proc/' + p + '/cmdline', 'rb') as f:\n" +
            "                args = [a.decode('utf-8', 'ignore') for a in f.read().split(b'\\x00') if a]\n" +
            "        except Exception:\n" +
            "            continue\n" +
            "        if not args:\n" +
            "            continue\n" +
            "        is_create_ap = (args[0] == '/usr/bin/create_ap') or (len(args) > 1 and (args[0].endswith('bash') or args[0] == 'pkexec') and args[1] == '/usr/bin/create_ap')\n" +
            "        if is_create_ap and not any(a in ctrl_flags for a in args):\n" +
            "            daemon_running = True\n" +
            "            break\n" +
            "except Exception:\n" +
            "    pass\n" +
            "if not daemon_running:\n" +
            "    try:\n" +
            "        for name in os.listdir('/tmp'):\n" +
            "            if name.startswith('create_ap.') and '.conf.' in name:\n" +
            "                pid_file = '/tmp/' + name + '/pid'\n" +
            "                if os.path.isfile(pid_file):\n" +
            "                    pid_txt = open(pid_file).read().strip()\n" +
            "                    if pid_txt.isdigit() and os.path.isdir('/proc/' + pid_txt):\n" +
            "                        daemon_running = True\n" +
            "                        break\n" +
            "    except Exception:\n" +
            "        pass\n" +
            "kmod_ok = os.path.isdir('/lib/modules/' + uname_rel.strip())\n" +
            "print(json.dumps({\n" +
            "    'missing': missing,\n" +
            "    'ap': ap,\n" +
            "    'daemonRunning': daemon_running,\n" +
            "    'sta': sta,\n" +
            "    'staNoIr': sta_no_ir,\n" +
            "    'detectedInet': det_inet,\n" +
            "    'netIfaces': net_ifaces,\n" +
            "    'kernelModulesPresent': kmod_ok,\n" +
            "    'hostname': uname_node.strip(),\n" +
            "    'ifaceDns': iface_dns,\n" +
            "    'resolvDns': resolv_dns,\n" +
            "}))\n"
        ]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim());
                    root.missingDeps = data.missing || [];
                    root.available = root.missingDeps.length === 0;
                    root.hostname = data.hostname || "";
                    root.daemonRunning = !!data.daemonRunning;
                    root.kernelModulesPresent = !!data.kernelModulesPresent;
                    root.detectedInternetIface = data.detectedInet || "";
                    root.availableInternetIfaces = data.netIfaces || [];
                    root._ifaceDns = data.ifaceDns || ({});
                    root._resolvDns = data.resolvDns || [];

                    if (data.sta) {
                        root.wifiInterface = data.sta.iface || "wlo1";
                        root.staChannel = data.sta.channel || 0;
                        root.staFrequency = data.sta.freq || 0;
                        root.staSsid = data.sta.ssid || "";
                        root.staNoIr = !!data.staNoIr;
                    } else {
                        root.staChannel = 0;
                        root.staFrequency = 0;
                        root.staSsid = "";
                        root.staNoIr = false;
                    }

                    if (data.ap) {
                        const wasActive = root.active;
                        root.active = true;
                        root.apInterface = data.ap.iface || "ap0";
                        root.activeSsid = data.ap.ssid || root.ssid;
                        root.channel = data.ap.channel || 0;
                        root.frequency = data.ap.freq || 0;
                        if (!root.activeInternetIface)
                            root.activeInternetIface = root.internetIface || root.detectedInternetIface || root.wifiInterface;
                        if (!wasActive)
                            root.refreshClients();
                    } else {
                        root.active = false;
                        root.apInterface = "";
                        root.activeSsid = "";
                        root.channel = 0;
                        root.frequency = 0;
                        root.activeInternetIface = "";
                        root.clients = [];
                    }

                    if (!root.initialized && root._storeLoaded)
                        root._ensureDefaults();
                } catch (e) {
                    console.warn("Hotspot probe parse failed:", e);
                }

                const cbs = root._probeCallbacks;
                root._probeCallbacks = [];
                for (const cb of cbs)
                    cb();
            }
        }
    }
}
