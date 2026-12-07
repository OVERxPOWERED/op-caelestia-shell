pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils

ColumnLayout {
    id: root

    required property PopoutState popouts

    property string connectingToSsid: ""
    property var passwordNetwork: null
    property bool showPasswordDialog: false
    property real lockedWifiAreaHeight: 0
    property bool showHotspotPassword: false

    readonly property var availableEthernetDevices: [...Nmcli.ethernetDevices].filter(d => d.connected || d.state !== "unavailable").sort((a, b) => {
        if (a.connected !== b.connected)
            return b.connected - a.connected;
        return (a.iface || "").localeCompare(b.iface || "");
    })
    readonly property bool showEthernet: availableEthernetDevices.length > 0
    readonly property int maxVisibleWifiNetworks: 6
    readonly property real wifiMaxListHeight: {
        if (networkRepeater.count > 0 && networkListColumn.implicitHeight > 0) {
            const rowHeight = (networkListColumn.implicitHeight - Math.max(0, networkRepeater.count - 1) * networkListColumn.spacing) / networkRepeater.count;
            return maxVisibleWifiNetworks * rowHeight + (maxVisibleWifiNetworks - 1) * networkListColumn.spacing;
        }
        return 184;
    }
    readonly property real naturalWifiAreaHeight: {
        if (Nmcli.wifiEnabled && Nmcli.networks.length > 0)
            return Math.min(wifiMaxListHeight, networkListColumn.implicitHeight);
        if (Nmcli.wifiEnabled && Nmcli.networks.length === 0)
            return emptyWifiText.implicitHeight + Tokens.spacing.small * 2;
        return 0;
    }

    spacing: Tokens.spacing.small
    width: Tokens.sizes.bar.networkWidth

    Component.onCompleted: {
        if (root.popouts.currentName === "network" && Nmcli.wifiEnabled) {
            Nmcli.rescanWifi();
        }
    }

    // Ethernet section (shown above Wireless whenever a wired interface has link or is connected)
    ColumnLayout {
        id: ethernetSection

        visible: root.showEthernet
        Layout.fillWidth: true
        Layout.topMargin: Tokens.padding.medium
        spacing: root.spacing

        StyledText {
            Layout.rightMargin: Tokens.padding.extraSmall
            text: Tr.tr("Ethernet")
            font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
        }

        StyledText {
            Layout.topMargin: Tokens.spacing.small
            Layout.rightMargin: Tokens.padding.extraSmall
            text: Tr.trN("%n device available", "%n devices available", root.availableEthernetDevices.length)
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
        }

        VerticalFadeFlickable {
            id: ethFlickable

            visible: root.availableEthernetDevices.length > 0
            Layout.preferredHeight: visible ? Math.min(120, contentHeight) : 0
            Layout.fillWidth: true
            contentHeight: ethListColumn.implicitHeight
            contentWidth: width
            clip: true

            ColumnLayout {
                id: ethListColumn

                width: ethFlickable.width
                spacing: root.spacing

                Repeater {
                    model: ScriptModel {
                        values: root.availableEthernetDevices
                    }

                    RowLayout {
                        id: ethernetItem

                        required property var modelData
                        readonly property bool loading: false

                        Layout.preferredHeight: implicitHeight
                        Layout.fillWidth: true
                        Layout.rightMargin: Tokens.padding.extraSmall
                        spacing: Tokens.spacing.small

                        opacity: 0
                        scale: 0.7

                        Component.onCompleted: {
                            opacity = 1;
                            scale = 1;
                        }

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }

                        Behavior on scale {
                            Anim {}
                        }

                        MaterialIcon {
                            text: "cable"
                            color: ethernetItem.modelData.connected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        }

                        StyledText {
                            Layout.leftMargin: Tokens.spacing.extraSmall
                            Layout.rightMargin: Tokens.spacing.extraSmall
                            Layout.fillWidth: true
                            text: ethernetItem.modelData.iface || Tr.trCtx("Unknown", "unknown network interface")
                            elide: Text.ElideRight
                            font: Tokens.font.body.builders.medium.weight(ethernetItem.modelData.connected ? Font.Medium : Font.Normal).build()
                            color: ethernetItem.modelData.connected ? Colours.palette.m3primary : Colours.palette.m3onSurface
                        }

                        StyledRect {
                            implicitWidth: implicitHeight
                            implicitHeight: connectIcon.implicitHeight + Tokens.padding.extraSmall

                            radius: Tokens.rounding.full
                            color: Qt.alpha(Colours.palette.m3primary, ethernetItem.modelData.connected ? 1 : 0)

                            CircularIndicator {
                                anchors.fill: parent
                                running: ethernetItem.loading
                            }

                            StateLayer {
                                color: ethernetItem.modelData.connected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                                disabled: ethernetItem.loading

                                onClicked: {
                                    if (ethernetItem.modelData.connected && ethernetItem.modelData.connection) {
                                        Nmcli.disconnectEthernet(ethernetItem.modelData.connection, () => {});
                                    } else {
                                        Nmcli.connectEthernet(ethernetItem.modelData.connection || "", ethernetItem.modelData.iface || "", () => {});
                                    }
                                }
                            }

                            MaterialIcon {
                                id: connectIcon

                                anchors.centerIn: parent
                                animate: true
                                text: ethernetItem.modelData.connected ? "link_off" : "link"
                                color: ethernetItem.modelData.connected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface

                                opacity: ethernetItem.loading ? 0 : 1

                                Behavior on opacity {
                                    Anim {
                                        type: Anim.DefaultEffects
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            Layout.rightMargin: Tokens.padding.extraSmall
            implicitHeight: 1
            color: Colours.palette.m3outlineVariant
            opacity: 0.4
        }
    }

    // Wireless section (always shown, including when connected to Ethernet)
    StyledText {
        Layout.topMargin: root.showEthernet ? Tokens.spacing.extraSmall : Tokens.padding.medium
        Layout.rightMargin: Tokens.padding.extraSmall
        text: Tr.tr("Wireless")
        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
    }

    Toggle {
        label: Tr.trCtx("Enabled", "toggle label")
        checked: Nmcli.wifiEnabled
        toggle.onToggled: {
            if (!checked && (root.popouts.hovered || toggle.hovered)) {
                root.lockedWifiAreaHeight = Math.max(root.lockedWifiAreaHeight, wifiAreaContainer.height);
            }
            Nmcli.enableWifi(checked);
        }
    }

    StyledText {
        Layout.topMargin: Tokens.spacing.small
        Layout.rightMargin: Tokens.padding.extraSmall
        text: Tr.trN("%n network available", "%n networks available", Nmcli.networks.length) // qmllint disable missing-property
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.small
    }

    Item {
        id: wifiAreaContainer

        readonly property real targetHeight: Math.max(root.naturalWifiAreaHeight, root.lockedWifiAreaHeight)

        visible: targetHeight > 0
        Layout.preferredHeight: visible ? targetHeight : 0
        Layout.fillWidth: true
        clip: true

        StyledText {
            id: emptyWifiText

            anchors.centerIn: parent
            visible: (Nmcli.wifiEnabled && Nmcli.networks.length === 0) || (!Nmcli.wifiEnabled && root.lockedWifiAreaHeight > 0)
            text: !Nmcli.wifiEnabled ? Tr.tr("Wi-Fi is disabled") : Nmcli.scanning ? Tr.tr("Scanning for networks...") : Tr.tr("No networks found")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
        }

        VerticalFadeFlickable {
            id: wifiFlickable

            anchors.fill: parent
            visible: Nmcli.wifiEnabled && Nmcli.networks.length > 0
            contentHeight: networkListColumn.implicitHeight
            contentWidth: width
            clip: true

            ColumnLayout {
                id: networkListColumn

                width: wifiFlickable.width
                spacing: root.spacing

                Repeater {
                    id: networkRepeater

                    model: ScriptModel {
                        values: {
                            const connecting = Nmcli.connectingSsid();
                            const rank = n => n.active ? 0 : n.ssid === connecting ? 1 : Nmcli.hasSavedProfile(n.ssid) ? 2 : 3;
                            return [...Nmcli.networks].sort((a, b) => rank(a) - rank(b) || b.strength - a.strength);
                        }
                    }

                    RowLayout {
                        id: networkItem

                        required property Nmcli.AccessPoint modelData
                        readonly property bool isConnecting: root.connectingToSsid === modelData.ssid
                        readonly property bool loading: networkItem.isConnecting

                        Layout.preferredHeight: implicitHeight
                        Layout.fillWidth: true
                        Layout.rightMargin: Tokens.padding.extraSmall
                        spacing: Tokens.spacing.small

                        opacity: 0
                        scale: 0.7

                        Component.onCompleted: {
                            opacity = 1;
                            scale = 1;
                        }

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }

                        Behavior on scale {
                            Anim {}
                        }

                        MaterialIcon {
                            text: Icons.getNetworkIcon(networkItem.modelData.strength)
                            color: networkItem.modelData.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        }

                        MaterialIcon {
                            visible: networkItem.modelData.isSecure
                            text: "lock"
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            Layout.leftMargin: Tokens.spacing.extraSmall
                            Layout.rightMargin: Tokens.spacing.extraSmall
                            Layout.fillWidth: true
                            text: networkItem.modelData.ssid
                            elide: Text.ElideRight
                            font: Tokens.font.body.builders.medium.weight(networkItem.modelData.active ? Font.Medium : Font.Normal).build()
                            color: networkItem.modelData.active ? Colours.palette.m3primary : Colours.palette.m3onSurface
                        }

                        StyledRect {
                            implicitWidth: implicitHeight
                            implicitHeight: wirelessConnectIcon.implicitHeight + Tokens.padding.extraSmall

                            radius: Tokens.rounding.full
                            color: Qt.alpha(Colours.palette.m3primary, networkItem.modelData.active ? 1 : 0)

                            CircularIndicator {
                                anchors.fill: parent
                                running: networkItem.loading
                            }

                            StateLayer {
                                color: networkItem.modelData.active ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                                disabled: networkItem.loading || !Nmcli.wifiEnabled

                                onClicked: {
                                    if (networkItem.modelData.active) {
                                        Nmcli.disconnectFromNetwork();
                                    } else {
                                        root.connectingToSsid = networkItem.modelData.ssid;
                                        NetworkConnection.handleConnect(networkItem.modelData, null, network => {
                                            // Password is required - show password dialog
                                            root.connectingToSsid = "";
                                            root.passwordNetwork = network;
                                            root.showPasswordDialog = true;
                                            root.popouts.currentName = "wirelesspassword";
                                        });

                                        // Clear connecting state if connection succeeds immediately (saved profile)
                                        // This is handled by the onActiveChanged connection below
                                    }
                                }
                            }

                            MaterialIcon {
                                id: wirelessConnectIcon

                                anchors.centerIn: parent
                                animate: true
                                text: networkItem.modelData.active ? "link_off" : "link"
                                color: networkItem.modelData.active ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface

                                opacity: networkItem.loading ? 0 : 1

                                Behavior on opacity {
                                    Anim {
                                        type: Anim.DefaultEffects
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    StyledRect {
        Layout.topMargin: Tokens.spacing.small
        Layout.fillWidth: true
        implicitHeight: rescanBtn.implicitHeight + Tokens.padding.small

        radius: Tokens.rounding.full
        color: Colours.palette.m3primaryContainer

        StateLayer {
            color: Colours.palette.m3onPrimaryContainer
            disabled: Nmcli.scanning || !Nmcli.wifiEnabled
            onClicked: Nmcli.rescanWifi()
        }

        RowLayout {
            id: rescanBtn

            anchors.centerIn: parent
            spacing: Tokens.spacing.small
            opacity: Nmcli.scanning ? 0 : 1

            MaterialIcon {
                id: scanIcon

                Layout.topMargin: Math.round(fontInfo.pointSize * 0.0575)
                animate: true
                text: "wifi_find"
                color: Colours.palette.m3onPrimaryContainer
            }

            StyledText {
                Layout.topMargin: -Math.round(scanIcon.fontInfo.pointSize * 0.0575)
                text: Tr.tr("Rescan networks")
                color: Colours.palette.m3onPrimaryContainer
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        CircularIndicator {
            anchors.centerIn: parent
            strokeWidth: Tokens.padding.extraSmall / 2
            bgColour: "transparent"
            implicitSize: parent.implicitHeight - Tokens.padding.large
            running: Nmcli.scanning
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.small
        Layout.rightMargin: Tokens.padding.extraSmall
        implicitHeight: 1
        color: Colours.palette.m3outlineVariant
        opacity: 0.4
    }

    // Hotspot section
    StyledText {
        Layout.topMargin: Tokens.spacing.extraSmall
        Layout.rightMargin: Tokens.padding.extraSmall
        text: Tr.tr("Hotspot")
        font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
    }

    Toggle {
        id: hotspotPopoutToggle

        label: Hotspot.active ? (Hotspot.activeSsid || Hotspot.ssid) : Tr.trCtx("Enabled", "toggle label")
        toggle.enabled: !Hotspot.busy && Hotspot.available
        toggle.onToggled: checked ? Hotspot.start() : Hotspot.stop()

        Binding {
            target: hotspotPopoutToggle.toggle
            property: "checked"
            value: Hotspot.active
            restoreMode: Binding.RestoreBinding
        }
    }

    RowLayout {
        visible: Hotspot.active && !Hotspot.open
        Layout.fillWidth: true
        Layout.rightMargin: Tokens.padding.extraSmall
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: "key"
            fontStyle: Tokens.font.icon.small
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledText {
            Layout.fillWidth: true
            text: root.showHotspotPassword ? Hotspot.password : "••••••••••••"
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }

        StyledRect {
            implicitWidth: implicitHeight
            implicitHeight: hotspotEyeIcon.implicitHeight + Tokens.padding.extraSmall
            radius: Tokens.rounding.full
            color: "transparent"

            StateLayer {
                color: Colours.palette.m3onSurface
                onClicked: root.showHotspotPassword = !root.showHotspotPassword
            }

            MaterialIcon {
                id: hotspotEyeIcon

                anchors.centerIn: parent
                text: root.showHotspotPassword ? "visibility_off" : "visibility"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        StyledRect {
            implicitWidth: implicitHeight
            implicitHeight: hotspotCopyIcon.implicitHeight + Tokens.padding.extraSmall
            radius: Tokens.rounding.full
            color: "transparent"

            StateLayer {
                color: Colours.palette.m3onSurface
                onClicked: Hotspot.copyPassword()
            }

            MaterialIcon {
                id: hotspotCopyIcon

                anchors.centerIn: parent
                text: "content_copy"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }

    StyledText {
        visible: !Hotspot.active && Hotspot.lastError.length > 0
        Layout.fillWidth: true
        Layout.rightMargin: Tokens.padding.extraSmall
        text: Hotspot.lastError
        color: Colours.palette.m3error
        font: Tokens.font.label.small
        wrapMode: Text.WordWrap
    }

    Connections {
        function onConnectionFailed(ssid: string): void {
            if (root.connectingToSsid === ssid)
                root.connectingToSsid = "";
        }

        function onActiveChanged(): void {
            if (Nmcli.active && root.connectingToSsid === Nmcli.active.ssid) {
                root.connectingToSsid = "";
                // Close password dialog if we successfully connected
                if (root.showPasswordDialog && root.passwordNetwork && Nmcli.active.ssid === root.passwordNetwork.ssid) {
                    root.showPasswordDialog = false;
                    root.passwordNetwork = null;
                    if (root.popouts.currentName === "wirelesspassword") {
                        root.popouts.currentName = "network";
                    }
                }
            }
        }

        function onScanningChanged(): void {
            if (!Nmcli.scanning)
                scanIcon.rotation = 0;
        }

        function onWifiEnabledChanged(): void {
            if (!Nmcli.wifiEnabled && root.popouts.hovered) {
                root.lockedWifiAreaHeight = Math.max(root.lockedWifiAreaHeight, wifiAreaContainer.height);
            }
        }

        target: Nmcli
    }

    Connections {
        function onCurrentNameChanged(): void {
            if (root.popouts.currentName === "network" && Nmcli.wifiEnabled) {
                Nmcli.rescanWifi();
            }
            if (root.popouts.currentName !== "network") {
                root.lockedWifiAreaHeight = 0;
            }
            // Clear password network when leaving password dialog
            if (root.popouts.currentName !== "wirelesspassword" && root.showPasswordDialog) {
                root.showPasswordDialog = false;
                root.passwordNetwork = null;
            }
        }

        function onHoveredChanged(): void {
            if (!root.popouts.hovered) {
                root.lockedWifiAreaHeight = 0;
            }
        }

        function onHasCurrentChanged(): void {
            if (!root.popouts.hasCurrent) {
                root.lockedWifiAreaHeight = 0;
            }
        }

        target: root.popouts
    }

    component Toggle: RowLayout {
        required property string label
        property alias checked: toggle.checked
        property alias toggle: toggle

        Layout.fillWidth: true
        Layout.rightMargin: Tokens.padding.extraSmall
        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            text: parent.label
        }

        StyledSwitch {
            id: toggle
        }
    }
}
