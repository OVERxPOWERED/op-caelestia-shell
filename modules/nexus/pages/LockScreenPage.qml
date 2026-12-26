pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "./lock"

PageBase {
    id: root

    property bool hasFprintd: true
    property bool hasHowdy: true
    readonly property Process toolCheck: Process {
        running: true
        command: ["sh", "-c", "command -v fprintd-list; command -v howdy"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.hasFprintd = text.includes("fprintd-list");
                root.hasHowdy = text.includes("howdy");
            }
        }
    }

    readonly property var defaultPositions: ({
        centerPosition: "center",
        weatherPosition: "top-left",
        resourcesPosition: "top-right",
        mediaPosition: "bottom-left",
        fetchPosition: "center-left",
        notifsPosition: "bottom-right"
    })
    readonly property var layoutKeys: ["centerLayout", "weatherLayout", "resourcesLayout", "mediaLayout", "fetchLayout", "notifsLayout", "heroLayout"]
    readonly property bool hasCustomGeometry: {
        for (const k of layoutKeys) {
            const obj = GlobalConfig.lock[k];
            if (obj && (obj.x >= 0 || obj.y >= 0 || Math.abs(obj.scale - 1.0) > 0.001))
                return true;
        }
        return false;
    }
    readonly property bool positionsAreDefault:
        !hasCustomGeometry
        && GlobalConfig.lock.centerPosition === defaultPositions.centerPosition
        && GlobalConfig.lock.weatherPosition === defaultPositions.weatherPosition
        && GlobalConfig.lock.resourcesPosition === defaultPositions.resourcesPosition
        && GlobalConfig.lock.mediaPosition === defaultPositions.mediaPosition
        && GlobalConfig.lock.fetchPosition === defaultPositions.fetchPosition
        && GlobalConfig.lock.notifsPosition === defaultPositions.notifsPosition

    function resetDefaultPositions(): void {
        for (const key of Object.keys(defaultPositions))
            GlobalConfig.lock[key] = defaultPositions[key];
        for (const lk of layoutKeys) {
            GlobalConfig.lock[lk].x = -1;
            GlobalConfig.lock[lk].y = -1;
            GlobalConfig.lock[lk].scale = 1.0;
        }
    }

    function assignPosition(targetKey: string, newPos: string): void {
        const keys = Object.keys(defaultPositions);
        const oldPos = GlobalConfig.lock[targetKey];
        if (oldPos === newPos)
            return;

        const colliding = keys.filter(k => k !== targetKey && GlobalConfig.lock[k] === newPos);
        GlobalConfig.lock[targetKey] = newPos;

        if (colliding.length === 0)
            return;

        const used = new Set(keys.map(k => GlobalConfig.lock[k]));
        const allSlots = posRepeater.positions.map(p => p.id);

        // Swap the primary occupant into the vacated slot when available
        let startIdx = 0;
        if (oldPos && !used.has(oldPos)) {
            GlobalConfig.lock[colliding[0]] = oldPos;
            used.add(oldPos);
            startIdx = 1;
        }

        // Resolve any pre-existing multi-way duplicates into free slots
        for (let i = startIdx; i < colliding.length; i++) {
            const key = colliding[i];
            const pref = defaultPositions[key];
            const free = (!used.has(pref) ? pref : null) ?? allSlots.find(s => !used.has(s));
            if (free) {
                GlobalConfig.lock[key] = free;
                used.add(free);
            }
        }
    }

    title: qsTr("Lock screen")

    ColumnLayout {
        anchors.horizontalCenter: parent?.horizontalCenter
        anchors.top: parent?.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Authentication
        SectionHeader {
            first: true
            text: qsTr("Authentication")
        }

        ToggleRow {
            first: true
            text: qsTr("Pattern unlock")
            subtext: qsTr("Unlock using a 3x3 touch or mouse pattern instead of password")
            checked: GlobalConfig.lock.enablePattern
            onToggled: GlobalConfig.lock.enablePattern = checked
        }

        ConnectedRect {
            id: patternRow

            property bool disabled: !GlobalConfig.lock.enablePattern

            Layout.fillWidth: true
            last: true
            implicitHeight: patternBtnLayout.implicitHeight + patternBtnLayout.anchors.margins * 2
            enabled: !disabled
            opacity: disabled ? 0.45 : 1.0

            RowLayout {
                id: patternBtnLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Record new pattern")
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Draw a new 3x3 unlock pattern")
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                IconTextButton {
                    icon: "edit"
                    text: qsTr("Set pattern")
                    type: IconTextButton.Tonal
                    disabled: patternRow.disabled
                    onClicked: patternModal.active = true
                }
            }
        }

        // Biometrics
        SectionHeader {
            text: qsTr("Biometrics")
        }

        ToggleRow {
            first: true
            text: qsTr("Fingerprint unlock")
            subtext: root.hasFprintd ? qsTr("Authenticate with fingerprint reader via fprintd") : qsTr("Does nothing yet: fprintd is not installed")
            checked: GlobalConfig.lock.enableFprint
            onToggled: GlobalConfig.lock.enableFprint = checked
        }

        StepperRow {
            label: qsTr("Max fingerprint attempts")
            subtext: qsTr("Attempts allowed before locking to password only")
            disabled: !GlobalConfig.lock.enableFprint
            value: GlobalConfig.lock.maxFprintTries
            from: 1
            to: 10
            stepSize: 1
            onMoved: v => GlobalConfig.lock.maxFprintTries = v
        }

        ToggleRow {
            text: qsTr("Face unlock (Howdy)")
            subtext: root.hasHowdy ? qsTr("Authenticate using infrared facial recognition") : qsTr("Does nothing yet: howdy is not installed")
            checked: GlobalConfig.lock.enableHowdy
            onToggled: GlobalConfig.lock.enableHowdy = checked
        }

        StepperRow {
            label: qsTr("Max face unlock attempts")
            subtext: qsTr("Attempts allowed before locking to password")
            disabled: !GlobalConfig.lock.enableHowdy
            value: GlobalConfig.lock.maxHowdyTries
            from: 1
            to: 5
            stepSize: 1
            onMoved: v => GlobalConfig.lock.maxHowdyTries = v
        }

        ToggleRow {
            last: true
            text: qsTr("Trigger face unlock on wake")
            subtext: qsTr("Immediately attempt facial scan when display wakes up")
            disabled: !GlobalConfig.lock.enableHowdy
            checked: GlobalConfig.lock.triggerHowdyOnWake
            onToggled: GlobalConfig.lock.triggerHowdyOnWake = checked
        }

        // Appearance
        SectionHeader {
            text: qsTr("Appearance")
        }

        ToggleRow {
            first: true
            text: qsTr("Legacy lock screen")
            subtext: qsTr("Use the original centered panel layout instead of independent frosted cards")
            checked: GlobalConfig.lock.useLegacyLayout
            onToggled: GlobalConfig.lock.useLegacyLayout = checked
        }

        SelectRow {
            id: designStyleRow

            label: qsTr("Design style")
            subtext: qsTr("Visual style and arrangement of lock screen components")
            disabled: GlobalConfig.lock.useLegacyLayout
            menuItems: designStyleItems.instances
            onSelected: item => GlobalConfig.lock.designStyle = item.value

            Binding {
                target: designStyleRow
                property: "active"
                value: designStyleItems.instances.find(i => i.value === GlobalConfig.lock.designStyle) ?? null
            }

            Variants {
                id: designStyleItems

                model: [
                    { id: "editorial", name: qsTr("Option 1 — Borderless editorial") },
                    { id: "hud", name: qsTr("Option 2 — Symmetric glass HUD") },
                    { id: "hero", name: qsTr("Option 3 — Split asymmetric hero") }
                ]

                MenuItem {
                    required property var modelData

                    text: modelData.name
                    value: modelData.id
                }
            }
        }

        StepperRow {
            label: qsTr("Background blur (%)")
            subtext: qsTr("Strength of the wallpaper or screen blur behind the lock screen")
            value: GlobalConfig.lock.backgroundBlur
            from: 0
            to: 100
            stepSize: 5
            onMoved: v => GlobalConfig.lock.backgroundBlur = v
        }

        ToggleRow {
            text: qsTr("Wallpaper background")
            subtext: qsTr("Display blurred desktop wallpaper behind lock screen")
            checked: GlobalConfig.lock.useWallpaper
            onToggled: GlobalConfig.lock.useWallpaper = checked
        }

        ToggleRow {
            text: qsTr("Show GIF")
            subtext: qsTr("Display animated GIF instead of system information")
            checked: GlobalConfig.lock.showGif
            onToggled: GlobalConfig.lock.showGif = checked
        }

        ToggleRow {
            last: true
            text: qsTr("Recolour logo")
            subtext: qsTr("Tint the lock screen logo with the theme accent color")
            checked: GlobalConfig.lock.recolourLogo
            onToggled: GlobalConfig.lock.recolourLogo = checked
        }

        // Components
        SectionHeader {
            text: qsTr("Components")
        }

        ToggleRow {
            first: true
            text: qsTr("Clock & date")
            subtext: qsTr("Show the clock and date in the center block")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showClock
            onToggled: GlobalConfig.lock.showClock = checked
        }

        ToggleRow {
            text: qsTr("Profile picture")
            subtext: qsTr("Show your user avatar in the center block")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showProfile
            onToggled: GlobalConfig.lock.showProfile = checked
        }

        ToggleRow {
            text: qsTr("Random profile shape")
            subtext: qsTr("Choose a random Material shape every time the lock screen opens (disables single shape selection)")
            disabled: GlobalConfig.lock.useLegacyLayout || !GlobalConfig.lock.showProfile
            checked: GlobalConfig.lock.randomProfileShape
            onToggled: GlobalConfig.lock.randomProfileShape = checked
        }

        SelectRow {
            id: profileShapeRow

            label: qsTr("Profile picture shape")
            subtext: GlobalConfig.lock.randomProfileShape
                ? qsTr("Disabled while random profile shape is enabled")
                : qsTr("Mask shape for your user avatar")
            disabled: GlobalConfig.lock.useLegacyLayout || !GlobalConfig.lock.showProfile || GlobalConfig.lock.randomProfileShape
            menuItems: profileShapeItems.instances
            onSelected: item => GlobalConfig.lock.profileShape = item.value

            Binding {
                target: profileShapeRow
                property: "active"
                value: profileShapeItems.instances.find(i => i.value === GlobalConfig.lock.profileShape) ?? null
            }

            Variants {
                id: profileShapeItems

                model: [
                    { id: "ClamShell", name: qsTr("Clam shell") },
                    { id: "Circle", name: qsTr("Circle") },
                    { id: "Cookie4Sided", name: qsTr("Cookie (4-sided)") },
                    { id: "Cookie6Sided", name: qsTr("Cookie (6-sided)") },
                    { id: "Cookie9Sided", name: qsTr("Cookie (9-sided)") },
                    { id: "Cookie12Sided", name: qsTr("Cookie (12-sided)") },
                    { id: "Sunny", name: qsTr("Sunny") },
                    { id: "VerySunny", name: qsTr("Burst") },
                    { id: "SoftBurst", name: qsTr("Soft burst") },
                    { id: "Pentagon", name: qsTr("Pentagon") },
                    { id: "Gem", name: qsTr("Gem") },
                    { id: "Arch", name: qsTr("Arch") },
                    { id: "Slanted", name: qsTr("Slanted") },
                    { id: "Diamond", name: qsTr("Diamond") },
                    { id: "Clover4Leaf", name: qsTr("Clover") },
                    { id: "Ghostish", name: qsTr("Ghostish") }
                ]

                MenuItem {
                    required property var modelData

                    text: modelData.name
                    value: modelData.id
                }
            }
        }

        ToggleRow {
            text: qsTr("Battery & power actions")
            subtext: qsTr("Show battery status and power menu button")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showActions
            onToggled: GlobalConfig.lock.showActions = checked
        }

        ToggleRow {
            text: qsTr("Weather card")
            subtext: qsTr("Show current weather and forecast card")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showWeather
            onToggled: GlobalConfig.lock.showWeather = checked
        }

        ToggleRow {
            text: qsTr("Resource card")
            subtext: qsTr("Show CPU, memory, and storage usage card")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showResources
            onToggled: GlobalConfig.lock.showResources = checked
        }

        ToggleRow {
            text: qsTr("Media card")
            subtext: qsTr("Show now playing media controls card")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showMedia
            onToggled: GlobalConfig.lock.showMedia = checked
        }

        ToggleRow {
            text: qsTr("GIF / Fetch card")
            subtext: qsTr("Show animated GIF or system fetch card")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showFetch
            onToggled: GlobalConfig.lock.showFetch = checked
        }

        ToggleRow {
            last: true
            text: qsTr("Notification card")
            subtext: qsTr("Show notifications card on the lock screen")
            disabled: GlobalConfig.lock.useLegacyLayout
            checked: GlobalConfig.lock.showNotifs
            onToggled: GlobalConfig.lock.showNotifs = checked
        }

        // Visual Layout Editor
        SectionHeader {
            text: qsTr("Visual layout editor")
        }

        ConnectedRect {
            id: editorRow

            property bool disabled: GlobalConfig.lock.useLegacyLayout

            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: editorBtnLayout.implicitHeight + editorBtnLayout.anchors.margins * 2
            enabled: !disabled
            opacity: disabled ? 0.45 : 1.0

            RowLayout {
                id: editorBtnLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Edit lock screen visually")
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("Drag, resize, hide, and snap widgets live on your wallpaper")
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                IconTextButton {
                    icon: "dashboard_customize"
                    text: qsTr("Open editor")
                    disabled: editorRow.disabled
                    onClicked: {
                        ShellState.lockEditorScreen = QsWindow.window?.screen ?? null;
                        ShellState.lockEditorOpen = true;
                    }
                }
            }
        }

        // Layout Positions
        SectionHeader {
            text: qsTr("Component positions")
        }

        Repeater {
            id: posRepeater

            readonly property var positions: [
                { id: "top-left", name: qsTr("Top left") },
                { id: "top-center", name: qsTr("Top center") },
                { id: "top-right", name: qsTr("Top right") },
                { id: "center-left", name: qsTr("Center left") },
                { id: "center", name: qsTr("Center") },
                { id: "center-right", name: qsTr("Center right") },
                { id: "bottom-left", name: qsTr("Bottom left") },
                { id: "bottom-center", name: qsTr("Bottom center") },
                { id: "bottom-right", name: qsTr("Bottom right") }
            ]

            model: [
                { key: "centerPosition", label: qsTr("Center block"), subtext: qsTr("Clock, profile, password input, and power actions"), enabled: true },
                { key: "weatherPosition", label: qsTr("Weather card"), subtext: qsTr("Screen position for the weather card"), enabled: GlobalConfig.lock.showWeather && GlobalConfig.lock.designStyle !== "hero" },
                { key: "resourcesPosition", label: qsTr("Resource card"), subtext: qsTr("Screen position for the system resources card"), enabled: GlobalConfig.lock.showResources },
                { key: "mediaPosition", label: qsTr("Media card"), subtext: qsTr("Screen position for the media player card"), enabled: GlobalConfig.lock.showMedia },
                { key: "fetchPosition", label: qsTr("GIF / Fetch card"), subtext: qsTr("Screen position for the independent GIF or fetch card"), enabled: GlobalConfig.lock.showFetch && !(GlobalConfig.lock.showGif && GlobalConfig.lock.fetchPlacement === "center") },
                { key: "notifsPosition", label: qsTr("Notification card"), subtext: qsTr("Screen position for the notifications card"), enabled: GlobalConfig.lock.showNotifs }
            ]

            function occupantFor(posId: string, excludeKey: string): var {
                for (const entry of model) {
                    if (entry.key !== excludeKey && GlobalConfig.lock[entry.key] === posId)
                        return { label: entry.label, swappable: true };
                }
                if (GlobalConfig.lock.designStyle === "hero" && (GlobalConfig.lock.showClock || GlobalConfig.lock.showWeather) && posId === "top-left")
                    return { label: qsTr("Hero header"), swappable: false };
                return null;
            }

            SelectRow {
                id: posRow

                required property var modelData
                required property int index

                first: index === 0
                last: false
                label: modelData.label
                subtext: modelData.subtext
                disabled: GlobalConfig.lock.useLegacyLayout || !modelData.enabled
                menuItems: posMenuItems.instances
                onSelected: item => root.assignPosition(posRow.modelData.key, item.value)

                Binding {
                    target: posRow
                    property: "active"
                    value: posMenuItems.instances.find(i => i.value === GlobalConfig.lock[posRow.modelData.key]) ?? null
                }

                Variants {
                    id: posMenuItems

                    model: posRepeater.positions

                    MenuItem {
                        required property var modelData
                        readonly property var occupant: posRepeater.occupantFor(modelData.id, posRow.modelData.key)

                        activeText: modelData.name
                        text: occupant ? qsTr("%1 • %2").arg(modelData.name).arg(occupant.label) : modelData.name
                        trailingIcon: occupant?.swappable ? "swap_horiz" : ""
                        value: modelData.id
                    }
                }
            }
        }

        SelectRow {
            id: fetchPlacementRow

            last: false
            label: qsTr("GIF / Fetch placement")
            subtext: qsTr("Edit the GIF or fetch card freely as an independent widget, or place the GIF behind the center block")
            disabled: GlobalConfig.lock.useLegacyLayout || !GlobalConfig.lock.showFetch
            menuItems: fetchPlacementItems.instances
            onSelected: item => GlobalConfig.lock.fetchPlacement = item.value

            Binding {
                target: fetchPlacementRow
                property: "active"
                value: fetchPlacementItems.instances.find(i => i.value === (GlobalConfig.lock.fetchPlacement === "center" ? "center" : "free")) ?? null
            }

            Variants {
                id: fetchPlacementItems

                model: [
                    { id: "free", name: qsTr("Independent widget") },
                    { id: "center", name: qsTr("Behind center block") }
                ]

                MenuItem {
                    required property var modelData

                    text: modelData.name
                    value: modelData.id
                }
            }
        }

        RowButton {
            last: true
            icon: "restart_alt"
            text: qsTr("Reset default positions")
            subtext: qsTr("Restore center, weather, resources, media, GIF/fetch, and notifications to default slots")
            disabled: GlobalConfig.lock.useLegacyLayout || root.positionsAreDefault
            onClicked: root.resetDefaultPositions()
        }

        // Modal popup for pattern recording
        Loader {
            id: patternModal

            active: false
            visible: active
            parent: root.flickable
            anchors.fill: parent
            z: 99

            sourceComponent: Item {
                anchors.fill: parent

                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(0, 0, 0, 0.65)

                    TapHandler {
                        onTapped: patternModal.active = false
                    }
                }

                StyledRect {
                    anchors.centerIn: parent
                    implicitWidth: dialogContent.implicitWidth + Tokens.padding.large * 2
                    implicitHeight: dialogContent.implicitHeight + Tokens.padding.large * 2
                    radius: Tokens.rounding.large
                    color: Colours.palette.m3surfaceContainer

                    PatternRecordDialog {
                        id: dialogContent

                        anchors.centerIn: parent
                        onFinished: success => patternModal.active = false
                    }
                }
            }
        }
    }
}
