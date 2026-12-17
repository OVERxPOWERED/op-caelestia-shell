pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    property bool showVpnImport: false
    property string importVpnType: "openvpn" // "openvpn" | "wireguard"
    property bool importingVpn: false
    property string busyNmVpnUuid: ""
    property string draftHostname: Nmcli.hostname
    property bool savingHostname: false

    readonly property bool showConnectivityBanner: !Nmcli.networkingEnabled || Nmcli.connectivity === "portal" || Nmcli.connectivity === "limited"
    readonly property bool hostnameDirty: root.draftHostname.trim().length > 0 && root.draftHostname.trim() !== Nmcli.hostname

    title: Tr.tr("Network")

    Component.onCompleted: {
        Nmcli.getConnectivity(() => {});
        Nmcli.getNetworkingStatus(() => {});
        Nmcli.getHostname(h => {
            if (h)
                root.draftHostname = h;
        });
        Nmcli.loadSavedConnections(() => {});
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Timer {
            running: root.visible && Nmcli.wifiEnabled
            repeat: true
            triggeredOnStart: true
            interval: GlobalConfig.nexus.networkRescanInterval
            onTriggered: Nmcli.rescanWifi()
        }

        Timer {
            id: wifiScanDelay

            interval: 100
            onTriggered: Nmcli.rescanWifi()
        }

        Connections {
            function onWifiEnabledChanged(): void {
                if (Nmcli.wifiEnabled)
                    wifiScanDelay.start();
            }

            function onHostnameChanged(): void {
                if (!root.savingHostname)
                    root.draftHostname = Nmcli.hostname;
            }

            target: Nmcli
        }

        // Connectivity / Captive Portal / Offline banner
        ConnectedRect {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.medium
            visible: root.showConnectivityBanner
            first: true
            last: true
            color: !Nmcli.networkingEnabled ? Colours.palette.m3errorContainer : Colours.palette.m3secondaryContainer
            implicitHeight: connBannerLayout.implicitHeight + Tokens.padding.large * 2

            RowLayout {
                id: connBannerLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: !Nmcli.networkingEnabled ? "airplanemode_active" : (Nmcli.connectivity === "portal" ? "captive_portal" : "signal_wifi_connected_no_internet_4")
                    color: !Nmcli.networkingEnabled ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
                    fontStyle: Tokens.font.icon.medium
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: !Nmcli.networkingEnabled
                            ? Tr.tr("Networking is disabled")
                            : (Nmcli.connectivity === "portal" ? Tr.tr("Captive portal login required") : Tr.tr("Limited connectivity"))
                        color: !Nmcli.networkingEnabled ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
                        font: Tokens.font.body.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: !Nmcli.networkingEnabled
                            ? Tr.tr("All NetworkManager interfaces are offline")
                            : (Nmcli.connectivity === "portal" ? Tr.tr("Sign in through your browser to access the internet") : Tr.tr("Connected to a network without internet access"))
                        color: !Nmcli.networkingEnabled ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSecondaryContainer
                        font: Tokens.font.label.small
                        wrapMode: Text.WordWrap
                    }
                }

                IconTextButton {
                    visible: !Nmcli.networkingEnabled || Nmcli.connectivity === "portal"
                    type: TextButton.Filled
                    isRound: true
                    icon: !Nmcli.networkingEnabled ? "power_settings_new" : "open_in_browser"
                    text: !Nmcli.networkingEnabled ? Tr.tr("Enable") : Tr.tr("Open login")
                    onClicked: {
                        if (!Nmcli.networkingEnabled)
                            Nmcli.enableNetworking(true, () => {});
                        else
                            Qt.openUrlExternally("http://nmcheck.gnome.org/check_network_status.txt");
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true
            active: Nmcli.hasEthernetDevice
            visible: active
            asynchronous: true

            sourceComponent: EthernetSection {
                nState: root.nState
                cappedWidth: root.cappedWidth
            }
        }

        ToggleRow {
            Layout.topMargin: Nmcli.hasEthernetDevice ? Tokens.spacing.large : 0
            first: true
            text: Tr.tr("Wi-Fi")
            font: Tokens.font.body.medium
            horizontalPadding: Tokens.padding.largeIncreased
            checked: Nmcli.wifiEnabled
            onToggled: Nmcli.enableWifi(checked)
        }

        NetworkList {
            Layout.bottomMargin: Nmcli.wifiEnabled && Nmcli.networks.length > GlobalConfig.nexus.maxNetworksShown ? 0 : -parent.spacing
            nState: root.nState
            limit: GlobalConfig.nexus.maxNetworksShown

            Behavior on Layout.bottomMargin {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        // All networks button, only when > max networks
        RowButton {
            Layout.preferredHeight: Nmcli.wifiEnabled && Nmcli.networks.length > GlobalConfig.nexus.maxNetworksShown ? implicitHeight : 0
            clip: true

            icon: "expand_content"
            // TRANSLATORS: %1 = number of networks found
            text: Tr.tr("Show all networks (%1)").arg(Nmcli.networks.length)
            trailingIcon: "chevron_right"
            onClicked: root.nState.openSubPage(5) // All networks sub-page

            Behavior on Layout.preferredHeight {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        // Saved connections button
        RowButton {
            icon: "bookmark"
            text: Tr.tr("Saved connections")
            subtext: Tr.tr("Manage Wi-Fi, Ethernet, VPN & other profiles")
            trailingIcon: "chevron_right"
            onClicked: root.nState.openSubPage(6) // Saved connections sub-page
        }

        RowButton {
            last: true
            icon: "add"
            text: Tr.tr("Add network")
            disabled: !Nmcli.wifiEnabled
            onClicked: {
                root.nState.prefillNetworkSsid = "";
                root.nState.prefillNetworkHidden = true;
                root.nState.prefillNetworkSecurity = "wpa-psk";
                root.nState.openSubPage(2); // Add network sub-page
            }
        }

        // ---- Hotspot ---------------------------------------------------------
        ToggleRow {
            id: hotspotToggle

            Layout.topMargin: Tokens.spacing.large
            first: true
            text: Tr.tr("Hotspot")
            subtext: {
                if (!Hotspot.available)
                    return Tr.tr("Install linux-wifi-hotspot & dnsmasq to enable");
                if (Hotspot.starting)
                    return Tr.tr("Starting hotspot...");
                if (Hotspot.stopping)
                    return Tr.tr("Stopping hotspot...");
                if (Hotspot.active)
                    return Hotspot.channel > 0
                        ? Tr.tr("%1 • Active on %2 (Ch %3)").arg(Hotspot.activeSsid || Hotspot.ssid).arg(Hotspot.apInterface || "ap0").arg(Hotspot.channel)
                        : Tr.tr("%1 • Active on %2").arg(Hotspot.activeSsid || Hotspot.ssid).arg(Hotspot.apInterface || "ap0");
                if (Hotspot.staFrequency >= 5000 && Hotspot.staNoIr && Hotspot.band !== "5")
                    return Tr.tr("Switch to a 2.4 GHz network to share Wi-Fi simultaneously");
                return Hotspot.ssid ? Tr.tr("Saved: %1").arg(Hotspot.ssid) : Tr.tr("Share internet over Wi-Fi");
            }
            font: Tokens.font.body.medium
            horizontalPadding: Tokens.padding.largeIncreased
            disabled: Hotspot.busy || !Hotspot.available
            onToggled: checked ? Hotspot.start() : Hotspot.stop()

            Binding {
                target: hotspotToggle
                property: "checked"
                value: Hotspot.active
                restoreMode: Binding.RestoreBinding
            }
        }

        RowButton {
            last: true
            icon: "wifi_tethering"
            text: Tr.tr("Hotspot settings")
            subtext: Hotspot.open ? Tr.trCtx("Open", "wifi security type") : Tr.tr("WPA2 • %1").arg(Hotspot.ssid || "—")
            trailingIcon: "chevron_right"
            onClicked: root.nState.openSubPage(7) // Hotspot sub-page
        }

        // ---- VPN -------------------------------------------------------------
        ToggleRow {
            id: vpnToggle

            Layout.topMargin: Tokens.spacing.large
            Layout.fillWidth: true
            first: true
            text: Tr.tr("VPN")
            font: Tokens.font.body.medium
            horizontalPadding: Tokens.padding.largeIncreased
            // Connectable as long as there's a provider and we're not mid-switch.
            disabled: VPN.connecting || VPN.disconnecting || VPN.providers.length === 0
            onToggled: VPN.toggle()

            Binding {
                target: vpnToggle
                property: "checked"
                value: VPN.connected
                restoreMode: Binding.RestoreBinding
            }

            Timer {
                running: root.visible
                repeat: true
                triggeredOnStart: true
                interval: 5000
                onTriggered: {
                    VPN.checkStatus();
                    if (VPN.connected)
                        VPN.refreshStats();
                }
            }
        }

        ItemList {
            id: providerList

            showList: true
            placeholderIcon: "add_circle"
            placeholderText: Tr.tr("No VPN providers configured")

            model: ScriptModel {
                values: [...VPN.providers]
            }

            delegate: Item {
                id: provider

                required property var modelData // QML types are annoying (causes null errors on destruction if typed correctly)
                required property int index
                readonly property bool isSelected: modelData.id === VPN.selectedProvider
                readonly property bool isConnected: isSelected && VPN.connected

                anchors.left: providerList.list.contentItem.left
                anchors.right: providerList.list.contentItem.right
                implicitHeight: providerLayout.implicitHeight + providerLayout.anchors.margins * 2

                StateLayer {
                    disabled: provider.isSelected
                    radius: Tokens.rounding.extraSmall
                    onClicked: {
                        if (!provider.isSelected)
                            VPN.setActiveProvider(provider.index);
                    }
                }

                RowLayout {
                    id: providerLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    StyledRect {
                        implicitWidth: implicitHeight
                        implicitHeight: providerIcon.implicitHeight + Tokens.padding.small * 2
                        radius: Tokens.rounding.full
                        color: provider.isConnected ? Colours.palette.m3primaryContainer : provider.isSelected ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHighest

                        MaterialIcon {
                            id: providerIcon

                            anchors.centerIn: parent
                            text: provider.isConnected || provider.isSelected ? "vpn_key" : "vpn_key_off"
                            fill: provider.isConnected ? 1 : 0
                            color: provider.isConnected ? Colours.palette.m3onPrimaryContainer : provider.isSelected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.medium
                            animate: true
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: provider.modelData.displayName || provider.modelData.name
                            font: Tokens.font.body.medium
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (!provider.isSelected)
                                    return Tr.tr("Tap to select");
                                if (VPN.connecting)
                                    return Tr.tr("Connecting...");
                                if (VPN.disconnecting)
                                    return Tr.tr("Disconnecting...");
                                switch (VPN.status.state) {
                                case "connected":
                                    return Tr.trCtx("Connected", "vpn state");
                                case "needs-auth":
                                    return VPN.status.reason ? Tr.trMarked(VPN.status.reason) : Tr.tr("Authentication required");
                                case "error":
                                    return VPN.status.reason ? Tr.trMarked(VPN.status.reason) : Tr.tr("An error occurred");
                                default:
                                    return Tr.tr("Selected");
                                }
                            }
                            color: {
                                if (!provider.isSelected)
                                    return Colours.palette.m3onSurfaceVariant;
                                switch (VPN.status.state) {
                                case "connected":
                                    return Colours.palette.m3primary;
                                case "needs-auth":
                                case "error":
                                    return Colours.palette.m3error;
                                default:
                                    return Colours.palette.m3secondary;
                                }
                            }
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                            animate: true
                        }
                    }

                    Item {
                        Layout.rightMargin: Tokens.spacing.small
                        opacity: provider.isConnected && root?.cappedWidth > Tokens.sizes.nexus.networkShowVpnDetailWidth ? 1 : 0
                        visible: opacity > 0

                        implicitWidth: provider.isConnected && root?.cappedWidth > Tokens.sizes.nexus.networkShowVpnDetailWidth ? providerDetailRow.implicitWidth : 0
                        implicitHeight: providerDetailRow.implicitHeight

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }

                        RowLayout {
                            id: providerDetailRow

                            anchors.right: parent.right
                            spacing: Tokens.spacing.large

                            ColumnLayout {
                                spacing: 0

                                StyledText {
                                    Layout.alignment: Qt.AlignRight
                                    text: Tr.trCtx("Interface", "network interface")
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.small
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignRight
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignRight
                                    text: provider.modelData.interface
                                    color: Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignRight
                                }
                            }

                            ColumnLayout {
                                spacing: 0

                                StyledText {
                                    Layout.alignment: Qt.AlignRight
                                    text: Tr.trCtx("Current ping", "round-trip latency to the VPN endpoint")
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.small
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignRight
                                }

                                RowLayout {
                                    Layout.alignment: Qt.AlignRight
                                    spacing: Tokens.spacing.small

                                    StyledRect {
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitWidth: Math.round(Tokens.font.body.small.pointSize * 0.7)
                                        implicitHeight: implicitWidth
                                        radius: Tokens.rounding.full
                                        color: VPN.pingMs <= 80 ? Colours.palette.m3primary : VPN.pingMs <= 150 ? Colours.palette.m3tertiary : Colours.palette.m3error
                                    }

                                    StyledText {
                                        text: Tr.tr("%1 ms").arg(VPN.pingMs)
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.label.small
                                        elide: Text.ElideRight
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                            }
                        }
                    }

                    IconButton {
                        implicitWidth: implicitHeight + (Tokens.padding.large - padding) * 2
                        type: IconButton.Tonal
                        isRound: true
                        icon: "edit"
                        onClicked: {
                            root.nState.editingVpnIndex = provider.index;
                            root.nState.openSubPage(4); // Add/edit provider sub-page
                        }
                    }
                }
            }
        }

        // Add provider
        RowButton {
            last: true
            icon: "add"
            text: Tr.tr("Add provider")
            onClicked: {
                root.nState.editingVpnIndex = -1;
                root.nState.openSubPage(4); // Add/edit provider sub-page
            }
        }

        // ---- NetworkManager VPN & WireGuard profiles -------------------------
        SectionHeader {
            text: Tr.tr("NetworkManager VPN & WireGuard")
        }

        ItemList {
            id: nmVpnList

            showList: true
            first: true
            placeholderIcon: "vpn_lock"
            placeholderText: Tr.tr("No NetworkManager VPN or WireGuard profiles")

            model: ScriptModel {
                values: [...Nmcli.nmVpnConnections]
            }

            delegate: Item {
                id: nmVpnRow

                required property var modelData
                required property int index
                readonly property bool isBusy: root.busyNmVpnUuid === modelData.uuid

                anchors.left: nmVpnList.list.contentItem.left
                anchors.right: nmVpnList.list.contentItem.right
                implicitHeight: nmVpnLayout.implicitHeight + nmVpnLayout.anchors.margins * 2

                RowLayout {
                    id: nmVpnLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    StyledRect {
                        implicitWidth: implicitHeight
                        implicitHeight: nmVpnIcon.implicitHeight + Tokens.padding.small * 2
                        radius: Tokens.rounding.full
                        color: nmVpnRow.modelData.active ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHighest

                        MaterialIcon {
                            id: nmVpnIcon

                            anchors.centerIn: parent
                            text: nmVpnRow.modelData.active ? "vpn_key" : "vpn_key_off"
                            fill: nmVpnRow.modelData.active ? 1 : 0
                            color: nmVpnRow.modelData.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.medium
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: nmVpnRow.modelData.name
                            font: Tokens.font.body.medium
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                const kind = nmVpnRow.modelData.type === "wireguard" ? "WireGuard" : "VPN";
                                return nmVpnRow.modelData.active
                                    ? Tr.tr("%1 • Connected").arg(kind)
                                    : Tr.tr("%1 • Disconnected").arg(kind);
                            }
                            color: nmVpnRow.modelData.active ? Colours.palette.m3primary : Colours.palette.m3outline
                            font: Tokens.font.label.small
                        }
                    }

                    IconButton {
                        type: IconButton.Tonal
                        isRound: true
                        isToggle: true
                        checked: nmVpnRow.modelData.active
                        enabled: !nmVpnRow.isBusy
                        icon: nmVpnRow.modelData.active ? "link_off" : "link"
                        onClicked: {
                            root.busyNmVpnUuid = nmVpnRow.modelData.uuid;
                            const done = res => {
                                root.busyNmVpnUuid = "";
                                if (!(res && res.success))
                                    Toaster.toast(Tr.tr("VPN error"), res?.error?.trim()?.split("\n")[0] || nmVpnRow.modelData.name, "vpn_key_alert", Toast.Error);
                            };
                            if (nmVpnRow.modelData.active)
                                Nmcli.deactivateConnectionByUuid(nmVpnRow.modelData.uuid, done);
                            else
                                Nmcli.activateConnectionByUuid(nmVpnRow.modelData.uuid, done);
                        }
                    }

                    IconButton {
                        type: IconButton.Tonal
                        isRound: true
                        inactiveColour: Colours.palette.m3errorContainer
                        inactiveOnColour: Colours.palette.m3onErrorContainer
                        enabled: !nmVpnRow.isBusy
                        icon: "delete"
                        onClicked: {
                            root.busyNmVpnUuid = nmVpnRow.modelData.uuid;
                            Nmcli.deleteConnectionByUuid(nmVpnRow.modelData.uuid, res => {
                                root.busyNmVpnUuid = "";
                                if (res && res.success)
                                    Toaster.toast(Tr.tr("VPN profile deleted"), nmVpnRow.modelData.name, "delete", Toast.Info);
                            });
                        }
                    }
                }
            }
        }

        RowButton {
            last: !root.showVpnImport
            icon: "file_open"
            text: Tr.tr("Import VPN config")
            subtext: Tr.tr("Import OpenVPN (.ovpn) or WireGuard (.conf) into NetworkManager")
            trailingIcon: root.showVpnImport ? "expand_less" : "expand_more"
            onClicked: root.showVpnImport = !root.showVpnImport
        }

        ConnectedRect {
            Layout.fillWidth: true
            visible: root.showVpnImport
            last: true
            implicitHeight: importVpnLayout.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: importVpnLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                SelectRow {
                    id: importTypeSelect

                    first: true
                    last: true
                    label: Tr.tr("Config format")
                    fallbackText: "OpenVPN (.ovpn)"
                    fallbackIcon: "vpn_key"

                    onSelected: item => root.importVpnType = item === wgImportItem ? "wireguard" : "openvpn"

                    menuItems: [
                        MenuItem {
                            id: ovpnImportItem

                            icon: "vpn_key"
                            text: "OpenVPN (.ovpn)"
                        },
                        MenuItem {
                            id: wgImportItem

                            icon: "shield"
                            text: "WireGuard (.conf)"
                        }
                    ]
                }

                StyledTextField {
                    id: vpnFilePathField

                    Layout.fillWidth: true
                    placeholderText: root.importVpnType === "wireguard" ? Tr.tr("Path to .conf file") : Tr.tr("Path to .ovpn file")
                    leadingIcon: "description"
                    supportingText: Tr.tr("e.g. ~/vpn/work.ovpn or /etc/wireguard/wg0.conf")
                    errorText: Tr.tr("Import failed — check file path and format")
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                }

                RowLayout {
                    Layout.fillWidth: true

                    Item {
                        Layout.fillWidth: true
                    }

                    IconTextButton {
                        type: TextButton.Filled
                        isRound: true
                        disabled: root.importingVpn || vpnFilePathField.text.trim().length === 0
                        icon: "download"
                        text: root.importingVpn ? Tr.tr("Importing...") : Tr.tr("Import")
                        onClicked: {
                            let path = vpnFilePathField.text.trim();
                            if (path.startsWith("~/"))
                                path = (Quickshell.env("HOME") || "") + path.slice(1);
                            root.importingVpn = true;
                            Nmcli.importVpnConnection(root.importVpnType, path, res => {
                                root.importingVpn = false;
                                if (res && res.success) {
                                    vpnFilePathField.text = "";
                                    root.showVpnImport = false;
                                    Toaster.toast(Tr.tr("VPN imported"), path.split("/").pop(), "vpn_key", Toast.Success);
                                } else {
                                    vpnFilePathField.isError = true;
                                    Toaster.toast(Tr.tr("VPN import failed"), res?.error?.trim()?.split("\n")[0] || "", "error", Toast.Error);
                                }
                            });
                        }
                    }
                }
            }
        }

        // ---- System & General ------------------------------------------------
        SectionHeader {
            text: Tr.tr("System")
        }

        ToggleRow {
            id: networkingToggle

            first: true
            text: Tr.tr("Networking")
            subtext: Tr.tr("Turn off to put all NetworkManager interfaces offline (airplane mode)")
            checked: Nmcli.networkingEnabled
            onToggled: Nmcli.enableNetworking(checked, () => {})
        }

        ConnectedRect {
            Layout.fillWidth: true
            last: true
            implicitHeight: hostnameLayout.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: hostnameLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("System hostname")
                        font: Tokens.font.body.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Network name used to identify this device")
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                StyledTextField {
                    id: hostnameField

                    Layout.preferredWidth: Tokens.sizes.nexus.textFieldWidth
                    verticalPadding: Tokens.padding.small
                    text: root.draftHostname
                    placeholderText: Tr.tr("Hostname")
                    errorText: Tr.tr("Use letters, digits, and hyphens")
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    validate: /^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$/
                    onTextEdited: root.draftHostname = text
                }

                IconTextButton {
                    visible: root.hostnameDirty || root.savingHostname
                    type: TextButton.Filled
                    isRound: true
                    disabled: root.savingHostname || !hostnameField.valid
                    icon: "check"
                    text: root.savingHostname ? Tr.tr("Saving...") : Tr.tr("Apply")
                    onClicked: {
                        const target = hostnameField.text.trim();
                        if (!hostnameField.valid || !target) {
                            hostnameField.isError = true;
                            return;
                        }
                        root.savingHostname = true;
                        Nmcli.setHostname(target, res => {
                            root.savingHostname = false;
                            if (res && res.success) {
                                Toaster.toast(Tr.tr("Hostname updated"), target, "computer", Toast.Success);
                            } else {
                                hostnameField.isError = true;
                                Toaster.toast(Tr.tr("Failed to update hostname"), res?.error?.trim()?.split("\n")[0] || "", "error", Toast.Error);
                            }
                        });
                    }
                }
            }
        }
    }
}
