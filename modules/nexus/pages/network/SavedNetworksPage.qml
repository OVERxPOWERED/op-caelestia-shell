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
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    property string activeFilter: "all" // "all" | "wifi" | "ethernet" | "vpn" | "other"
    property string busyUuid: ""

    readonly property var filteredConnections: {
        const list = Nmcli.allConnections.filter(c => {
            if (!c || c.type === "loopback")
                return false;
            if (root.activeFilter === "wifi")
                return c.type === "802-11-wireless";
            if (root.activeFilter === "ethernet")
                return c.type === "802-3-ethernet";
            if (root.activeFilter === "vpn")
                return c.type === "vpn" || c.type === "wireguard";
            if (root.activeFilter === "other")
                return !["802-11-wireless", "802-3-ethernet", "vpn", "wireguard"].includes(c.type);
            return true;
        });
        return [...list].sort((a, b) => {
            if (a.active !== b.active)
                return b.active - a.active;
            return (a.name || "").localeCompare(b.name || "");
        });
    }

    function iconForType(type: string, active: bool): string {
        if (type === "802-11-wireless")
            return active ? "wifi" : "signal_wifi_4_bar";
        if (type === "802-3-ethernet")
            return active ? "lan" : "settings_ethernet";
        if (type === "vpn" || type === "wireguard")
            return "vpn_key";
        if (type === "bridge" || type === "bond" || type === "vlan" || type === "team")
            return "hub";
        return "device_hub";
    }

    function labelForType(type: string): string {
        switch (type) {
        case "802-11-wireless":
            return Tr.tr("Wi-Fi");
        case "802-3-ethernet":
            return Tr.tr("Ethernet");
        case "wireguard":
            return "WireGuard";
        case "vpn":
            return Tr.tr("VPN");
        case "bridge":
            return Tr.tr("Bridge");
        case "bond":
            return Tr.tr("Bond");
        case "vlan":
            return "VLAN";
        case "pppoe":
            return "PPPoE";
        case "tun":
            return Tr.tr("Tunnel");
        default:
            return type || Tr.trCtx("Other", "connection type");
        }
    }

    function findSsidForUuid(uuid: string, fallbackName: string): string {
        for (const ssid of Nmcli.savedConnectionSsids) {
            if (Nmcli.resolveWifiUuid(ssid) === uuid)
                return ssid;
        }
        return fallbackName;
    }

    title: Tr.tr("Saved connections")
    isSubPage: true

    Component.onCompleted: Nmcli.loadSavedConnections(() => {})

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Filter bar
        ConnectedRect {
            Layout.fillWidth: true
            implicitHeight: filterLayout.implicitHeight + Tokens.padding.medium * 2
            first: true

            RowLayout {
                id: filterLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.large
                spacing: Tokens.spacing.extraSmall / 2

                StyledText {
                    text: Tr.trCtx("Type", "connection filter heading")
                    font: Tokens.font.title.small
                }

                Item {
                    Layout.fillWidth: true
                }

                TypeFilterBtn {
                    filterKey: "all"
                    text: Tr.trCtx("All", "connection filter")
                    topLeftRadius: pressed ? pressedRadius : implicitHeight / 2
                    bottomLeftRadius: pressed ? pressedRadius : implicitHeight / 2
                }

                TypeFilterBtn {
                    filterKey: "wifi"
                    text: Tr.tr("Wi-Fi")
                }

                TypeFilterBtn {
                    filterKey: "ethernet"
                    text: Tr.tr("Ethernet")
                }

                TypeFilterBtn {
                    filterKey: "vpn"
                    text: Tr.tr("VPN")
                }

                TypeFilterBtn {
                    filterKey: "other"
                    text: Tr.trCtx("Other", "connection filter")
                    topRightRadius: pressed ? pressedRadius : implicitHeight / 2
                    bottomRightRadius: pressed ? pressedRadius : implicitHeight / 2
                }
            }
        }

        ItemList {
            id: savedList

            showList: true
            last: true
            placeholderIcon: "wifi_find"
            placeholderText: Tr.tr("No saved connections")

            model: ScriptModel {
                values: root.filteredConnections
            }

            delegate: Item {
                id: saved

                required property int index
                required property var modelData

                readonly property bool isWifi: modelData.type === "802-11-wireless"
                readonly property bool isEthernet: modelData.type === "802-3-ethernet"
                readonly property bool isEditable: isWifi || isEthernet
                readonly property bool isBusy: root.busyUuid === modelData.uuid

                anchors.left: savedList.list.contentItem.left
                anchors.right: savedList.list.contentItem.right
                implicitHeight: savedLayout.implicitHeight + savedLayout.anchors.margins * 2

                StateLayer {
                    disabled: !saved.isEditable
                    radius: Tokens.rounding.extraSmall
                    bottomLeftRadius: saved.index === savedList?.list.count - 1 ? Tokens.rounding.extraLarge : radius
                    bottomRightRadius: saved.index === savedList?.list.count - 1 ? Tokens.rounding.extraLarge : radius

                    onClicked: {
                        if (saved.isWifi) {
                            root.nState.selectedConnectionUuid = saved.modelData.uuid;
                            root.nState.selectedNetworkSsid = root.findSsidForUuid(saved.modelData.uuid, saved.modelData.name);
                            root.nState.networkDetailsFromSaved = true;
                            root.nState.openSubPage(3);
                        } else if (saved.isEthernet) {
                            root.nState.selectedConnectionUuid = saved.modelData.uuid;
                            root.nState.selectedEthernetInterface = saved.modelData.device || Nmcli.ethernetDevices[0]?.iface || "";
                            root.nState.openSubPage(1);
                        }
                    }
                }

                RowLayout {
                    id: savedLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.extraLarge
                    anchors.rightMargin: Tokens.padding.large
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: root.iconForType(saved.modelData.type, saved.modelData.active)
                        fill: saved.modelData.active ? 1 : 0
                        color: saved.modelData.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: saved.modelData.name
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                const typeStr = root.labelForType(saved.modelData.type);
                                if (saved.modelData.active) {
                                    return saved.modelData.device
                                        ? Tr.tr("%1 • Connected (%2)").arg(typeStr).arg(saved.modelData.device)
                                        : Tr.tr("%1 • Connected").arg(typeStr);
                                }
                                if (saved.isWifi) {
                                    const ssid = root.findSsidForUuid(saved.modelData.uuid, saved.modelData.name);
                                    const sec = Nmcli.securityLabel(Nmcli.savedSecurityFor(ssid));
                                    return sec ? Tr.tr("%1 • %2").arg(typeStr).arg(sec) : typeStr;
                                }
                                return typeStr;
                            }
                            color: saved.modelData.active ? Colours.palette.m3primary : Colours.palette.m3outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    IconButton {
                        type: IconButton.Tonal
                        isRound: true
                        isToggle: true
                        checked: saved.modelData.active
                        enabled: !saved.isBusy
                        icon: saved.modelData.active ? "link_off" : "link"
                        onClicked: {
                            root.busyUuid = saved.modelData.uuid;
                            const done = res => {
                                root.busyUuid = "";
                                if (!(res && res.success))
                                    Toaster.toast(Tr.tr("Connection action failed"), res?.error?.trim()?.split("\n")[0] || saved.modelData.name, "error", Toast.Error);
                            };
                            if (saved.modelData.active)
                                Nmcli.deactivateConnectionByUuid(saved.modelData.uuid, done);
                            else
                                Nmcli.activateConnectionByUuid(saved.modelData.uuid, done);
                        }
                    }

                    IconButton {
                        visible: !saved.isEditable
                        type: IconButton.Tonal
                        isRound: true
                        inactiveColour: Colours.palette.m3errorContainer
                        inactiveOnColour: Colours.palette.m3onErrorContainer
                        enabled: !saved.isBusy
                        icon: "delete"
                        onClicked: {
                            root.busyUuid = saved.modelData.uuid;
                            Nmcli.deleteConnectionByUuid(saved.modelData.uuid, res => {
                                root.busyUuid = "";
                                if (res && res.success)
                                    Toaster.toast(Tr.tr("Connection deleted"), saved.modelData.name, "delete", Toast.Info);
                            });
                        }
                    }

                    MaterialIcon {
                        visible: saved.isEditable
                        text: "chevron_right"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                    }
                }
            }
        }
    }

    component TypeFilterBtn: TextButton {
        id: btn

        required property string filterKey
        readonly property bool selected: root.activeFilter === filterKey

        onClicked: root.activeFilter = filterKey

        defaultRadius: selected ? implicitHeight / 2 : Tokens.rounding.small
        pressedRadius: Tokens.rounding.extraSmall
        horizontalPadding: Tokens.padding.medium
        inactiveColour: selected ? Colours.palette.m3secondary : Colours.palette.m3secondaryContainer
        inactiveOnColour: selected ? Colours.palette.m3onSecondary : Colours.palette.m3onSecondaryContainer
    }
}
