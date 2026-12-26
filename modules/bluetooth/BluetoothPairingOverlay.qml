pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services

// Global Bluetooth pairing prompt shown over everything on the focused screen
// whenever BtAgent receives a request (unless suppressed, e.g. while locked).
Scope {
    id: root

    property bool suppressed: false
    readonly property ShellScreen targetScreen: Screens.screens.find(s => s.name === Hypr.focusedMonitor?.name) ?? Screens.screens[0] ?? Quickshell.screens[0] ?? null

    Binding {
        target: BtAgent
        property: "suppressed"
        value: root.suppressed
    }

    function applyBlurRule(): void {
        const enabled = Colours.transparency.enabled;
        const ignoreAlpha = Math.min(0.57, Math.max(0, Colours.transparency.base - 0.03));
        const ns = "caelestia-bluetooth-pairing";
        Hypr.extras.batchMessage(Hypr.usingLua ? [`eval hl.layer_rule({ match = { namespace = "${ns}" }, blur = ${enabled} })`, `eval hl.layer_rule({ match = { namespace = "${ns}" }, ignore_alpha = ${ignoreAlpha} })`] : [`keyword layerrule blur ${enabled ? 1 : 0}, match:namespace ${ns}`, `keyword layerrule ignore_alpha ${ignoreAlpha}, match:namespace ${ns}`]);
    }

    Component.onCompleted: applyBlurRule()

    Connections {
        function onConfigReloaded(): void {
            root.applyBlurRule();
        }

        target: Hypr
    }

    Connections {
        function onEnabledChanged(): void {
            root.applyBlurRule();
        }

        function onBaseChanged(): void {
            root.applyBlurRule();
        }

        target: Colours.transparency
    }

    Variants {
        model: Screens.screens

        LazyLoader {
            id: loader

            required property ShellScreen modelData

            active: BtAgent.active && !root.suppressed && modelData === root.targetScreen

            StyledWindow {
                id: win

                screen: loader.modelData
                name: "bluetooth-pairing"
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                Item {
                    id: overlay

                    readonly property string requestType: BtAgent.requestType
                    readonly property bool needsInput: requestType === "passkey" || requestType === "pin"
                    // The prompt takes the keyboard while someone may be typing or clicking. Ignore accepting
                    // for a moment, so an Enter meant for another window cannot pair an unknown device
                    readonly property bool armed: !armTimer.running
                    readonly property string requestKey: `${BtAgent.devicePath} ${requestType} ${BtAgent.passkey}`

                    function accept(): void {
                        if (armed && (requestType === "confirmation" || requestType === "authorization"))
                            BtAgent.confirm();
                    }

                    onRequestKeyChanged: armTimer.restart()

                    Timer {
                        id: armTimer

                        interval: 1000
                        running: true
                    }

                    anchors.fill: parent
                    focus: true
                    opacity: 0

                    function grabFocus(): void {
                        if (needsInput && inputLoader.item)
                            inputLoader.item.forceActiveFocus();
                        else
                            forceActiveFocus();
                    }

                    Component.onCompleted: {
                        opacity = 1;
                        Qt.callLater(grabFocus);
                    }

                    // Later, because the input field is created or removed by the same change
                    onRequestTypeChanged: Qt.callLater(grabFocus)

                    Keys.onReturnPressed: accept()
                    Keys.onEnterPressed: accept()

                    Keys.onEscapePressed: {
                        if (requestType === "display")
                            BtAgent.resetState();
                        else
                            BtAgent.reject();
                    }

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    // Dim backdrop
                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(0, 0, 0, 0.32)
                    }

                    // Swallow clicks outside the card
                    MouseArea {
                        anchors.fill: parent
                    }

                    StyledRect {
                        id: card

                        anchors.centerIn: parent
                        implicitWidth: Math.min(Math.max(400, cardContent.implicitWidth + Tokens.padding.extraLarge * 2), overlay.width - Tokens.padding.extraLarge * 2)
                        implicitHeight: cardContent.implicitHeight + Tokens.padding.extraLarge * 2
                        radius: Tokens.rounding.extraLarge
                        color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, Colours.transparency.enabled ? 0.78 : 1)
                        scale: overlay.opacity < 1 ? 0.92 : 1

                        GlassRim {
                            z: 10
                            radius: parent.radius
                            deepBevel: true
                        }

                        Behavior on scale {
                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }

                        ColumnLayout {
                            id: cardContent

                            anchors.fill: parent
                            anchors.margins: Tokens.padding.extraLarge
                            spacing: Tokens.spacing.medium

                            // Icon
                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: {
                                    switch (overlay.requestType) {
                                    case "confirmation":
                                    case "authorization":
                                        return "bluetooth_searching";
                                    case "passkey":
                                    case "pin":
                                        return "pin";
                                    case "display":
                                        return "bluetooth_connected";
                                    default:
                                        return "bluetooth";
                                    }
                                }
                                fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.8).build()
                                color: Colours.palette.m3primary
                            }

                            // Title
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: {
                                    switch (overlay.requestType) {
                                    case "confirmation":
                                        return Tr.tr("Confirm pairing");
                                    case "passkey":
                                        return Tr.tr("Enter passkey");
                                    case "pin":
                                        return Tr.tr("Enter PIN");
                                    case "display":
                                        return Tr.tr("Enter on device");
                                    case "authorization":
                                        return Tr.tr("Pairing request");
                                    default:
                                        return Tr.tr("Bluetooth pairing");
                                    }
                                }
                                font: Tokens.font.title.medium
                            }

                            // Device name
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.maximumWidth: parent.width
                                text: BtAgent.deviceName
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.body.medium
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                            }

                            // Passkey display (confirmation and display modes)
                            Loader {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.topMargin: Tokens.spacing.small
                                active: overlay.requestType === "confirmation" || overlay.requestType === "display"
                                visible: active

                                sourceComponent: ColumnLayout {
                                    spacing: Tokens.spacing.small

                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: overlay.requestType === "display" ? Tr.tr("Type this passkey on the device:") : Tr.tr("Confirm this passkey matches:")
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.body.small
                                        horizontalAlignment: Text.AlignHCenter
                                    }

                                    RowLayout {
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: Tokens.spacing.small

                                        Repeater {
                                            model: BtAgent.passkey.split("")

                                            delegate: StyledRect {
                                                required property string modelData
                                                required property int index

                                                implicitWidth: digitText.implicitWidth + Tokens.padding.medium * 2
                                                implicitHeight: digitText.implicitHeight + Tokens.padding.medium * 2
                                                radius: Tokens.rounding.medium
                                                color: {
                                                    if (overlay.requestType === "display" && index < BtAgent.entered)
                                                        return Colours.palette.m3primary;
                                                    return Colours.palette.m3surfaceContainerHighest;
                                                }

                                                Behavior on color {
                                                    CAnim {}
                                                }

                                                StyledText {
                                                    id: digitText

                                                    anchors.centerIn: parent
                                                    text: modelData
                                                    font: Tokens.font.title.builders.large.weight(Font.Bold).build()
                                                    color: {
                                                        if (overlay.requestType === "display" && index < BtAgent.entered)
                                                            return Colours.palette.m3onPrimary;
                                                        return Colours.palette.m3onSurface;
                                                    }

                                                    Behavior on color {
                                                        CAnim {}
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Input field (passkey and pin modes)
                            Loader {
                                id: inputLoader

                                Layout.fillWidth: true
                                Layout.topMargin: Tokens.spacing.small
                                active: overlay.needsInput
                                visible: active

                                sourceComponent: FocusScope {
                                    id: inputScope

                                    property string inputBuffer: ""

                                    implicitHeight: Math.max(48, inputDisplay.implicitHeight + Tokens.padding.medium * 2)
                                    focus: true
                                    activeFocusOnTab: true

                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Escape) {
                                            BtAgent.reject();
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
                                            if (inputBuffer.length > 0) {
                                                if (overlay.requestType === "passkey")
                                                    BtAgent.sendPasskey(inputBuffer);
                                                else
                                                    BtAgent.sendPin(inputBuffer);
                                            }
                                            event.accepted = true;
                                        } else if (event.key === Qt.Key_Backspace) {
                                            if (event.modifiers & Qt.ControlModifier)
                                                inputBuffer = "";
                                            else
                                                inputBuffer = inputBuffer.slice(0, -1);
                                            event.accepted = true;
                                        } else if (event.text && event.text.length > 0) {
                                            if (event.key === Qt.Key_Tab) {
                                                event.accepted = false;
                                                return;
                                            }
                                            if (overlay.requestType === "passkey") {
                                                if (/^\d$/.test(event.text) && inputBuffer.length < 6)
                                                    inputBuffer += event.text;
                                            } else if (inputBuffer.length < 16) {
                                                inputBuffer += event.text;
                                            }
                                            event.accepted = true;
                                        }
                                    }

                                    StyledRect {
                                        anchors.fill: parent
                                        radius: Tokens.rounding.large
                                        color: inputScope.activeFocus ? Qt.lighter(Colours.tPalette.m3surfaceContainer, 1.05) : Colours.tPalette.m3surfaceContainer
                                        border.width: inputScope.activeFocus ? 2 : 1
                                        border.color: inputScope.activeFocus ? Colours.palette.m3primary : Colours.palette.m3outline

                                        Behavior on border.color {
                                            CAnim {}
                                        }

                                        Behavior on color {
                                            CAnim {}
                                        }
                                    }

                                    StateLayer {
                                        hoverEnabled: false
                                        cursorShape: Qt.IBeamCursor
                                        radius: Tokens.rounding.large
                                        onClicked: inputScope.forceActiveFocus()
                                    }

                                    StyledText {
                                        id: inputDisplay

                                        anchors.centerIn: parent
                                        text: {
                                            if (inputScope.inputBuffer.length === 0)
                                                return overlay.requestType === "passkey" ? Tr.tr("Passkey") : Tr.tr("PIN");
                                            return inputScope.inputBuffer.split("").join(" ");
                                        }
                                        color: inputScope.inputBuffer.length === 0 ? Colours.palette.m3outline : Colours.palette.m3onSurface
                                        font: Tokens.font.mono.builders.medium.weight(Font.Medium).build()
                                    }
                                }
                            }

                            // Description for authorization
                            Loader {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.maximumWidth: parent.width
                                active: overlay.requestType === "authorization"
                                visible: active

                                sourceComponent: StyledText {
                                    text: Tr.tr("This device wants to pair with your computer. Allow?")
                                    color: Colours.palette.m3outline
                                    font: Tokens.font.body.small
                                    wrapMode: Text.WordWrap
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }

                            // Countdown bar + label for timed requests
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: Tokens.spacing.small
                                visible: BtAgent.hasTimeout
                                spacing: Tokens.spacing.extraSmall

                                StyledProgressBar {
                                    Layout.fillWidth: true
                                    implicitHeight: 4
                                    value: BtAgent.timeoutSeconds > 0 ? BtAgent.remainingSeconds / BtAgent.timeoutSeconds : 0
                                    fgColour: BtAgent.remainingSeconds <= 5 ? Colours.palette.m3error : Colours.palette.m3primary
                                    bgColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 1)
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Tr.tr("Expires in %1 s").arg(BtAgent.remainingSeconds)
                                    color: BtAgent.remainingSeconds <= 5 ? Colours.palette.m3error : Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                }
                            }

                            // Action buttons
                            RowLayout {
                                Layout.topMargin: Tokens.spacing.small
                                Layout.fillWidth: true
                                spacing: Tokens.spacing.medium

                                TextButton {
                                    visible: overlay.requestType !== "display"
                                    Layout.fillWidth: true
                                    Layout.minimumHeight: Tokens.font.body.medium.pointSize + Tokens.padding.medium * 2
                                    type: TextButton.Tonal
                                    text: Tr.tr("Reject")

                                    onClicked: BtAgent.reject()
                                }

                                TextButton {
                                    Layout.fillWidth: true
                                    Layout.minimumHeight: Tokens.font.body.medium.pointSize + Tokens.padding.medium * 2
                                    type: TextButton.Filled
                                    text: {
                                        switch (overlay.requestType) {
                                        case "confirmation":
                                        case "authorization":
                                            return Tr.tr("Accept");
                                        case "passkey":
                                        case "pin":
                                            return Tr.tr("Submit");
                                        case "display":
                                            return Tr.tr("Close");
                                        default:
                                            return Tr.tr("OK");
                                        }
                                    }
                                    disabled: overlay.needsInput ? !(inputLoader.item?.inputBuffer?.length > 0) : !overlay.armed && overlay.requestType !== "display"

                                    onClicked: {
                                        switch (overlay.requestType) {
                                        case "confirmation":
                                        case "authorization":
                                            overlay.accept();
                                            break;
                                        case "passkey":
                                            if (inputLoader.item)
                                                BtAgent.sendPasskey(inputLoader.item.inputBuffer);
                                            break;
                                        case "pin":
                                            if (inputLoader.item)
                                                BtAgent.sendPin(inputLoader.item.inputBuffer);
                                            break;
                                        case "display":
                                            BtAgent.resetState();
                                            break;
                                        }
                                    }
                                }
                            }

                            // Keyboard hint
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: {
                                    switch (overlay.requestType) {
                                    case "confirmation":
                                    case "authorization":
                                        return Tr.tr("Enter to accept · Esc to reject");
                                    case "passkey":
                                    case "pin":
                                        return Tr.tr("Enter to submit · Esc to cancel");
                                    case "display":
                                        return Tr.tr("Esc to close");
                                    default:
                                        return "";
                                    }
                                }
                                color: Colours.palette.m3outline
                                font: Tokens.font.label.small
                            }
                        }
                    }
                }
            }
        }
    }
}
