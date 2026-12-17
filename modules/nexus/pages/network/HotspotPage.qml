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
import qs.modules.nexus.common

// Sub-page for configuring and toggling the simultaneous Wi-Fi hotspot.
// Reached from the "Hotspot settings" row on NetworkPage via nState.openSubPage(7).
PageBase {
    id: root

    property bool showPassword: false
    property bool showQr: false
    property bool formSynced: false
    property string draftSsid: Hotspot.ssid
    property string draftPassword: Hotspot.password
    property bool draftOpen: Hotspot.open
    property string draftBand: Hotspot.band
    property string draftInternetIface: Hotspot.internetIface
    property bool draftBypassDns: Hotspot.bypassDnsRedirect

    readonly property bool hasChanges: root.formSynced && (
        root.draftSsid.trim() !== Hotspot.ssid ||
        root.draftPassword !== Hotspot.password ||
        root.draftOpen !== Hotspot.open ||
        root.draftBand !== Hotspot.band ||
        root.draftInternetIface !== Hotspot.internetIface ||
        root.draftBypassDns !== Hotspot.bypassDnsRedirect
    )
    readonly property bool formValid: root.draftSsid.trim().length > 0 && root.draftSsid.trim().length <= 32 && (root.draftOpen || (root.draftPassword.length >= 8 && root.draftPassword.length <= 63))
    readonly property var saved24Network: {
        for (const n of Nmcli.networks) {
            if (!n.active && n.frequency > 0 && n.frequency < 3000 && Nmcli.hasSavedProfile(n.ssid))
                return n;
        }
        return null;
    }
    readonly property bool showDfsWarning: !Hotspot.active && Hotspot.staFrequency >= 5000 && Hotspot.staNoIr && root.draftBand !== "5"
    readonly property bool showWarpWarning: Hotspot.detectedInternetIface === "CloudflareWARP" && (root.draftInternetIface === "" || root.draftInternetIface === "CloudflareWARP")

    function syncFromService(): void {
        root.draftSsid = Hotspot.ssid;
        root.draftPassword = Hotspot.password;
        root.draftOpen = Hotspot.open;
        root.draftBand = Hotspot.band;
        root.draftInternetIface = Hotspot.internetIface;
        root.draftBypassDns = Hotspot.bypassDnsRedirect;
        ssidField.text = root.draftSsid;
        passwordField.text = root.draftPassword;
        root.formSynced = true;
    }

    function applyForm(restartIfActive: bool): void {
        const cleanSsid = ssidField.text.trim();
        if (cleanSsid.length === 0 || cleanSsid.length > 32) {
            ssidField.isError = true;
            ssidField.forceActiveFocus();
            return;
        }
        if (!root.draftOpen && (passwordField.text.length < 8 || passwordField.text.length > 63)) {
            passwordField.isError = true;
            passwordField.forceActiveFocus();
            return;
        }
        root.draftSsid = cleanSsid;
        root.draftPassword = passwordField.text;
        Hotspot.updateSettings(cleanSsid, passwordField.text, root.draftOpen, root.draftBand, root.draftInternetIface, root.draftBypassDns);
        if (restartIfActive && Hotspot.active)
            Hotspot.restart();
    }

    title: Tr.tr("Hotspot")
    isSubPage: true

    Component.onCompleted: {
        Hotspot.refreshStatus(null);
        if (Hotspot.initialized)
            root.syncFromService();
        if (Hotspot.active)
            Hotspot.refreshClients();
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            function onInitializedChanged(): void {
                if (Hotspot.initialized && !root.formSynced)
                    root.syncFromService();
            }

            target: Hotspot
        }

        Timer {
            running: root.visible && Hotspot.active
            repeat: true
            interval: 5000
            onTriggered: Hotspot.refreshClients()
        }

        ToggleRow {
            id: hotspotToggle

            first: true
            last: true
            text: Tr.tr("Hotspot")
            subtext: {
                if (!Hotspot.available)
                    return Tr.tr("Missing required packages: %1").arg(Hotspot.missingDeps.join(", "));
                if (Hotspot.starting)
                    return Tr.tr("Starting hotspot...");
                if (Hotspot.stopping)
                    return Tr.tr("Stopping hotspot...");
                if (Hotspot.active) {
                    if (Hotspot.channel > 0)
                        return Tr.tr("Active on %1 (Ch %2)").arg(Hotspot.apInterface || "ap0").arg(Hotspot.channel);
                    return Tr.tr("Active on %1").arg(Hotspot.apInterface || "ap0");
                }
                return Tr.tr("Share internet over a virtual Wi-Fi access point");
            }
            font: Tokens.font.body.medium
            disabled: Hotspot.busy || !Hotspot.available
            onToggled: {
                if (checked) {
                    if (root.hasChanges && root.formValid)
                        root.applyForm(false);
                    Hotspot.start();
                } else {
                    Hotspot.stop();
                }
            }

            Binding {
                target: hotspotToggle
                property: "checked"
                value: Hotspot.active
                restoreMode: Binding.RestoreBinding
            }
        }

        // Warning / error banner when DFS/No-IR blocks simultaneous AP, WARP blocks forwarding, or start fails
        ConnectedRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            visible: Hotspot.lastError.length > 0 || root.showDfsWarning || root.showWarpWarning
            first: true
            last: true
            color: Hotspot.lastError.length > 0 ? Colours.palette.m3errorContainer : Colours.palette.m3secondaryContainer
            implicitHeight: bannerLayout.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: bannerLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: Hotspot.lastError.length > 0 ? "error" : "info"
                        color: Hotspot.lastError.length > 0 ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: {
                            if (Hotspot.lastError.length > 0)
                                return Hotspot.lastError;
                            if (root.showDfsWarning)
                                return Tr.tr("Connected Wi-Fi (%1) is on 5 GHz DFS/No-IR channel %2. Switch to a 2.4 GHz network to share Wi-Fi simultaneously.").arg(Hotspot.staSsid || Nmcli.active?.ssid || "Wi-Fi").arg(Hotspot.staChannel);
                            return Tr.tr("Cloudflare WARP is active and routes internet traffic through its tunnel, which can block hotspot internet sharing. Disconnect or remove WARP if devices show No Internet.");
                        }
                        color: Hotspot.lastError.length > 0 ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
                        font: Tokens.font.body.small
                        wrapMode: Text.WordWrap
                    }
                }

                IconTextButton {
                    visible: root.showDfsWarning && !!root.saved24Network
                    Layout.alignment: Qt.AlignRight
                    type: TextButton.Filled
                    isRound: true
                    icon: "swap_horiz"
                    text: root.saved24Network ? Tr.tr("Switch to %1").arg(root.saved24Network.ssid) : ""
                    onClicked: {
                        if (root.saved24Network)
                            Nmcli.connectToNetwork(root.saved24Network.ssid, "", "", null);
                    }
                }
            }
        }

        // ---- Credentials -----------------------------------------------------
        SectionHeader {
            text: Tr.tr("Credentials")
        }

        StyledTextField {
            id: ssidField

            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.medium - parent.spacing
            // TRANSLATORS: SSID is a protocol term, leave it untranslated
            placeholderText: Tr.tr("Network name (SSID)")
            leadingIcon: "wifi_tethering"
            maximumLength: 32
            errorText: Tr.tr("SSID must be 1–32 characters")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            onTextEdited: root.draftSsid = text
            onAccepted: root.draftOpen ? root.applyForm(true) : passwordField.forceActiveFocus()
        }

        Item {
            Layout.fillWidth: true
            Layout.bottomMargin: !root.draftOpen ? Tokens.spacing.small : -parent.spacing
            implicitHeight: !root.draftOpen ? passwordCol.implicitHeight : 0
            opacity: !root.draftOpen ? 1 : 0
            visible: implicitHeight > 0
            clip: true

            Behavior on Layout.bottomMargin {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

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

            ColumnLayout {
                id: passwordCol

                anchors.left: parent.left
                anchors.right: parent.right
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: passwordField

                    Layout.fillWidth: true
                    enabled: !root.draftOpen
                    placeholderText: Tr.tr("Password")
                    leadingIcon: "key"
                    maximumLength: 63
                    echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                    supportingText: Tr.tr("WPA2 passwords must be 8–63 characters")
                    errorText: Tr.tr("Password must be 8–63 characters")
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
                    onTextEdited: root.draftPassword = text
                    onAccepted: root.applyForm(true)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    IconTextButton {
                        type: TextButton.Tonal
                        isRound: true
                        icon: root.showPassword ? "visibility_off" : "visibility"
                        text: root.showPassword ? Tr.tr("Hide") : Tr.tr("Show")
                        onClicked: root.showPassword = !root.showPassword
                    }

                    IconTextButton {
                        type: TextButton.Tonal
                        isRound: true
                        icon: "refresh"
                        text: Tr.tr("Generate")
                        onClicked: {
                            const pw = Hotspot.generatePassword();
                            passwordField.text = pw;
                            root.draftPassword = pw;
                            root.showPassword = true;
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconTextButton {
                        type: TextButton.Tonal
                        isRound: true
                        icon: "content_copy"
                        text: Tr.tr("Copy")
                        onClicked: {
                            Quickshell.execDetached(["wl-copy", "--", passwordField.text]);
                            Toaster.toast(Tr.tr("Password copied"), Tr.tr("Hotspot password copied to clipboard"), "content_copy", Toast.Success);
                        }
                    }
                }
            }
        }

        ToggleRow {
            id: openToggle

            first: true
            last: true
            text: Tr.tr("Open network")
            subtext: Tr.tr("Allow devices to join without a password (not recommended)")
            checked: root.draftOpen
            onToggled: root.draftOpen = checked
        }

        // ---- Network options -------------------------------------------------
        SectionHeader {
            text: Tr.tr("Network")
        }

        SelectRow {
            id: bandSelect

            first: true
            label: Tr.tr("Frequency band")
            subtext: Tr.tr("Auto matches your active Wi-Fi band when sharing Wi-Fi")
            fallbackText: Tr.tr("Auto")
            fallbackIcon: "graphic_eq"
            active: root.draftBand === "2.4" ? band24Item : root.draftBand === "5" ? band5Item : bandAutoItem
            onSelected: item => {
                root.draftBand = item === band24Item ? "2.4" : item === band5Item ? "5" : "auto";
            }

            menuItems: [bandAutoItem, band24Item, band5Item]

            MenuItem {
                id: bandAutoItem

                icon: "auto_awesome"
                text: Tr.tr("Auto")
            }

            MenuItem {
                id: band24Item

                icon: "wifi"
                text: Tr.tr("2.4 GHz")
            }

            MenuItem {
                id: band5Item

                icon: "speed"
                text: Tr.tr("5 GHz")
            }
        }

        SelectRow {
            id: internetSelect

            label: Tr.tr("Internet source")
            subtext: Hotspot.detectedInternetIface
                ? Tr.tr("Auto-detected uplink: %1").arg(Hotspot.detectedInternetIface)
                : Tr.tr("Interface to share internet from")
            fallbackText: Tr.tr("Auto-detect")
            fallbackIcon: "public"
            active: menuItems.find(i => i.modelData === root.draftInternetIface) ?? autoInetItem
            onSelected: item => {
                root.draftInternetIface = item.modelData ?? ""; // qmllint disable missing-property
            }

            menuItems: [autoInetItem, ...inetItems.instances]

            MenuItem {
                id: autoInetItem

                property string modelData: ""

                icon: "auto_awesome"
                text: Tr.tr("Auto-detect")
            }

            Variants {
                id: inetItems

                model: Hotspot.availableInternetIfaces

                MenuItem {
                    required property string modelData

                    icon: modelData.startsWith("wl") ? "wifi" : modelData.startsWith("en") || modelData.startsWith("eth") ? "cable" : "vpn_key"
                    text: modelData
                }
            }
        }

        ToggleRow {
            id: bypassDnsToggle

            last: true
            text: Tr.tr("Bypass DNS redirect")
            subtext: Tr.tr("Advertise uplink & fallback DNS via DHCP instead of local dnsmasq redirect")
            checked: root.draftBypassDns
            onToggled: root.draftBypassDns = checked
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium - parent.spacing
            spacing: Tokens.spacing.small
            visible: root.hasChanges

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                type: TextButton.Tonal
                isRound: true
                text: Tr.tr("Discard")
                onClicked: root.syncFromService()
            }

            IconTextButton {
                type: TextButton.Filled
                isRound: true
                icon: Hotspot.active ? "restart_alt" : "check"
                text: Hotspot.active ? Tr.tr("Save & restart") : Tr.tr("Save settings")
                disabled: !root.formValid || Hotspot.busy
                onClicked: root.applyForm(true)
            }
        }

        // ---- Live status -----------------------------------------------------
        SectionHeader {
            text: Tr.tr("Live status")
            visible: Hotspot.active
        }

        InfoRow {
            first: true
            visible: Hotspot.active
            icon: "wifi_tethering"
            label: Tr.tr("Active SSID")
            value: Hotspot.activeSsid || Hotspot.ssid
        }

        InfoRow {
            visible: Hotspot.active
            icon: "router"
            label: Tr.tr("Interface")
            value: Hotspot.apInterface || "ap0"
        }

        InfoRow {
            visible: Hotspot.active
            icon: "graphic_eq"
            label: Tr.tr("Channel")
            value: Hotspot.channel > 0
                ? Tr.tr("Ch %1 (%2 MHz)").arg(Hotspot.channel).arg(Hotspot.frequency)
                : "—"
        }

        InfoRow {
            visible: Hotspot.active
            icon: "public"
            label: Tr.tr("Uplink")
            value: Hotspot.activeInternetIface || Hotspot.detectedInternetIface || "—"
        }

        InfoRow {
            visible: Hotspot.active
            icon: "lan"
            label: Tr.tr("Gateway")
            value: Hotspot.gateway
        }

        RowButton {
            visible: Hotspot.active
            icon: "content_copy"
            text: Tr.tr("Copy SSID & password")
            subtext: Hotspot.open ? Hotspot.ssid : Tr.tr("Copy hotspot credentials to clipboard")
            onClicked: Hotspot.copyCredentials()
        }

        RowButton {
            visible: Hotspot.active
            last: !root.showQr
            icon: "qr_code_2"
            text: Tr.tr("Share QR code")
            subtext: root.showQr ? Tr.tr("Hide hotspot QR code") : Tr.tr("Scan on a phone or tablet to join this hotspot")
            trailingIcon: root.showQr ? "expand_less" : "expand_more"
            onClicked: root.showQr = !root.showQr
        }

        WifiQrCard {
            Layout.topMargin: Tokens.spacing.small
            visible: Hotspot.active && root.showQr
            active: Hotspot.active && root.showQr
            ssid: Hotspot.activeSsid || Hotspot.ssid
            password: Hotspot.password
            securityType: Hotspot.open ? "nopass" : "WPA"
            hidden: false
        }

        // ---- Connected devices -----------------------------------------------
        SectionHeader {
            text: Tr.tr("Connected devices (%1)").arg(Hotspot.clients.length)
            visible: Hotspot.active
        }

        ItemList {
            id: clientList

            visible: Hotspot.active
            showList: true
            first: true
            last: true
            placeholderIcon: "devices"
            placeholderText: Tr.tr("No devices connected yet")

            model: ScriptModel {
                values: [...Hotspot.clients]
            }

            delegate: InfoRow {
                required property var modelData
                required property int index

                anchors.left: clientList.list.contentItem.left
                anchors.right: clientList.list.contentItem.right
                first: index === 0
                last: index === clientList.list.count - 1
                icon: "devices"
                label: modelData.hostname || modelData.mac
                subtext: modelData.hostname ? modelData.mac : ""
                value: modelData.ip || "—"
            }
        }
    }
}
