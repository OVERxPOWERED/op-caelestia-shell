pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// Sub-page for manually adding/connecting to a Wi-Fi network (hidden, WPA2/WPA3 Personal,
// or WPA-Enterprise 802.1X). Reached from NetworkPage or when connecting to an 802.1X/secured AP.
PageBase {
    id: root

    property string securityMode: "wpa-psk" // "wpa-psk" | "sae" | "wpa-eap" | "none"
    property string eapMethod: "peap" // "peap" | "ttls" | "tls" | "pwd"
    property string phase2Auth: "mschapv2" // "mschapv2" | "pap" | "gtc" | "mschap"
    property bool showPassword: false
    property bool systemCaCerts: true
    property bool connecting: false
    property bool submitted: false
    property bool failed: false
    property string errorMessage: ""
    property bool success: false

    readonly property bool isPersonal: root.securityMode === "wpa-psk" || root.securityMode === "sae"
    readonly property bool isEnterprise: root.securityMode === "wpa-eap"
    readonly property bool needsPhase2: root.isEnterprise && (root.eapMethod === "peap" || root.eapMethod === "ttls")
    readonly property bool isTls: root.isEnterprise && root.eapMethod === "tls"

    function syncSecurityMenu(mode: string): void {
        if (mode === "sae")
            securitySelect.active = wpa3Item;
        else if (mode === "wpa-eap")
            securitySelect.active = enterpriseItem;
        else if (mode === "none")
            securitySelect.active = noneItem;
        else
            securitySelect.active = wpa2Item;
    }

    function submit(): void {
        const ssid = ssidField.text.trim();
        if (ssid.length === 0) {
            ssidField.isError = true;
            ssidField.forceActiveFocus();
            return;
        }
        if (root.isPersonal && passwordField.text.length < 8) {
            passwordField.isError = true;
            passwordField.forceActiveFocus();
            return;
        }
        if (root.isEnterprise) {
            if (identityField.text.trim().length === 0) {
                identityField.isError = true;
                identityField.forceActiveFocus();
                return;
            }
            if (root.isTls) {
                if (clientCertField.text.trim().length === 0) {
                    clientCertField.isError = true;
                    clientCertField.forceActiveFocus();
                    return;
                }
                if (privateKeyField.text.trim().length === 0) {
                    privateKeyField.isError = true;
                    privateKeyField.forceActiveFocus();
                    return;
                }
            } else if (eapPasswordField.text.length === 0) {
                eapPasswordField.isError = true;
                eapPasswordField.forceActiveFocus();
                return;
            }
        }

        root.failed = false;
        root.errorMessage = "";
        root.submitted = true;
        root.connecting = true;

        const createdProfileDirectly = hiddenToggle.checked || root.isEnterprise || root.securityMode === "sae";

        const onResult = result => {
            root.connecting = false;
            if (result && result.success) {
                root.success = true;
                root.nState.prefillNetworkSsid = "";
                root.nState.prefillNetworkHidden = true;
                root.nState.prefillNetworkSecurity = "wpa-psk";
                root.nState.closeSubPage();
            } else {
                root.failed = true;
                root.errorMessage = (result && result.error) ? result.error.trim().split("\n")[0] : "";
                if (root.isPersonal)
                    passwordField.isError = true;
                else if (root.isEnterprise && !root.isTls)
                    eapPasswordField.isError = true;
                // Clean up a half-created hidden profile so a retry starts fresh.
                if (hiddenToggle.checked)
                    Nmcli.forgetNetwork(ssid);
            }
        };

        if (createdProfileDirectly) {
            Nmcli.addWifiProfile({
                ssid: ssid,
                security: root.securityMode,
                hidden: hiddenToggle.checked,
                password: root.isEnterprise ? eapPasswordField.text : passwordField.text,
                eapMethod: root.eapMethod,
                identity: identityField.text.trim(),
                anonymousIdentity: anonIdentityField.text.trim(),
                phase2Auth: root.phase2Auth,
                caCert: caCertField.text.trim(),
                systemCaCerts: root.systemCaCerts,
                clientCert: clientCertField.text.trim(),
                privateKey: privateKeyField.text.trim(),
                privateKeyPassword: privateKeyPassField.text,
                domainSuffixMatch: domainMatchField.text.trim()
            }, onResult);
        } else {
            Nmcli.connectToNetwork(ssid, root.isPersonal ? passwordField.text : "", "", onResult);
        }
    }

    title: Tr.tr("Add network")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        Component.onCompleted: {
            if (root.nState.prefillNetworkSecurity) {
                root.securityMode = root.nState.prefillNetworkSecurity;
                root.syncSecurityMenu(root.securityMode);
            }
            if (root.nState.prefillNetworkSsid) {
                ssidField.text = root.nState.prefillNetworkSsid;
                hiddenToggle.checked = root.nState.prefillNetworkHidden;
                if (root.isPersonal)
                    passwordField.forceActiveFocus();
                else if (root.isEnterprise)
                    identityField.forceActiveFocus();
            }
        }

        Connections {
            function onSubPageClosed(): void {
                const ssid = ssidField.text.trim();
                if (root.submitted && root.connecting && !root.success && hiddenToggle.checked && ssid)
                    Nmcli.forgetNetwork(ssid);
                root.nState.prefillNetworkSsid = "";
                root.nState.prefillNetworkHidden = true;
                root.nState.prefillNetworkSecurity = "wpa-psk";
            }

            target: root.nState
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.extraSmall
            text: Tr.tr("Enter the details below to manually connect to a Wi-Fi network, including hidden and Enterprise (802.1X) networks.")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        StyledTextField {
            id: ssidField

            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            // TRANSLATORS: SSID is a protocol term, leave it untranslated
            placeholderText: Tr.tr("Network name (SSID)")
            // TRANSLATORS: sample network name, translate the e.g. but the name is a placeholder
            supportingText: Tr.tr("e.g. MyHiddenNetwork")
            leadingIcon: "wifi"
            errorText: Tr.tr("Network name is required")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText

            onAccepted: {
                if (root.isPersonal)
                    passwordField.forceActiveFocus();
                else if (root.isEnterprise)
                    identityField.forceActiveFocus();
                else
                    root.submit();
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall / 2

            ToggleRow {
                id: hiddenToggle

                first: true
                text: Tr.tr("Hidden network")
                subtext: Tr.tr("Actively probe for a network that doesn't broadcast its name")
                checked: true
            }

            SelectRow {
                id: securitySelect

                last: !root.isEnterprise
                label: Tr.tr("Security")
                // TRANSLATORS: WPA/WPA2 are protocol names, leave them untranslated
                fallbackText: Tr.tr("WPA/WPA2 Personal")
                fallbackIcon: "lock"

                onSelected: item => {
                    if (item === wpa3Item)
                        root.securityMode = "sae";
                    else if (item === enterpriseItem)
                        root.securityMode = "wpa-eap";
                    else if (item === noneItem)
                        root.securityMode = "none";
                    else
                        root.securityMode = "wpa-psk";
                }

                menuItems: [
                    MenuItem {
                        id: wpa2Item

                        icon: "lock"
                        // TRANSLATORS: WPA/WPA2 are protocol names, leave them untranslated
                        text: Tr.tr("WPA/WPA2 Personal")
                    },
                    MenuItem {
                        id: wpa3Item

                        icon: "enhanced_encryption"
                        // TRANSLATORS: WPA3 and SAE are protocol names, leave them untranslated
                        text: Tr.tr("WPA3 Personal (SAE)")
                    },
                    MenuItem {
                        id: enterpriseItem

                        icon: "domain_verification"
                        // TRANSLATORS: WPA and 802.1X are protocol names, leave them untranslated
                        text: Tr.tr("WPA Enterprise (802.1X)")
                    },
                    MenuItem {
                        id: noneItem

                        icon: "lock_open"
                        text: Tr.trCtx("None (open)", "wifi security type")
                    }
                ]
            }

            SelectRow {
                id: eapMethodSelect

                visible: root.isEnterprise
                last: !root.needsPhase2
                label: Tr.tr("EAP authentication")
                fallbackText: "PEAP"
                fallbackIcon: "verified_user"

                onSelected: item => {
                    if (item === ttlsItem)
                        root.eapMethod = "ttls";
                    else if (item === tlsItem)
                        root.eapMethod = "tls";
                    else if (item === pwdItem)
                        root.eapMethod = "pwd";
                    else
                        root.eapMethod = "peap";
                }

                menuItems: [
                    MenuItem {
                        id: peapItem

                        icon: "verified_user"
                        text: "PEAP"
                    },
                    MenuItem {
                        id: ttlsItem

                        icon: "verified_user"
                        text: "TTLS"
                    },
                    MenuItem {
                        id: tlsItem

                        icon: "badge"
                        text: "TLS"
                    },
                    MenuItem {
                        id: pwdItem

                        icon: "password"
                        text: "PWD"
                    }
                ]
            }

            SelectRow {
                id: phase2Select

                visible: root.needsPhase2
                last: true
                label: Tr.tr("Inner authentication (Phase 2)")
                fallbackText: "MSCHAPv2"
                fallbackIcon: "key"

                onSelected: item => {
                    if (item === papItem)
                        root.phase2Auth = "pap";
                    else if (item === gtcItem)
                        root.phase2Auth = "gtc";
                    else if (item === mschapItem)
                        root.phase2Auth = "mschap";
                    else
                        root.phase2Auth = "mschapv2";
                }

                menuItems: [
                    MenuItem {
                        id: mschapv2Item

                        icon: "key"
                        text: "MSCHAPv2"
                    },
                    MenuItem {
                        id: papItem

                        icon: "key"
                        text: "PAP"
                    },
                    MenuItem {
                        id: gtcItem

                        icon: "key"
                        text: "GTC"
                    },
                    MenuItem {
                        id: mschapItem

                        icon: "key"
                        text: "MSCHAP"
                    }
                ]
            }
        }

        // ---- Personal password (WPA2 / WPA3) ---------------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.isPersonal
            spacing: Tokens.spacing.small

            StyledTextField {
                id: passwordField

                Layout.fillWidth: true
                enabled: root.isPersonal
                placeholderText: Tr.tr("Password")
                leadingIcon: "key"
                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                // TRANSLATORS: WPA is a protocol name, leave it untranslated
                supportingText: Tr.tr("WPA passwords are at least 8 characters")
                errorText: root.failed ? (root.errorMessage || Tr.tr("Connection failed — check the password")) : Tr.tr("Password must be at least 8 characters")

                onAccepted: root.submit()
            }

            IconTextButton {
                Layout.alignment: Qt.AlignLeft
                type: TextButton.Tonal
                isRound: true
                icon: root.showPassword ? "visibility_off" : "visibility"
                text: root.showPassword ? Tr.tr("Hide password") : Tr.tr("Show password")
                onClicked: root.showPassword = !root.showPassword
            }
        }

        // ---- Enterprise (802.1X / EAP) credentials ---------------------------
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.isEnterprise
            spacing: Tokens.spacing.large

            StyledTextField {
                id: identityField

                Layout.fillWidth: true
                placeholderText: Tr.tr("Username / Identity")
                leadingIcon: "person"
                supportingText: Tr.tr("e.g. user@university.edu")
                errorText: Tr.tr("Identity is required for 802.1X")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onAccepted: root.isTls ? clientCertField.forceActiveFocus() : eapPasswordField.forceActiveFocus()
            }

            StyledTextField {
                id: anonIdentityField

                Layout.fillWidth: true
                visible: root.needsPhase2
                placeholderText: Tr.tr("Anonymous identity (optional)")
                leadingIcon: "person_outline"
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: !root.isTls
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: eapPasswordField

                    Layout.fillWidth: true
                    placeholderText: Tr.tr("Password")
                    leadingIcon: "key"
                    echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                    errorText: root.failed ? (root.errorMessage || Tr.tr("Authentication failed — check credentials")) : Tr.tr("Password is required")
                    onAccepted: root.submit()
                }

                IconTextButton {
                    Layout.alignment: Qt.AlignLeft
                    type: TextButton.Tonal
                    isRound: true
                    icon: root.showPassword ? "visibility_off" : "visibility"
                    text: root.showPassword ? Tr.tr("Hide password") : Tr.tr("Show password")
                    onClicked: root.showPassword = !root.showPassword
                }
            }

            StyledTextField {
                id: clientCertField

                Layout.fillWidth: true
                visible: root.isTls
                placeholderText: Tr.tr("Client certificate path")
                leadingIcon: "badge"
                supportingText: Tr.tr("Path to PEM/DER/PKCS#12 certificate file")
                errorText: Tr.tr("Client certificate is required for EAP-TLS")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            }

            StyledTextField {
                id: privateKeyField

                Layout.fillWidth: true
                visible: root.isTls
                placeholderText: Tr.tr("Private key path")
                leadingIcon: "vpn_key"
                errorText: Tr.tr("Private key is required for EAP-TLS")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            }

            StyledTextField {
                id: privateKeyPassField

                Layout.fillWidth: true
                visible: root.isTls
                placeholderText: Tr.tr("Private key password (optional)")
                leadingIcon: "key"
                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
            }

            ToggleRow {
                first: true
                last: true
                text: Tr.tr("Use system CA certificates")
                subtext: Tr.tr("Validate server certificate using system trust store")
                checked: root.systemCaCerts
                onToggled: root.systemCaCerts = checked
            }

            StyledTextField {
                id: caCertField

                Layout.fillWidth: true
                visible: !root.systemCaCerts
                placeholderText: Tr.tr("CA certificate path (optional)")
                leadingIcon: "verified"
                supportingText: Tr.tr("Leave empty to skip CA verification")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            }

            StyledTextField {
                id: domainMatchField

                Layout.fillWidth: true
                placeholderText: Tr.tr("Domain suffix match (optional)")
                leadingIcon: "dns"
                supportingText: Tr.tr("e.g. radius.example.edu")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.failed && root.errorMessage.length > 0
            text: root.errorMessage
            color: Colours.palette.m3error
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: Tokens.spacing.extraSmall - parent.spacing
            spacing: Tokens.spacing.small

            TextButton {
                Layout.fillHeight: true
                isRound: true
                horizontalPadding: Tokens.padding.extraLarge
                type: TextButton.Tonal
                text: Tr.trCtx("Cancel", "button")
                onClicked: root.nState.closeSubPage()
            }

            ButtonBase {
                id: connectBtn

                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3primary
                inactiveOnColour: Colours.palette.m3onPrimary
                stateLayer.disabled: root.connecting || ssidField.text.trim().length === 0

                implicitWidth: connectMetrics.width + Tokens.padding.extraLarge * 2
                implicitHeight: connectMetrics.height + Tokens.padding.medium * 2

                onClicked: {
                    if (!root.connecting && ssidField.text.trim().length > 0)
                        root.submit();
                }

                TextMetrics {
                    id: connectMetrics

                    text: Tr.tr("Connect")
                    font: connectBtn.font
                }

                AnimLoader {
                    id: connectContent

                    anchors.centerIn: parent
                    sourceComp: root.connecting ? connectLoadingComp : connectTextComp
                    outAnimType: Anim.SlowEffects
                    inAnimType: Anim.SlowEffects
                }

                Component {
                    id: connectLoadingComp

                    LoadingIndicator {
                        implicitSize: Math.round(Tokens.font.body.medium.pointSize * 1.4)
                        color: connectBtn.onColour
                    }
                }

                Component {
                    id: connectTextComp

                    StyledText {
                        text: connectMetrics.text
                        font: connectBtn.font
                        color: connectBtn.onColour
                    }
                }
            }
        }
    }
}
