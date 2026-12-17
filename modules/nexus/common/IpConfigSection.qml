pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

ColumnLayout {
    id: root

    property bool isIpv6: false
    property bool loaded: false
    property bool showAdvanced: false

    property string ipMethod: "auto"
    property bool ignoreAutoRoutes: false
    property bool neverDefault: false
    property bool requireAddressing: false

    property string origMethod: "auto"
    property string origAddresses: ""
    property string origGateway: ""
    property string origDns: ""
    property string origDnsSearch: ""
    property string origRoutes: ""
    property string origMetric: ""
    property bool origIgnoreAutoRoutes: false
    property bool origNeverDefault: false
    property bool origRequireAddressing: false

    readonly property bool isDisabled: root.ipMethod === "disabled" || root.ipMethod === "ignore"
    readonly property bool isManual: root.ipMethod === "manual"
    readonly property bool showDnsField: root.ipMethod === "manual" || root.ipMethod === "auto-dns"
    readonly property bool hasChanges: root.loaded && (
        root.ipMethod !== root.origMethod ||
        (root.isManual && (addressField.text.trim() !== root.origAddresses || gatewayField.text.trim() !== root.origGateway)) ||
        (root.showDnsField && dnsField.text.trim() !== root.origDns) ||
        (!root.isDisabled && (
            dnsSearchField.text.trim() !== root.origDnsSearch ||
            routesField.text.trim() !== root.origRoutes ||
            metricField.text.trim() !== root.origMetric ||
            root.ignoreAutoRoutes !== root.origIgnoreAutoRoutes ||
            root.neverDefault !== root.origNeverDefault ||
            root.requireAddressing !== root.origRequireAddressing
        ))
    )

    function isValidIpv4(ip: string): bool {
        return /^(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)$/.test(ip);
    }

    function isValidIpv4Cidr(cidr: string): bool {
        return /^(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\/(?:3[0-2]|[12]?\d)$/.test(cidr);
    }

    function isValidIpv6(ip: string): bool {
        return /^(([0-9a-fA-F]{1,4}:){7,7}[0-9a-fA-F]{1,4}|([0-9a-fA-F]{1,4}:){1,7}:|([0-9a-fA-F]{1,4}:){1,6}:[0-9a-fA-F]{1,4}|([0-9a-fA-F]{1,4}:){1,5}(:[0-9a-fA-F]{1,4}){1,2}|([0-9a-fA-F]{1,4}:){1,4}(:[0-9a-fA-F]{1,4}){1,3}|([0-9a-fA-F]{1,4}:){1,3}(:[0-9a-fA-F]{1,4}){1,4}|([0-9a-fA-F]{1,4}:){1,2}(:[0-9a-fA-F]{1,4}){1,5}|[0-9a-fA-F]{1,4}:((:[0-9a-fA-F]{1,4}){1,6})|:((:[0-9a-fA-F]{1,4}){1,7}|:))$/.test(ip);
    }

    function isValidIpv6Cidr(cidr: string): bool {
        const parts = cidr.split("/");
        if (parts.length !== 2)
            return false;
        const prefix = parseInt(parts[1], 10);
        return !isNaN(prefix) && prefix >= 0 && prefix <= 128 && String(prefix) === parts[1] && isValidIpv6(parts[0]);
    }

    function validateAddresses(text: string): bool {
        const trimmed = (text || "").trim();
        if (!trimmed)
            return false;
        const parts = trimmed.split(",");
        return parts.every(p => {
            const item = p.trim();
            return root.isIpv6 ? root.isValidIpv6Cidr(item) : root.isValidIpv4Cidr(item);
        });
    }

    function validateGateway(text: string): bool {
        const trimmed = (text || "").trim();
        if (!trimmed)
            return true;
        return root.isIpv6 ? root.isValidIpv6(trimmed) : root.isValidIpv4(trimmed);
    }

    function validateDns(text: string): bool {
        const trimmed = (text || "").trim();
        if (!trimmed)
            return true;
        const parts = trimmed.split(",");
        return parts.every(p => {
            const item = p.trim();
            return root.isIpv6 ? root.isValidIpv6(item) : root.isValidIpv4(item);
        });
    }

    function validateRoutes(text: string): bool {
        const trimmed = (text || "").trim();
        if (!trimmed)
            return true;
        const entries = trimmed.split(",");
        return entries.every(e => {
            const tokens = e.trim().split(/\s+/);
            if (tokens.length < 1 || tokens.length > 3)
                return false;
            const destOk = root.isIpv6 ? root.isValidIpv6Cidr(tokens[0]) : root.isValidIpv4Cidr(tokens[0]);
            if (!destOk)
                return false;
            if (tokens.length >= 2) {
                const gwOk = root.isIpv6 ? root.isValidIpv6(tokens[1]) : root.isValidIpv4(tokens[1]);
                if (!gwOk)
                    return false;
            }
            if (tokens.length === 3 && !/^\d+$/.test(tokens[2]))
                return false;
            return true;
        });
    }

    function syncMenuItem(method: string): void {
        if (method === "manual")
            methodSelect.active = manualItem;
        else if (method === "auto-dns")
            methodSelect.active = autoDnsItem;
        else if (method === "link-local")
            methodSelect.active = linkLocalItem;
        else if (method === "shared")
            methodSelect.active = sharedItem;
        else if (method === "ignore" && root.isIpv6)
            methodSelect.active = ignoreItem;
        else if (method === "disabled")
            methodSelect.active = disabledItem;
        else
            methodSelect.active = autoItem;
    }

    function load(cfg: var): void {
        if (!cfg)
            return;
        root.ipMethod = cfg.method || "auto";
        syncMenuItem(root.ipMethod);
        addressField.text = cfg.addresses || "";
        gatewayField.text = cfg.gateway || "";
        dnsField.text = cfg.dns || "";
        dnsSearchField.text = cfg.dnsSearch || "";
        routesField.text = cfg.routes || "";
        const metricVal = (cfg.routeMetric !== undefined && cfg.routeMetric >= 0) ? String(cfg.routeMetric) : "";
        metricField.text = metricVal;
        root.ignoreAutoRoutes = !!cfg.ignoreAutoRoutes;
        root.neverDefault = !!cfg.neverDefault;
        root.requireAddressing = cfg.mayFail === false;

        root.origMethod = root.ipMethod;
        root.origAddresses = addressField.text.trim();
        root.origGateway = gatewayField.text.trim();
        root.origDns = dnsField.text.trim();
        root.origDnsSearch = dnsSearchField.text.trim();
        root.origRoutes = routesField.text.trim();
        root.origMetric = metricVal;
        root.origIgnoreAutoRoutes = root.ignoreAutoRoutes;
        root.origNeverDefault = root.neverDefault;
        root.origRequireAddressing = root.requireAddressing;

        // Auto-expand advanced options if this profile already uses any of them.
        if (root.origDnsSearch || root.origRoutes || root.origMetric || root.origIgnoreAutoRoutes || root.origNeverDefault || root.origRequireAddressing)
            root.showAdvanced = true;

        addressField.isError = false;
        gatewayField.isError = false;
        dnsField.isError = false;
        routesField.isError = false;
        metricField.isError = false;
        root.loaded = true;
    }

    function validateForm(): bool {
        if (root.isManual) {
            if (!root.validateAddresses(addressField.text)) {
                addressField.isError = true;
                return false;
            }
            if (!root.validateGateway(gatewayField.text)) {
                gatewayField.isError = true;
                return false;
            }
        }
        if (root.showDnsField && !root.validateDns(dnsField.text)) {
            dnsField.isError = true;
            return false;
        }
        if (!root.isDisabled) {
            if (!root.validateRoutes(routesField.text)) {
                root.showAdvanced = true;
                routesField.isError = true;
                return false;
            }
            const metricTxt = metricField.text.trim();
            if (metricTxt.length > 0 && !/^\d+$/.test(metricTxt)) {
                root.showAdvanced = true;
                metricField.isError = true;
                return false;
            }
        }
        return true;
    }

    function toConfig(): var {
        const metricTxt = metricField.text.trim();
        const parsedMetric = metricTxt.length > 0 ? parseInt(metricTxt, 10) : -1;
        return {
            method: root.ipMethod,
            addresses: addressField.text.trim(),
            gateway: gatewayField.text.trim(),
            dns: dnsField.text.trim(),
            dnsSearch: dnsSearchField.text.trim(),
            routes: routesField.text.trim(),
            ignoreAutoRoutes: root.ignoreAutoRoutes,
            neverDefault: root.neverDefault,
            mayFail: !root.requireAddressing,
            routeMetric: isNaN(parsedMetric) ? -1 : parsedMetric
        };
    }

    function markSaved(): void {
        root.origMethod = root.ipMethod;
        root.origAddresses = addressField.text.trim();
        root.origGateway = gatewayField.text.trim();
        root.origDns = dnsField.text.trim();
        root.origDnsSearch = dnsSearchField.text.trim();
        root.origRoutes = routesField.text.trim();
        root.origMetric = metricField.text.trim();
        root.origIgnoreAutoRoutes = root.ignoreAutoRoutes;
        root.origNeverDefault = root.neverDefault;
        root.origRequireAddressing = root.requireAddressing;
    }

    function markError(): void {
        if (root.isManual)
            addressField.isError = true;
        else if (root.showDnsField)
            dnsField.isError = true;
    }

    Layout.fillWidth: true
    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        text: root.isIpv6 ? Tr.tr("IPv6") : Tr.tr("IPv4")
    }

    SelectRow {
        id: methodSelect

        Layout.fillWidth: true
        first: true
        last: root.isDisabled
        label: root.isIpv6 ? Tr.tr("IPv6 assignment") : Tr.tr("IP assignment")
        fallbackText: root.isIpv6 ? Tr.tr("Automatic (SLAAC/DHCPv6)") : Tr.tr("Automatic (DHCP)")
        fallbackIcon: "lan"

        menuItems: root.isIpv6
            ? [autoItem, autoDnsItem, manualItem, linkLocalItem, sharedItem, ignoreItem, disabledItem]
            : [autoItem, autoDnsItem, manualItem, linkLocalItem, sharedItem, disabledItem]

        onSelected: item => {
            if (item === manualItem)
                root.ipMethod = "manual";
            else if (item === autoDnsItem)
                root.ipMethod = "auto-dns";
            else if (item === linkLocalItem)
                root.ipMethod = "link-local";
            else if (item === sharedItem)
                root.ipMethod = "shared";
            else if (item === ignoreItem)
                root.ipMethod = "ignore";
            else if (item === disabledItem)
                root.ipMethod = "disabled";
            else
                root.ipMethod = "auto";
        }

        MenuItem {
            id: autoItem

            icon: "lan"
            text: root.isIpv6 ? Tr.tr("Automatic (SLAAC/DHCPv6)") : Tr.tr("Automatic (DHCP)")
        }

        MenuItem {
            id: autoDnsItem

            icon: "dns"
            text: Tr.tr("Automatic, DNS only")
        }

        MenuItem {
            id: manualItem

            icon: "edit"
            text: Tr.trCtx("Manual", "ip configuration method")
        }

        MenuItem {
            id: linkLocalItem

            icon: "settings_ethernet"
            text: Tr.tr("Link-Local Only")
        }

        MenuItem {
            id: sharedItem

            icon: "share"
            text: Tr.tr("Shared to other computers")
        }

        MenuItem {
            id: ignoreItem

            icon: "visibility_off"
            text: Tr.trCtx("Ignore", "ipv6 configuration method")
        }

        MenuItem {
            id: disabledItem

            icon: "block"
            text: Tr.tr("Disabled")
        }
    }

    RowButton {
        visible: !root.isDisabled
        last: !root.showAdvanced && !root.showDnsField
        icon: "tune"
        text: Tr.tr("Advanced routing & DNS")
        subtext: root.showAdvanced ? Tr.tr("Hide search domains, static routes & routing flags") : Tr.tr("Search domains, static routes, metric & routing flags")
        trailingIcon: root.showAdvanced ? "expand_less" : "expand_more"
        onClicked: root.showAdvanced = !root.showAdvanced
    }

    // Manual / DNS fields
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: root.showDnsField ? Tokens.spacing.medium : 0
        Layout.bottomMargin: root.showDnsField ? Tokens.spacing.small : 0
        spacing: Tokens.spacing.large
        visible: root.showDnsField

        StyledTextField {
            id: addressField

            Layout.fillWidth: true
            visible: root.isManual
            placeholderText: root.isIpv6 ? Tr.tr("IPv6 Addresses (CIDR)") : Tr.tr("Addresses (CIDR)")
            leadingIcon: "router"
            supportingText: root.isIpv6 ? Tr.tr("Comma-separated, e.g. 2001:db8::1/64") : Tr.tr("Comma-separated, e.g. 192.168.1.50/24")
            errorText: root.isIpv6 ? Tr.tr("Enter valid IPv6 CIDR addresses") : Tr.tr("Enter valid IPv4 CIDR addresses")
            inputMethodHints: Qt.ImhNoPredictiveText
            emptyIsValid: false
            validate: text => root.validateAddresses(text)
        }

        StyledTextField {
            id: gatewayField

            Layout.fillWidth: true
            visible: root.isManual
            placeholderText: root.isIpv6 ? Tr.tr("IPv6 Gateway") : Tr.tr("Gateway")
            leadingIcon: "exit_to_app"
            errorText: root.isIpv6 ? Tr.tr("Enter a valid IPv6 gateway address") : Tr.tr("Enter a valid gateway address")
            inputMethodHints: Qt.ImhNoPredictiveText
            validate: text => root.validateGateway(text)
        }

        StyledTextField {
            id: dnsField

            Layout.fillWidth: true
            placeholderText: root.isIpv6 ? Tr.tr("IPv6 DNS servers") : Tr.tr("DNS servers")
            leadingIcon: "dns"
            supportingText: Tr.tr("Comma-separated")
            errorText: root.isIpv6 ? Tr.tr("Enter valid IPv6 DNS server addresses") : Tr.tr("Enter valid DNS server addresses")
            inputMethodHints: Qt.ImhNoPredictiveText
            validate: text => root.validateDns(text)
        }
    }

    // Advanced DNS search, static routes, route metric & routing flags
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: (!root.isDisabled && root.showAdvanced) ? Tokens.spacing.small : 0
        spacing: Tokens.spacing.extraSmall / 2
        visible: !root.isDisabled && root.showAdvanced

        ColumnLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            spacing: Tokens.spacing.large

            StyledTextField {
                id: dnsSearchField

                Layout.fillWidth: true
                placeholderText: Tr.tr("DNS search domains")
                leadingIcon: "travel_explore"
                supportingText: Tr.tr("Comma-separated, e.g. corp.local, home.arpa")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            }

            StyledTextField {
                id: routesField

                Layout.fillWidth: true
                placeholderText: Tr.tr("Static routes")
                leadingIcon: "alt_route"
                supportingText: root.isIpv6 ? Tr.tr("dest/prefix [gateway] [metric], comma-separated") : Tr.tr("e.g. 10.0.0.0/8 192.168.1.1 100 (comma-separated)")
                errorText: Tr.tr("Use 'dest/prefix [gateway] [metric]' format")
                inputMethodHints: Qt.ImhNoPredictiveText
                validate: text => root.validateRoutes(text)
            }

            StyledTextField {
                id: metricField

                Layout.fillWidth: true
                placeholderText: Tr.tr("Route metric")
                leadingIcon: "low_priority"
                supportingText: Tr.tr("Leave empty for automatic metric")
                errorText: Tr.tr("Enter a non-negative integer")
                inputMethodHints: Qt.ImhDigitsOnly
                validate: /^$|^\d+$/
            }
        }

        ToggleRow {
            first: true
            text: Tr.tr("Never use for default route")
            subtext: Tr.tr("Only route traffic for this network's subnet and static routes")
            checked: root.neverDefault
            onToggled: root.neverDefault = checked
        }

        ToggleRow {
            text: Tr.tr("Ignore automatic routes")
            subtext: Tr.tr("Ignore routes pushed by DHCP / router advertisements")
            checked: root.ignoreAutoRoutes
            onToggled: root.ignoreAutoRoutes = checked
        }

        ToggleRow {
            last: true
            text: root.isIpv6 ? Tr.tr("Require IPv6 addressing") : Tr.tr("Require IPv4 addressing")
            subtext: Tr.tr("Fail the connection if addressing does not succeed")
            checked: root.requireAddressing
            onToggled: root.requireAddressing = checked
        }
    }
}
