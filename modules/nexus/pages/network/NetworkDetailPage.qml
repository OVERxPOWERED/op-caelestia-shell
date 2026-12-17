pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

// Detail / settings sub-page for an active or saved Wi-Fi network.
PageBase {
    id: root

    readonly property string ssid: nState.selectedNetworkSsid
    property string profileUuid: nState.selectedConnectionUuid || Nmcli.resolveWifiUuid(nState.selectedNetworkSsid)
    readonly property string connRef: root.profileUuid || root.ssid
    readonly property bool useUuid: root.profileUuid.length > 0
    readonly property var ap: Nmcli.findNetwork(root.ssid)
    readonly property var details: Nmcli.wirelessDeviceDetails
    readonly property bool isActive: !!Nmcli.active && Nmcli.active.ssid === root.ssid

    property bool profileLoaded: false
    property bool savingProfile: false
    property bool connectingNow: false
    property string saveError: ""

    // General profile state
    property string profileName: ""
    property bool autoconnect: true
    property int autoconnectPriority: 0
    property bool allUsers: true
    property string metered: "unknown"

    // Wi-Fi settings state
    property string keyMgmt: ""
    property bool wifiHidden: false
    property string wifiBand: ""
    property string wifiBssid: ""
    property string macPreset: "" // "" | "preserve" | "permanent" | "random" | "stable" | "custom"
    property string customMac: ""
    property string wifiMtu: ""

    // Password & QR sharing state
    property bool passwordLoaded: false
    property bool passwordRevealed: false
    property bool loadingPassword: false
    property bool savingPassword: false
    property bool showQr: false
    property string storedPassword: ""

    // Snapshots for change tracking
    property string origProfileName: ""
    property bool origAutoconnect: true
    property int origAutoconnectPriority: 0
    property bool origAllUsers: true
    property string origMetered: "unknown"
    property bool origWifiHidden: false
    property string origWifiBand: ""
    property string origWifiBssid: ""
    property string origMacPreset: ""
    property string origCustomMac: ""
    property string origWifiMtu: ""

    readonly property bool supportsPsk: root.keyMgmt === "wpa-psk" || root.keyMgmt === "sae"
    readonly property bool canShareQr: root.profileLoaded && (root.supportsPsk || root.keyMgmt === "" || root.keyMgmt === "none" || root.keyMgmt === "owe")
    readonly property string effectiveClonedMac: root.macPreset === "custom" ? root.customMac.trim() : root.macPreset
    readonly property string origEffectiveClonedMac: root.origMacPreset === "custom" ? root.origCustomMac.trim() : root.origMacPreset

    readonly property bool hasGeneralChanges: root.profileLoaded && (
        root.profileName.trim() !== root.origProfileName ||
        root.autoconnect !== root.origAutoconnect ||
        root.autoconnectPriority !== root.origAutoconnectPriority ||
        root.allUsers !== root.origAllUsers ||
        root.metered !== root.origMetered ||
        root.wifiHidden !== root.origWifiHidden ||
        root.wifiBand !== root.origWifiBand ||
        root.wifiBssid.trim() !== root.origWifiBssid ||
        root.effectiveClonedMac !== root.origEffectiveClonedMac ||
        root.wifiMtu.trim() !== root.origWifiMtu
    )
    readonly property bool hasChanges: root.hasGeneralChanges || ipv4Section.hasChanges || ipv6Section.hasChanges

    function isValidMac(mac: string): bool {
        return /^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$/.test(mac);
    }

    function syncSelects(): void {
        if (root.metered === "yes")
            meteredSelect.active = meteredYesItem;
        else if (root.metered === "no")
            meteredSelect.active = meteredNoItem;
        else
            meteredSelect.active = meteredAutoItem;

        if (root.wifiBand === "bg")
            bandSelect.active = band24Item;
        else if (root.wifiBand === "a")
            bandSelect.active = band5Item;
        else
            bandSelect.active = bandAutoItem;

        if (root.macPreset === "preserve")
            macSelect.active = macPreserveItem;
        else if (root.macPreset === "permanent")
            macSelect.active = macPermanentItem;
        else if (root.macPreset === "random")
            macSelect.active = macRandomItem;
        else if (root.macPreset === "stable")
            macSelect.active = macStableItem;
        else if (root.macPreset === "custom")
            macSelect.active = macCustomItem;
        else
            macSelect.active = macDefaultItem;
    }

    function loadProfile(): void {
        if (!root.connRef)
            return;
        Nmcli.getConnectionProfile(root.connRef, root.useUuid, false, cfg => {
            if (!cfg)
                return;
            if (cfg.uuid && !root.profileUuid)
                root.profileUuid = cfg.uuid;

            root.profileName = cfg.id || root.ssid;
            root.autoconnect = cfg.autoconnect;
            root.autoconnectPriority = cfg.autoconnectPriority;
            root.allUsers = cfg.allUsers;
            root.metered = cfg.metered || "unknown";

            root.keyMgmt = cfg.wifi.keyMgmt || "";
            root.wifiHidden = cfg.wifi.hidden;
            root.wifiBand = cfg.wifi.band || "";
            root.wifiBssid = cfg.wifi.bssid || "";
            root.wifiMtu = cfg.wifi.mtu || "";

            const mac = (cfg.wifi.clonedMac || "").trim();
            if (["", "preserve", "permanent", "random", "stable"].includes(mac)) {
                root.macPreset = mac;
                root.customMac = "";
            } else {
                root.macPreset = "custom";
                root.customMac = mac;
            }

            root.origProfileName = root.profileName.trim();
            root.origAutoconnect = root.autoconnect;
            root.origAutoconnectPriority = root.autoconnectPriority;
            root.origAllUsers = root.allUsers;
            root.origMetered = root.metered;
            root.origWifiHidden = root.wifiHidden;
            root.origWifiBand = root.wifiBand;
            root.origWifiBssid = root.wifiBssid.trim();
            root.origMacPreset = root.macPreset;
            root.origCustomMac = root.customMac.trim();
            root.origWifiMtu = root.wifiMtu.trim();

            root.syncSelects();
            ipv4Section.load(cfg.ipv4);
            ipv6Section.load(cfg.ipv6);
            root.profileLoaded = true;
        });
    }

    function revealPassword(): void {
        if (root.passwordRevealed) {
            root.passwordRevealed = false;
            return;
        }
        if (root.passwordLoaded) {
            root.passwordRevealed = true;
            return;
        }
        root.loadingPassword = true;
        Nmcli.getWifiPassword(root.connRef, root.useUuid, res => {
            root.loadingPassword = false;
            if (res && res.success) {
                root.storedPassword = res.password || "";
                passwordEditField.text = root.storedPassword;
                root.passwordLoaded = true;
                root.passwordRevealed = true;
            } else {
                Toaster.toast(Tr.tr("Could not read password"), res?.error || Tr.tr("Permission denied"), "lock", Toast.Error);
            }
        });
    }

    function toggleQr(): void {
        if (root.showQr) {
            root.showQr = false;
            return;
        }
        root.showQr = true;
        if (root.supportsPsk && !root.passwordLoaded && !root.loadingPassword) {
            root.loadingPassword = true;
            Nmcli.getWifiPassword(root.connRef, root.useUuid, res => {
                root.loadingPassword = false;
                if (res && res.success) {
                    root.storedPassword = res.password || "";
                    passwordEditField.text = root.storedPassword;
                    root.passwordLoaded = true;
                } else {
                    root.showQr = false;
                    Toaster.toast(Tr.tr("Could not read password"), res?.error || Tr.tr("Permission denied"), "lock", Toast.Error);
                }
            });
        }
    }

    function applyPasswordUpdate(): void {
        const pw = passwordEditField.text;
        if (pw.length < 8) {
            passwordEditField.isError = true;
            return;
        }
        root.savingPassword = true;
        Nmcli.updateWifiPassword(root.connRef, root.useUuid, pw, root.keyMgmt, res => {
            root.savingPassword = false;
            if (res && res.success) {
                root.storedPassword = pw;
                root.passwordLoaded = true;
                Toaster.toast(Tr.tr("Password updated"), root.ssid, "key", Toast.Success);
            } else {
                passwordEditField.isError = true;
                Toaster.toast(Tr.tr("Could not update password"), res?.error || "", "error", Toast.Error);
            }
        });
    }

    function saveProfile(): void {
        if (!root.connRef)
            return;
        root.saveError = "";

        if (!root.profileName.trim()) {
            profileNameRow.field.isError = true;
            return;
        }
        if (root.wifiBssid.trim() && !root.isValidMac(root.wifiBssid.trim())) {
            bssidRow.field.isError = true;
            return;
        }
        if (root.macPreset === "custom" && !root.isValidMac(root.customMac.trim())) {
            customMacRow.field.isError = true;
            return;
        }
        if (root.wifiMtu.trim() && (!/^\d+$/.test(root.wifiMtu.trim()) || parseInt(root.wifiMtu.trim(), 10) < 576)) {
            mtuRow.field.isError = true;
            return;
        }
        if (ipv4Section.hasChanges && !ipv4Section.validateForm())
            return;
        if (ipv6Section.hasChanges && !ipv6Section.validateForm())
            return;

        const changes = {};
        if (root.profileName.trim() !== root.origProfileName)
            changes.id = root.profileName.trim();
        if (root.autoconnect !== root.origAutoconnect)
            changes.autoconnect = root.autoconnect;
        if (root.autoconnectPriority !== root.origAutoconnectPriority)
            changes.autoconnectPriority = root.autoconnectPriority;
        if (root.allUsers !== root.origAllUsers)
            changes.allUsers = root.allUsers;
        if (root.metered !== root.origMetered)
            changes.metered = root.metered;

        const wifiChanges = {};
        let hasWifiChanges = false;
        if (root.wifiHidden !== root.origWifiHidden) {
            wifiChanges.hidden = root.wifiHidden;
            hasWifiChanges = true;
        }
        if (root.wifiBand !== root.origWifiBand) {
            wifiChanges.band = root.wifiBand;
            hasWifiChanges = true;
        }
        if (root.wifiBssid.trim() !== root.origWifiBssid) {
            wifiChanges.bssid = root.wifiBssid.trim();
            hasWifiChanges = true;
        }
        if (root.effectiveClonedMac !== root.origEffectiveClonedMac) {
            wifiChanges.clonedMac = root.effectiveClonedMac;
            hasWifiChanges = true;
        }
        if (root.wifiMtu.trim() !== root.origWifiMtu) {
            wifiChanges.mtu = root.wifiMtu.trim();
            hasWifiChanges = true;
        }
        if (hasWifiChanges)
            changes.wifi = wifiChanges;

        if (ipv4Section.hasChanges)
            changes.ipv4 = ipv4Section.toConfig();
        if (ipv6Section.hasChanges)
            changes.ipv6 = ipv6Section.toConfig();

        root.savingProfile = true;
        Nmcli.modifyConnectionProfile(root.connRef, root.useUuid, changes, true, result => {
            root.savingProfile = false;
            if (result && result.success) {
                root.origProfileName = root.profileName.trim();
                root.origAutoconnect = root.autoconnect;
                root.origAutoconnectPriority = root.autoconnectPriority;
                root.origAllUsers = root.allUsers;
                root.origMetered = root.metered;
                root.origWifiHidden = root.wifiHidden;
                root.origWifiBand = root.wifiBand;
                root.origWifiBssid = root.wifiBssid.trim();
                root.origMacPreset = root.macPreset;
                root.origCustomMac = root.customMac.trim();
                root.origWifiMtu = root.wifiMtu.trim();
                ipv4Section.markSaved();
                ipv6Section.markSaved();
                Toaster.toast(Tr.tr("Network settings saved"), root.profileName.trim(), "check", Toast.Success);
            } else {
                root.saveError = (result && result.error) ? result.error.trim().split("\n")[0] : Tr.tr("Failed to save settings");
                if (ipv4Section.hasChanges)
                    ipv4Section.markError();
                if (ipv6Section.hasChanges)
                    ipv6Section.markError();
            }
        });
    }

    onApChanged: {
        if (!nState.networkDetailsFromSaved && root.profileLoaded && !root.ap)
            nState.closeSubPage();
    }

    title: root.profileName || root.ssid || Tr.tr("Network")
    isSubPage: true

    Component.onCompleted: {
        Nmcli.getWirelessDeviceDetails("", () => {});
        loadProfile();
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // ---- Action buttons --------------------------------------------------
        ButtonRow {
            Layout.bottomMargin: root.showQr ? Tokens.spacing.medium : (Tokens.spacing.large - parent.spacing)
            Layout.alignment: Qt.AlignHCenter
            Layout.minimumWidth: Math.round(root.cappedWidth * (root.canShareQr ? 0.9 : 0.7))
            spacing: Tokens.spacing.small

            ButtonBase {
                id: forgetBtn

                fillWidth: true
                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3errorContainer
                inactiveOnColour: Colours.palette.m3onErrorContainer

                implicitWidth: forgetLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: forgetLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    if (root.useUuid)
                        Nmcli.deleteConnectionByUuid(root.profileUuid, () => {});
                    else
                        Nmcli.forgetNetwork(root.ssid, () => {});
                    root.nState.closeSubPage();
                }

                ColumnLayout {
                    id: forgetLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "delete"
                        color: forgetBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Forget")
                        color: forgetBtn.onColour
                    }
                }
            }

            ButtonBase {
                id: shareQrBtn

                visible: root.canShareQr
                fillWidth: true
                shapeMorph: true
                isRound: true
                inactiveColour: root.showQr ? Colours.palette.m3tertiaryContainer : Colours.palette.m3secondaryContainer
                inactiveOnColour: root.showQr ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSecondaryContainer

                implicitWidth: shareQrLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: shareQrLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: root.toggleQr()

                ColumnLayout {
                    id: shareQrLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "qr_code_2"
                        color: shareQrBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.showQr ? Tr.tr("Hide QR") : Tr.tr("Share QR")
                        color: shareQrBtn.onColour
                    }
                }
            }

            ButtonBase {
                id: connToggleBtn

                fillWidth: true
                shapeMorph: true
                isRound: true
                enabled: !root.connectingNow
                inactiveColour: Colours.palette.m3primaryContainer
                inactiveOnColour: Colours.palette.m3onPrimaryContainer

                implicitWidth: connToggleLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: connToggleLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    if (root.isActive) {
                        Nmcli.disconnectFromNetwork();
                        root.nState.closeSubPage();
                    } else if (root.useUuid) {
                        root.connectingNow = true;
                        Nmcli.activateConnectionByUuid(root.profileUuid, res => {
                            root.connectingNow = false;
                            if (!(res && res.success))
                                Toaster.toast(Tr.tr("Could not connect"), res?.error?.trim()?.split("\n")[0] || root.ssid, "wifi_off", Toast.Error);
                        });
                    } else {
                        root.connectingNow = true;
                        Nmcli.connectToNetwork(root.ssid, "", "", res => {
                            root.connectingNow = false;
                            if (!(res && res.success))
                                Toaster.toast(Tr.tr("Could not connect"), root.ssid, "wifi_off", Toast.Error);
                        });
                    }
                }

                ColumnLayout {
                    id: connToggleLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.isActive ? "link_off" : "link"
                        color: connToggleBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.isActive ? Tr.tr("Disconnect") : (root.connectingNow ? Tr.tr("Connecting...") : Tr.tr("Connect"))
                        color: connToggleBtn.onColour
                    }
                }
            }
        }

        // ---- Wi-Fi QR Code sharing card --------------------------------------
        WifiQrCard {
            Layout.bottomMargin: Tokens.spacing.medium
            visible: root.showQr
            active: root.showQr
            ssid: root.ssid
            password: root.storedPassword
            securityType: root.supportsPsk ? "WPA" : "nopass"
            hidden: root.wifiHidden
            loading: root.supportsPsk && (!root.passwordLoaded || root.loadingPassword)
        }

        // ---- Connection info (only shows when active) ------------------------
        SectionHeader {
            first: true
            text: Tr.tr("Connection")
            visible: root.isActive
        }

        InfoRow {
            first: true
            icon: "signal_wifi_4_bar"
            label: Tr.tr("Signal")
            value: root.ap ? Strings.percent(root.ap.strength) : "—"
            visible: root.isActive
        }

        InfoRow {
            icon: "lock"
            label: Tr.tr("Security")
            value: root.ap?.security || Nmcli.securityLabel(root.keyMgmt) || Tr.trCtx("Open", "wifi security type")
            visible: root.isActive
        }

        InfoRow {
            icon: "graphic_eq"
            label: Tr.tr("Frequency")
            // TRANSLATORS: %1 = channel frequency; MHz is a unit, leave it untranslated
            value: root.ap && root.ap.frequency > 0 ? Tr.tr("%1 MHz").arg(root.ap.frequency) : "—"
            visible: root.isActive
        }

        InfoRow {
            icon: "lan"
            label: Tr.tr("IP address")
            value: root.details?.ipAddress || "—"
            visible: root.isActive
        }

        InfoRow {
            icon: "router"
            label: Tr.tr("Gateway")
            value: root.details?.gateway || "—"
            visible: root.isActive
        }

        InfoRow {
            icon: "dns"
            label: Tr.tr("DNS servers")
            value: (root.details?.dns && root.details.dns.length > 0) ? root.details.dns.join(", ") : "—"
            visible: root.isActive
        }

        InfoRow {
            icon: "lan"
            label: Tr.tr("IPv6 address")
            value: root.details?.ipv6Address || "—"
            visible: root.isActive && (root.details?.ipv6Address ?? "").length > 0
        }

        InfoRow {
            icon: "router"
            label: Tr.tr("IPv6 gateway")
            value: root.details?.ipv6Gateway || "—"
            visible: root.isActive && (root.details?.ipv6Gateway ?? "").length > 0
        }

        InfoRow {
            icon: "dns"
            label: Tr.tr("IPv6 DNS servers")
            value: (root.details?.ipv6Dns && root.details.ipv6Dns.length > 0) ? root.details.ipv6Dns.join(", ") : "—"
            visible: root.isActive && (root.details?.ipv6Dns?.length ?? 0) > 0
        }

        InfoRow {
            last: true
            icon: "memory"
            label: Tr.tr("MAC address")
            value: root.details?.macAddress || "—"
            visible: root.isActive
        }

        // ---- Profile & Behaviour ---------------------------------------------
        SectionHeader {
            first: !root.isActive
            text: Tr.tr("Profile & behaviour")
        }

        TextFieldRow {
            id: profileNameRow

            first: true
            label: Tr.tr("Profile name")
            subtext: Tr.tr("NetworkManager connection name")
            value: root.profileName
            errorText: Tr.tr("Profile name cannot be empty")
            onValueEdited: val => root.profileName = val
        }

        ToggleRow {
            text: Tr.tr("Connect automatically")
            subtext: Tr.tr("Join this network when it's in range")
            checked: root.autoconnect
            enabled: root.profileLoaded
            onToggled: root.autoconnect = checked
        }

        StepperRow {
            label: Tr.tr("Autoconnect priority")
            subtext: Tr.tr("Higher numbers are preferred when multiple networks are in range")
            from: -999
            to: 999
            value: root.autoconnectPriority
            disabled: !root.profileLoaded
            onMoved: val => root.autoconnectPriority = Math.round(val)
        }

        ToggleRow {
            text: Tr.tr("Available to all users")
            subtext: Tr.tr("Share this connection profile with all system users")
            checked: root.allUsers
            enabled: root.profileLoaded
            onToggled: root.allUsers = checked
        }

        SelectRow {
            id: meteredSelect

            last: true
            label: Tr.tr("Metered connection")
            subtext: Tr.tr("Signal apps to limit background data usage")
            fallbackText: Tr.tr("Automatic")
            fallbackIcon: "data_usage"
            disabled: !root.profileLoaded

            onSelected: item => {
                if (item === meteredYesItem)
                    root.metered = "yes";
                else if (item === meteredNoItem)
                    root.metered = "no";
                else
                    root.metered = "unknown";
            }

            menuItems: [
                MenuItem {
                    id: meteredAutoItem

                    icon: "auto_awesome"
                    text: Tr.tr("Automatic")
                },
                MenuItem {
                    id: meteredYesItem

                    icon: "data_saver_on"
                    text: Tr.tr("Yes (metered)")
                },
                MenuItem {
                    id: meteredNoItem

                    icon: "all_inclusive"
                    text: Tr.tr("No (unmetered)")
                }
            ]
        }

        // ---- Wi-Fi & Security ------------------------------------------------
        SectionHeader {
            text: Tr.tr("Wi-Fi & security")
        }

        ConnectedRect {
            Layout.fillWidth: true
            visible: root.supportsPsk
            first: true
            implicitHeight: passwordBoxLayout.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: passwordBoxLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: passwordEditField

                    Layout.fillWidth: true
                    placeholderText: Tr.tr("Saved password")
                    leadingIcon: "key"
                    echoMode: root.passwordRevealed ? TextInput.Normal : TextInput.Password
                    supportingText: root.passwordLoaded ? Tr.tr("Edit and click Update to change the saved password") : Tr.tr("Click Reveal to inspect or enter a new password to replace it")
                    errorText: Tr.tr("Password must be at least 8 characters")
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    IconTextButton {
                        type: TextButton.Tonal
                        isRound: true
                        disabled: root.loadingPassword
                        icon: root.passwordRevealed ? "visibility_off" : "visibility"
                        text: root.passwordRevealed ? Tr.tr("Hide") : Tr.tr("Reveal")
                        onClicked: root.revealPassword()
                    }

                    IconTextButton {
                        visible: root.passwordLoaded && root.storedPassword.length > 0
                        type: TextButton.Tonal
                        isRound: true
                        icon: "content_copy"
                        text: Tr.tr("Copy")
                        onClicked: {
                            Quickshell.execDetached(["wl-copy", "--", root.storedPassword]);
                            Toaster.toast(Tr.tr("Password copied"), root.ssid, "content_copy", Toast.Success);
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconTextButton {
                        visible: passwordEditField.text.length > 0 && (!root.passwordLoaded || passwordEditField.text !== root.storedPassword)
                        type: TextButton.Filled
                        isRound: true
                        disabled: root.savingPassword || passwordEditField.text.length < 8
                        icon: "check"
                        text: root.savingPassword ? Tr.tr("Updating...") : Tr.tr("Update password")
                        onClicked: root.applyPasswordUpdate()
                    }
                }
            }
        }

        ToggleRow {
            first: !root.supportsPsk
            text: Tr.tr("Hidden network")
            subtext: Tr.tr("Actively probe for this SSID when scanning")
            checked: root.wifiHidden
            enabled: root.profileLoaded
            onToggled: root.wifiHidden = checked
        }

        SelectRow {
            id: bandSelect

            label: Tr.tr("Frequency band")
            subtext: Tr.tr("Restrict connection to 2.4 GHz or 5 GHz")
            fallbackText: Tr.tr("Auto")
            fallbackIcon: "graphic_eq"
            disabled: !root.profileLoaded

            onSelected: item => {
                if (item === band24Item)
                    root.wifiBand = "bg";
                else if (item === band5Item)
                    root.wifiBand = "a";
                else
                    root.wifiBand = "";
            }

            menuItems: [
                MenuItem {
                    id: bandAutoItem

                    icon: "auto_awesome"
                    text: Tr.tr("Auto")
                },
                MenuItem {
                    id: band24Item

                    icon: "wifi"
                    text: Tr.tr("2.4 GHz")
                },
                MenuItem {
                    id: band5Item

                    icon: "speed"
                    text: Tr.tr("5 GHz")
                }
            ]
        }

        SelectRow {
            id: macSelect

            label: Tr.tr("Cloned MAC address")
            subtext: Tr.tr("Use permanent, randomized, or custom MAC for this network")
            fallbackText: Tr.tr("Default")
            fallbackIcon: "memory"
            disabled: !root.profileLoaded

            onSelected: item => {
                if (item === macPreserveItem)
                    root.macPreset = "preserve";
                else if (item === macPermanentItem)
                    root.macPreset = "permanent";
                else if (item === macRandomItem)
                    root.macPreset = "random";
                else if (item === macStableItem)
                    root.macPreset = "stable";
                else if (item === macCustomItem)
                    root.macPreset = "custom";
                else
                    root.macPreset = "";
            }

            menuItems: [
                MenuItem {
                    id: macDefaultItem

                    icon: "auto_awesome"
                    text: Tr.tr("Default")
                },
                MenuItem {
                    id: macPreserveItem

                    icon: "memory"
                    text: Tr.tr("Preserve")
                },
                MenuItem {
                    id: macPermanentItem

                    icon: "hardware"
                    text: Tr.tr("Permanent")
                },
                MenuItem {
                    id: macRandomItem

                    icon: "shuffle"
                    text: Tr.tr("Random")
                },
                MenuItem {
                    id: macStableItem

                    icon: "fingerprint"
                    text: Tr.tr("Stable random")
                },
                MenuItem {
                    id: macCustomItem

                    icon: "edit"
                    text: Tr.tr("Custom")
                }
            ]
        }

        TextFieldRow {
            id: customMacRow

            visible: root.macPreset === "custom"
            label: Tr.tr("Custom MAC address")
            subtext: Tr.tr("Format: AA:BB:CC:DD:EE:FF")
            placeholderText: "AA:BB:CC:DD:EE:FF"
            value: root.customMac
            errorText: Tr.tr("Enter a valid MAC address")
            onValueEdited: val => root.customMac = val
        }

        TextFieldRow {
            id: bssidRow

            label: Tr.tr("BSSID lock (optional)")
            subtext: Tr.tr("Pin to a specific access point MAC address")
            placeholderText: "AA:BB:CC:DD:EE:FF"
            value: root.wifiBssid
            errorText: Tr.tr("Enter a valid BSSID (AA:BB:CC:DD:EE:FF)")
            onValueEdited: val => root.wifiBssid = val
        }

        TextFieldRow {
            id: mtuRow

            last: true
            smallField: true
            label: Tr.tr("MTU")
            subtext: Tr.tr("Leave empty for automatic (default 1500)")
            placeholderText: Tr.tr("Auto")
            value: root.wifiMtu
            errorText: Tr.tr("Enter an MTU >= 576")
            onValueEdited: val => root.wifiMtu = val
        }

        // ---- IPv4 ------------------------------------------------------------
        IpConfigSection {
            id: ipv4Section

            isIpv6: false
        }

        // ---- IPv6 ------------------------------------------------------------
        IpConfigSection {
            id: ipv6Section

            isIpv6: true
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            visible: root.saveError.length > 0
            text: root.saveError
            color: Colours.palette.m3error
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        // Apply button — only shown once the form diverges from the saved config.
        Item {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: (root.hasChanges || root.savingProfile) ? Tokens.spacing.medium : 0
            implicitWidth: applyBtn.implicitWidth
            implicitHeight: root.hasChanges || root.savingProfile ? applyBtn.implicitHeight : 0
            opacity: root.hasChanges || root.savingProfile ? 1 : 0

            Behavior on implicitHeight {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            ButtonBase {
                id: applyBtn

                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3primary
                inactiveOnColour: Colours.palette.m3onPrimary
                stateLayer.disabled: !root.profileLoaded || root.savingProfile

                implicitWidth: applyMetrics.width + Tokens.padding.extraLarge * 2
                implicitHeight: applyMetrics.height + Tokens.padding.medium * 2

                onClicked: {
                    if (root.profileLoaded && !root.savingProfile)
                        root.saveProfile();
                }

                TextMetrics {
                    id: applyMetrics

                    text: Tr.tr("Apply")
                    font: applyBtn.font
                }

                AnimLoader {
                    id: applyContent

                    anchors.centerIn: parent
                    sourceComp: root.savingProfile ? applyLoadingComp : applyTextComp
                    outAnimType: Anim.SlowEffects
                    inAnimType: Anim.SlowEffects
                }

                Component {
                    id: applyLoadingComp

                    LoadingIndicator {
                        implicitSize: Math.round(Tokens.font.body.medium.pointSize * 1.4)
                        color: applyBtn.onColour
                    }
                }

                Component {
                    id: applyTextComp

                    StyledText {
                        text: applyMetrics.text
                        font: applyBtn.font
                        color: applyBtn.onColour
                    }
                }
            }
        }
    }
}
