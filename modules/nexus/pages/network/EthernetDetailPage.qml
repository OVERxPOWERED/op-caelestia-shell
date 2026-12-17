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

// Detail / multi-profile settings sub-page for an Ethernet device.
PageBase {
    id: root

    readonly property string ifaceName: nState.selectedEthernetInterface
    readonly property Nmcli.EthernetDevice device: Nmcli.ethernetDevices.find(d => d.iface === root.ifaceName) ?? null
    readonly property var details: Nmcli.ethernetDeviceDetails

    // All saved ethernet profiles belonging to this interface (or unbound).
    readonly property var ethernetProfiles: Nmcli.allConnections.filter(c => c.type === "802-3-ethernet" && (!c.device || c.device === root.ifaceName || !root.ifaceName))

    property string selectedProfileUuid: nState.selectedConnectionUuid
    property string activeConnectionName: root.device?.connection ?? ""
    readonly property string connRef: root.selectedProfileUuid || ((root.device?.connection && root.device.connection.length > 0) ? root.device.connection : root.activeConnectionName)
    readonly property bool useUuid: root.selectedProfileUuid.length > 0

    property bool profileLoaded: false
    property bool savingConfig: false
    property bool showNewProfileInput: false
    property bool creatingProfile: false
    property string saveError: ""

    // General profile state
    property string profileName: ""
    property bool autoconnect: true
    property int autoconnectPriority: 0
    property bool allUsers: true
    property string metered: "unknown"

    // Hardware / Link state
    property string macPreset: "" // "" | "preserve" | "permanent" | "random" | "stable" | "custom"
    property string customMac: ""
    property string ethMtu: ""
    property string linkMode: "auto" // "auto" | "auto-negotiate" | "manual"
    property int linkSpeed: 1000
    property string linkDuplex: "full"
    property string wakeOnLan: "default"

    // Snapshots
    property string origProfileName: ""
    property bool origAutoconnect: true
    property int origAutoconnectPriority: 0
    property bool origAllUsers: true
    property string origMetered: "unknown"
    property string origMacPreset: ""
    property string origCustomMac: ""
    property string origEthMtu: ""
    property string origLinkMode: "auto"
    property int origLinkSpeed: 1000
    property string origLinkDuplex: "full"
    property string origWakeOnLan: "default"

    readonly property string effectiveClonedMac: root.macPreset === "custom" ? root.customMac.trim() : root.macPreset
    readonly property string origEffectiveClonedMac: root.origMacPreset === "custom" ? root.origCustomMac.trim() : root.origMacPreset

    readonly property bool hasGeneralChanges: root.profileLoaded && (
        root.profileName.trim() !== root.origProfileName ||
        root.autoconnect !== root.origAutoconnect ||
        root.autoconnectPriority !== root.origAutoconnectPriority ||
        root.allUsers !== root.origAllUsers ||
        root.metered !== root.origMetered ||
        root.effectiveClonedMac !== root.origEffectiveClonedMac ||
        root.ethMtu.trim() !== root.origEthMtu ||
        root.linkMode !== root.origLinkMode ||
        (root.linkMode === "manual" && (root.linkSpeed !== root.origLinkSpeed || root.linkDuplex !== root.origLinkDuplex)) ||
        root.wakeOnLan !== root.origWakeOnLan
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

        if (root.linkMode === "manual")
            linkModeSelect.active = linkManualItem;
        else if (root.linkMode === "auto-negotiate")
            linkModeSelect.active = linkAutoNegItem;
        else
            linkModeSelect.active = linkDefaultItem;

        if (root.linkSpeed === 10)
            speedSelect.active = speed10Item;
        else if (root.linkSpeed === 100)
            speedSelect.active = speed100Item;
        else if (root.linkSpeed === 2500)
            speedSelect.active = speed2500Item;
        else if (root.linkSpeed === 5000)
            speedSelect.active = speed5000Item;
        else if (root.linkSpeed === 10000)
            speedSelect.active = speed10000Item;
        else
            speedSelect.active = speed1000Item;

        duplexSelect.active = root.linkDuplex === "half" ? duplexHalfItem : duplexFullItem;

        if (root.wakeOnLan === "ignore")
            wolSelect.active = wolIgnoreItem;
        else if (root.wakeOnLan === "magic")
            wolSelect.active = wolMagicItem;
        else if (root.wakeOnLan === "phy")
            wolSelect.active = wolPhyItem;
        else if (root.wakeOnLan === "unicast")
            wolSelect.active = wolUnicastItem;
        else if (root.wakeOnLan === "multicast")
            wolSelect.active = wolMulticastItem;
        else if (root.wakeOnLan === "broadcast")
            wolSelect.active = wolBroadcastItem;
        else
            wolSelect.active = wolDefaultItem;
    }

    function loadProfile(): void {
        if (!root.connRef)
            return;
        root.profileLoaded = false;
        Nmcli.getConnectionProfile(root.connRef, root.useUuid, true, cfg => {
            if (!cfg)
                return;
            if (cfg.uuid && !root.selectedProfileUuid)
                root.selectedProfileUuid = cfg.uuid;
            root.activeConnectionName = cfg.id || root.activeConnectionName;

            root.profileName = cfg.id || "";
            root.autoconnect = cfg.autoconnect;
            root.autoconnectPriority = cfg.autoconnectPriority;
            root.allUsers = cfg.allUsers;
            root.metered = cfg.metered || "unknown";

            const mac = (cfg.ethernet.clonedMac || "").trim();
            if (["", "preserve", "permanent", "random", "stable"].includes(mac)) {
                root.macPreset = mac;
                root.customMac = "";
            } else {
                root.macPreset = "custom";
                root.customMac = mac;
            }
            root.ethMtu = cfg.ethernet.mtu || "";

            if (!cfg.ethernet.autoNegotiate && cfg.ethernet.speed > 0) {
                root.linkMode = "manual";
                root.linkSpeed = cfg.ethernet.speed;
                root.linkDuplex = cfg.ethernet.duplex || "full";
            } else if (cfg.ethernet.autoNegotiate) {
                root.linkMode = "auto-negotiate";
                root.linkSpeed = 1000;
                root.linkDuplex = "full";
            } else {
                root.linkMode = "auto";
                root.linkSpeed = 1000;
                root.linkDuplex = "full";
            }
            root.wakeOnLan = cfg.ethernet.wakeOnLan || "default";

            root.origProfileName = root.profileName.trim();
            root.origAutoconnect = root.autoconnect;
            root.origAutoconnectPriority = root.autoconnectPriority;
            root.origAllUsers = root.allUsers;
            root.origMetered = root.metered;
            root.origMacPreset = root.macPreset;
            root.origCustomMac = root.customMac.trim();
            root.origEthMtu = root.ethMtu.trim();
            root.origLinkMode = root.linkMode;
            root.origLinkSpeed = root.linkSpeed;
            root.origLinkDuplex = root.linkDuplex;
            root.origWakeOnLan = root.wakeOnLan;

            root.syncSelects();
            ipv4Section.load(cfg.ipv4);
            ipv6Section.load(cfg.ipv6);
            root.profileLoaded = true;
        });
    }

    function selectProfile(uuid: string): void {
        root.selectedProfileUuid = uuid;
        root.saveError = "";
        loadProfile();
    }

    function saveProfile(): void {
        if (!root.connRef)
            return;
        root.saveError = "";

        if (!root.profileName.trim()) {
            profileNameRow.field.isError = true;
            return;
        }
        if (root.macPreset === "custom" && !root.isValidMac(root.customMac.trim())) {
            customMacRow.field.isError = true;
            return;
        }
        if (root.ethMtu.trim() && (!/^\d+$/.test(root.ethMtu.trim()) || parseInt(root.ethMtu.trim(), 10) < 576)) {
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

        const ethChanges = {};
        let hasEthChanges = false;
        if (root.effectiveClonedMac !== root.origEffectiveClonedMac) {
            ethChanges.clonedMac = root.effectiveClonedMac;
            hasEthChanges = true;
        }
        if (root.ethMtu.trim() !== root.origEthMtu) {
            ethChanges.mtu = root.ethMtu.trim();
            hasEthChanges = true;
        }
        if (root.linkMode !== root.origLinkMode || (root.linkMode === "manual" && (root.linkSpeed !== root.origLinkSpeed || root.linkDuplex !== root.origLinkDuplex))) {
            ethChanges.linkMode = root.linkMode;
            ethChanges.speed = root.linkSpeed;
            ethChanges.duplex = root.linkDuplex;
            hasEthChanges = true;
        }
        if (root.wakeOnLan !== root.origWakeOnLan) {
            ethChanges.wakeOnLan = root.wakeOnLan;
            hasEthChanges = true;
        }
        if (hasEthChanges)
            changes.ethernet = ethChanges;

        if (ipv4Section.hasChanges)
            changes.ipv4 = ipv4Section.toConfig();
        if (ipv6Section.hasChanges)
            changes.ipv6 = ipv6Section.toConfig();

        root.savingConfig = true;
        Nmcli.modifyConnectionProfile(root.connRef, root.useUuid, changes, true, result => {
            root.savingConfig = false;
            if (result && result.success) {
                root.origProfileName = root.profileName.trim();
                root.origAutoconnect = root.autoconnect;
                root.origAutoconnectPriority = root.autoconnectPriority;
                root.origAllUsers = root.allUsers;
                root.origMetered = root.metered;
                root.origMacPreset = root.macPreset;
                root.origCustomMac = root.customMac.trim();
                root.origEthMtu = root.ethMtu.trim();
                root.origLinkMode = root.linkMode;
                root.origLinkSpeed = root.linkSpeed;
                root.origLinkDuplex = root.linkDuplex;
                root.origWakeOnLan = root.wakeOnLan;
                ipv4Section.markSaved();
                ipv6Section.markSaved();
                Toaster.toast(Tr.tr("Ethernet settings saved"), root.profileName.trim(), "check", Toast.Success);
            } else {
                root.saveError = (result && result.error) ? result.error.trim().split("\n")[0] : Tr.tr("Failed to save settings");
                if (ipv4Section.hasChanges)
                    ipv4Section.markError();
                if (ipv6Section.hasChanges)
                    ipv6Section.markError();
            }
        });
    }

    title: root.profileName || root.device?.connection || root.activeConnectionName || root.ifaceName || Tr.tr("Ethernet")
    isSubPage: true

    Component.onCompleted: {
        Nmcli.loadSavedConnections(() => {});
        if (root.ifaceName) {
            Nmcli.getEthernetDeviceDetails(root.ifaceName, () => {});
            Nmcli.getEthernetSpeed(root.ifaceName);
        }
        if (root.selectedProfileUuid) {
            loadProfile();
        } else if (root.ifaceName) {
            Nmcli.ensureEthernetConnection(root.ifaceName, conName => {
                if (conName) {
                    root.activeConnectionName = conName;
                    const match = Nmcli.allConnections.find(c => c.type === "802-3-ethernet" && c.name === conName);
                    if (match)
                        root.selectedProfileUuid = match.uuid;
                    loadProfile();
                }
            });
        }
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // ---- Action buttons --------------------------------------------------
        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.large - parent.spacing
            Layout.alignment: Qt.AlignHCenter
            Layout.minimumWidth: Math.round(root.cappedWidth * 0.7)
            spacing: Tokens.spacing.small

            ButtonBase {
                id: deleteBtn

                visible: root.useUuid
                fillWidth: true
                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3errorContainer
                inactiveOnColour: Colours.palette.m3onErrorContainer

                implicitWidth: deleteLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: deleteLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    Nmcli.deleteConnectionByUuid(root.selectedProfileUuid, res => {
                        if (res && res.success) {
                            Toaster.toast(Tr.tr("Profile deleted"), root.profileName, "delete", Toast.Info);
                            root.nState.closeSubPage();
                        }
                    });
                }

                ColumnLayout {
                    id: deleteLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "delete"
                        color: deleteBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Delete")
                        color: deleteBtn.onColour
                    }
                }
            }

            ButtonBase {
                id: connectBtn

                fillWidth: true
                shapeMorph: true
                isRound: true
                enabled: !root.device || root.device.state !== "unavailable"
                inactiveColour: root.device?.connected ? Colours.palette.m3primaryContainer : Colours.palette.m3secondaryContainer
                inactiveOnColour: root.device?.connected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer

                implicitWidth: connectLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: connectLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    if (root.device?.connected) {
                        if (root.useUuid)
                            Nmcli.deactivateConnectionByUuid(root.selectedProfileUuid, () => {});
                        else
                            Nmcli.disconnectEthernet(root.activeConnectionName, () => {});
                    } else {
                        if (root.useUuid)
                            Nmcli.activateConnectionByUuid(root.selectedProfileUuid, () => {});
                        else
                            Nmcli.connectEthernet(root.activeConnectionName, root.ifaceName, () => {});
                    }
                }

                ColumnLayout {
                    id: connectLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.device?.connected ? "link_off" : "link"
                        color: connectBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.device?.connected ? Tr.tr("Disconnect") : Tr.tr("Connect")
                        color: connectBtn.onColour
                    }
                }
            }
        }

        // ---- Connection info -------------------------------------------------
        SectionHeader {
            first: true
            visible: !!root.device
            text: Tr.tr("Connection")
        }

        InfoRow {
            first: true
            visible: !!root.device
            icon: "link"
            label: Tr.tr("Status")
            value: root.device?.connected ? Tr.trCtx("Connected", "ethernet link state") : Tr.trCtx("Not connected", "ethernet link state")
        }

        InfoRow {
            visible: !!root.device
            icon: "settings_ethernet"
            label: Tr.trCtx("Interface", "network interface")
            value: root.ifaceName || "—"
        }

        InfoRow {
            icon: "speed"
            label: Tr.tr("Speed")
            visible: !!root.device && Nmcli.ethernetSpeed.length > 0
            value: Nmcli.ethernetSpeed
        }

        InfoRow {
            visible: !!root.device
            icon: "lan"
            label: Tr.tr("IP address")
            value: root.details?.ipAddress || "—"
        }

        InfoRow {
            icon: "router"
            label: Tr.tr("Gateway")
            visible: !!root.device && (root.details?.gateway ?? "").length > 0
            value: root.details?.gateway || "—"
        }

        InfoRow {
            icon: "dns"
            label: Tr.tr("DNS servers")
            visible: !!root.device && (root.details?.dns?.length ?? 0) > 0
            value: (root.details?.dns ?? []).join(", ")
        }

        InfoRow {
            icon: "lan"
            label: Tr.tr("IPv6 address")
            visible: !!root.device && (root.details?.ipv6Address ?? "").length > 0
            value: root.details?.ipv6Address || "—"
        }

        InfoRow {
            icon: "router"
            label: Tr.tr("IPv6 gateway")
            visible: !!root.device && (root.details?.ipv6Gateway ?? "").length > 0
            value: root.details?.ipv6Gateway || "—"
        }

        InfoRow {
            icon: "dns"
            label: Tr.tr("IPv6 DNS servers")
            visible: !!root.device && (root.details?.ipv6Dns?.length ?? 0) > 0
            value: (root.details?.ipv6Dns ?? []).join(", ")
        }

        InfoRow {
            last: true
            visible: !!root.device
            icon: "memory"
            label: Tr.tr("MAC address")
            value: root.details?.macAddress || "—"
        }

        // ---- Wired profiles (multi-profile support) --------------------------
        SectionHeader {
            first: !root.device
            text: Tr.tr("Wired profiles")
        }

        Repeater {
            id: profileRepeater

            model: ScriptModel {
                values: root.ethernetProfiles
            }

            delegate: ConnectedRect {
                id: profRow

                required property var modelData
                required property int index
                readonly property bool isSelected: modelData.uuid === root.selectedProfileUuid

                Layout.fillWidth: true
                first: index === 0
                implicitHeight: profLayout.implicitHeight + Tokens.padding.medium * 2
                color: isSelected ? Colours.tPalette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer

                StateLayer {
                    onClicked: root.selectProfile(profRow.modelData.uuid)
                }

                RowLayout {
                    id: profLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: profRow.modelData.active ? "lan" : "settings_ethernet"
                        fill: profRow.modelData.active ? 1 : 0
                        color: profRow.isSelected ? Colours.palette.m3onSecondaryContainer : (profRow.modelData.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant)
                        fontStyle: Tokens.font.icon.medium
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: profRow.modelData.name
                            color: profRow.isSelected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: profRow.modelData.active
                                ? Tr.tr("Active")
                                : (profRow.isSelected ? Tr.tr("Editing") : Tr.tr("Tap to edit"))
                            color: profRow.isSelected ? Colours.palette.m3onSecondaryContainer : (profRow.modelData.active ? Colours.palette.m3primary : Colours.palette.m3outline)
                            font: Tokens.font.label.small
                        }
                    }

                    IconButton {
                        type: IconButton.Tonal
                        isRound: true
                        enabled: !root.device || root.device.state !== "unavailable"
                        icon: profRow.modelData.active ? "link_off" : "link"
                        onClicked: {
                            if (profRow.modelData.active)
                                Nmcli.deactivateConnectionByUuid(profRow.modelData.uuid, () => {});
                            else
                                Nmcli.activateConnectionByUuid(profRow.modelData.uuid, () => {});
                        }
                    }
                }
            }
        }

        RowButton {
            first: root.ethernetProfiles.length === 0
            last: !root.showNewProfileInput
            icon: "add"
            text: Tr.tr("Add wired profile")
            subtext: Tr.tr("Create an additional profile (e.g. static IP or lab subnet)")
            trailingIcon: root.showNewProfileInput ? "expand_less" : "expand_more"
            onClicked: root.showNewProfileInput = !root.showNewProfileInput
        }

        ConnectedRect {
            Layout.fillWidth: true
            visible: root.showNewProfileInput
            last: true
            implicitHeight: newProfileLayout.implicitHeight + Tokens.padding.large * 2

            RowLayout {
                id: newProfileLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: newProfileField

                    Layout.fillWidth: true
                    placeholderText: Tr.tr("New profile name")
                    leadingIcon: "label"
                    inputMethodHints: Qt.ImhNoPredictiveText
                }

                IconTextButton {
                    type: TextButton.Filled
                    isRound: true
                    disabled: root.creatingProfile || newProfileField.text.trim().length === 0
                    icon: "add"
                    text: Tr.tr("Create")
                    onClicked: {
                        const name = newProfileField.text.trim();
                        if (!name)
                            return;
                        root.creatingProfile = true;
                        Nmcli.createEthernetProfile(name, root.ifaceName, res => {
                            root.creatingProfile = false;
                            if (res && res.success) {
                                newProfileField.text = "";
                                root.showNewProfileInput = false;
                                const created = Nmcli.allConnections.find(c => c.type === "802-3-ethernet" && c.name === name);
                                if (created)
                                    root.selectProfile(created.uuid);
                                Toaster.toast(Tr.tr("Wired profile created"), name, "settings_ethernet", Toast.Success);
                            } else {
                                Toaster.toast(Tr.tr("Failed to create profile"), res?.error || "", "error", Toast.Error);
                            }
                        });
                    }
                }
            }
        }

        // ---- Profile & Behaviour ---------------------------------------------
        SectionHeader {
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
            subtext: Tr.tr("Bring up this profile automatically when a cable is plugged in")
            checked: root.autoconnect
            enabled: root.profileLoaded
            onToggled: root.autoconnect = checked
        }

        StepperRow {
            label: Tr.tr("Autoconnect priority")
            subtext: Tr.tr("Higher numbers are preferred when multiple profiles match")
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

        // ---- Hardware & Link -------------------------------------------------
        SectionHeader {
            text: Tr.tr("Hardware & link")
        }

        SelectRow {
            id: macSelect

            first: true
            label: Tr.tr("Cloned MAC address")
            subtext: Tr.tr("Override the hardware MAC address for this profile")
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
            id: mtuRow

            smallField: true
            label: Tr.tr("MTU")
            subtext: Tr.tr("Leave empty for automatic (default 1500)")
            placeholderText: Tr.tr("Auto")
            value: root.ethMtu
            errorText: Tr.tr("Enter an MTU >= 576")
            onValueEdited: val => root.ethMtu = val
        }

        SelectRow {
            id: linkModeSelect

            label: Tr.tr("Link negotiation")
            subtext: Tr.tr("Auto-negotiate or force a specific speed and duplex")
            fallbackText: Tr.tr("Ignore (hardware default)")
            fallbackIcon: "speed"
            disabled: !root.profileLoaded

            onSelected: item => {
                if (item === linkManualItem)
                    root.linkMode = "manual";
                else if (item === linkAutoNegItem)
                    root.linkMode = "auto-negotiate";
                else
                    root.linkMode = "auto";
            }

            menuItems: [
                MenuItem {
                    id: linkDefaultItem

                    icon: "auto_awesome"
                    text: Tr.tr("Ignore (hardware default)")
                },
                MenuItem {
                    id: linkAutoNegItem

                    icon: "sync"
                    text: Tr.tr("Auto-negotiate")
                },
                MenuItem {
                    id: linkManualItem

                    icon: "tune"
                    text: Tr.trCtx("Manual", "ethernet link negotiation")
                }
            ]
        }

        SelectRow {
            id: speedSelect

            visible: root.linkMode === "manual"
            label: Tr.tr("Link speed")
            fallbackText: "1 Gbps"
            fallbackIcon: "speed"
            disabled: !root.profileLoaded

            onSelected: item => {
                if (item === speed10Item)
                    root.linkSpeed = 10;
                else if (item === speed100Item)
                    root.linkSpeed = 100;
                else if (item === speed2500Item)
                    root.linkSpeed = 2500;
                else if (item === speed5000Item)
                    root.linkSpeed = 5000;
                else if (item === speed10000Item)
                    root.linkSpeed = 10000;
                else
                    root.linkSpeed = 1000;
            }

            menuItems: [
                MenuItem {
                    id: speed10Item

                    icon: "speed"
                    text: "10 Mbps"
                },
                MenuItem {
                    id: speed100Item

                    icon: "speed"
                    text: "100 Mbps"
                },
                MenuItem {
                    id: speed1000Item

                    icon: "speed"
                    text: "1 Gbps"
                },
                MenuItem {
                    id: speed2500Item

                    icon: "speed"
                    text: "2.5 Gbps"
                },
                MenuItem {
                    id: speed5000Item

                    icon: "speed"
                    text: "5 Gbps"
                },
                MenuItem {
                    id: speed10000Item

                    icon: "speed"
                    text: "10 Gbps"
                }
            ]
        }

        SelectRow {
            id: duplexSelect

            visible: root.linkMode === "manual"
            label: Tr.tr("Duplex")
            fallbackText: Tr.tr("Full")
            fallbackIcon: "swap_horiz"
            disabled: !root.profileLoaded

            onSelected: item => root.linkDuplex = item === duplexHalfItem ? "half" : "full"

            menuItems: [
                MenuItem {
                    id: duplexFullItem

                    icon: "swap_horiz"
                    text: Tr.tr("Full")
                },
                MenuItem {
                    id: duplexHalfItem

                    icon: "sync_alt"
                    text: Tr.tr("Half")
                }
            ]
        }

        SelectRow {
            id: wolSelect

            last: true
            label: Tr.tr("Wake-on-LAN")
            subtext: Tr.tr("Configure Ethernet power-on wake triggers")
            fallbackText: Tr.tr("Default")
            fallbackIcon: "power_settings_new"
            disabled: !root.profileLoaded

            onSelected: item => {
                if (item === wolIgnoreItem)
                    root.wakeOnLan = "ignore";
                else if (item === wolMagicItem)
                    root.wakeOnLan = "magic";
                else if (item === wolPhyItem)
                    root.wakeOnLan = "phy";
                else if (item === wolUnicastItem)
                    root.wakeOnLan = "unicast";
                else if (item === wolMulticastItem)
                    root.wakeOnLan = "multicast";
                else if (item === wolBroadcastItem)
                    root.wakeOnLan = "broadcast";
                else
                    root.wakeOnLan = "default";
            }

            menuItems: [
                MenuItem {
                    id: wolDefaultItem

                    icon: "auto_awesome"
                    text: Tr.tr("Default")
                },
                MenuItem {
                    id: wolIgnoreItem

                    icon: "block"
                    text: Tr.tr("Ignore")
                },
                MenuItem {
                    id: wolMagicItem

                    icon: "bolt"
                    text: Tr.tr("Magic packet")
                },
                MenuItem {
                    id: wolPhyItem

                    icon: "cable"
                    text: Tr.tr("PHY activity")
                },
                MenuItem {
                    id: wolUnicastItem

                    icon: "send"
                    text: Tr.tr("Unicast")
                },
                MenuItem {
                    id: wolMulticastItem

                    icon: "hub"
                    text: Tr.tr("Multicast")
                },
                MenuItem {
                    id: wolBroadcastItem

                    icon: "cell_tower"
                    text: Tr.tr("Broadcast")
                }
            ]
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

        // Apply button — shown only when settings have unsaved changes.
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.large
            spacing: Tokens.spacing.medium
            visible: root.hasChanges || root.savingConfig

            Item {
                Layout.fillWidth: true
            }

            ButtonBase {
                id: applyBtn

                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3primary
                inactiveOnColour: Colours.palette.m3onPrimary
                stateLayer.disabled: !root.profileLoaded || root.savingConfig

                implicitWidth: applyContent.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: applyContent.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    if (root.profileLoaded && !root.savingConfig)
                        root.saveProfile();
                }

                AnimLoader {
                    id: applyContent

                    anchors.centerIn: parent
                    sourceComp: root.savingConfig ? applyLoadingComp : applyTextComp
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
                        text: Tr.tr("Apply")
                        color: applyBtn.onColour
                        animate: true
                    }
                }
            }
        }
    }
}
