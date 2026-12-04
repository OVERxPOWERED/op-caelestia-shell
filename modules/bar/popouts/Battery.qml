pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services
import qs.utils

Column {
    id: root

    readonly property var dev: UPower.displayDevice
    readonly property bool hasBattery: dev.isLaptopBattery
    readonly property real percentage: hasBattery ? Math.max(0, Math.min(1, dev.percentage)) : 0
    readonly property bool isFull: hasBattery && (dev.state === UPowerDeviceState.FullyCharged || (!UPower.onBattery && Math.round(percentage * 100) >= 100))
    readonly property bool isPlugged: hasBattery && ([UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(dev.state) || !UPower.onBattery)
    readonly property bool isLow: hasBattery && UPower.onBattery && percentage <= 0.2
    readonly property color fillColour: isLow ? Colours.palette.m3error : Colours.palette.m3primary
    readonly property color fillFgColour: isLow ? Colours.palette.m3onError : Colours.palette.m3onPrimary
    readonly property string statusText: {
        if (!hasBattery)
            return Tr.tr("No battery");
        if (isFull)
            return Tr.trCtx("Full", "battery state");
        if (isPlugged)
            return Tr.trCtx("Charging", "battery state");
        return Tr.trCtx("On battery", "battery state");
    }
    readonly property string etaText: {
        if (!hasBattery)
            return powerProfileToString(PowerProfiles.profile);

        if (UPower.onBattery) {
            const time = formatDuration(dev.timeToEmpty);
            return time ? Tr.trCtx("%1 left", "battery time remaining").arg(time) : Tr.tr("Calculating...");
        }

        if (dev.timeToFull > 0) {
            const time = formatDuration(dev.timeToFull);
            if (time)
                return Tr.trCtx("%1 to full", "battery time until charged").arg(time);
        }
        if (isFull)
            return "";
        return Tr.tr("Calculating...");
    }

    property real animPerc: percentage

    function formatDuration(s: int): string {
        if (s <= 0)
            return "";
        const day = Math.floor(s / 86400);
        const hr = Math.floor(s / 3600) % 24;
        const min = Math.floor(s / 60) % 60;

        if (day > 0)
            return hr > 0 ? Tr.trCtx("%1d %2h", "battery time duration").arg(day).arg(hr) : Tr.trCtx("%1d", "battery time duration").arg(day);
        if (hr > 0)
            return min > 0 ? Tr.trCtx("%1h %2m", "battery time duration").arg(hr).arg(min) : Tr.trCtx("%1h", "battery time duration").arg(hr);
        if (min > 0)
            return Tr.trCtx("%1m", "battery time duration").arg(min);
        return Tr.trCtx("<1m", "battery time duration");
    }

    function powerProfileToString(p: int): string {
        switch (p) {
        case PowerProfile.Balanced:
            return Tr.trCtx("Balanced", "power profile");
        case PowerProfile.Performance:
            return Tr.trCtx("Performance", "power profile");
        case PowerProfile.PowerSaver:
            return Tr.trCtx("Power saver", "power profile");
        default:
            return Tr.trCtx("Unknown", "power profile");
        }
    }

    function perfDegradationToString(p: int): string {
        switch (p) {
        case PerformanceDegradationReason.HighTemperature:
            return Tr.tr("The device is too hot");
        case PerformanceDegradationReason.LapDetected:
            return Tr.tr("The device is on a lap");
        default:
            return Tr.tr("Unknown reason");
        }
    }

    spacing: Tokens.spacing.medium
    width: Math.max(Tokens.sizes.bar.batteryWidth, 268)

    Behavior on animPerc {
        Anim {}
    }

    StyledRect {
        id: batteryCard

        readonly property real cardRadius: Tokens.rounding.largeIncreased

        width: parent.width
        implicitHeight: cardLayout.implicitHeight + Tokens.padding.large * 2
        radius: cardRadius
        color: Colours.tPalette.m3surfaceContainer
        antialiasing: true

        GlassRim {
            z: 1
            radius: batteryCard.cardRadius
        }

        CardContents {
            id: cardLayout

            z: 2
            anchors.fill: parent
            anchors.margins: Tokens.padding.large

            accentColour: root.isLow ? Colours.palette.m3error : Colours.palette.m3primary
            textColour: Colours.palette.m3onSurface
            subTextColour: Colours.palette.m3onSurfaceVariant
        }

        StyledRect {
            id: fillRect

            readonly property real fillWidth: parent.width * root.animPerc
            readonly property real rightEdgeGap: Math.max(0, parent.width - fillWidth)
            readonly property real rightRadius: Math.max(Tokens.rounding.extraSmall, Math.min(batteryCard.cardRadius, batteryCard.cardRadius - rightEdgeGap))

            z: 3
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: fillWidth
            visible: fillWidth > 0.5
            antialiasing: true

            color: root.fillColour
            topLeftRadius: batteryCard.cardRadius
            bottomLeftRadius: batteryCard.cardRadius
            topRightRadius: rightRadius
            bottomRightRadius: rightRadius
            clip: true

            Behavior on color {
                CAnim {}
            }

            CardContents {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: cardLayout.anchors.margins
                width: cardLayout.width

                accentColour: root.fillFgColour
                textColour: root.fillFgColour
                subTextColour: Qt.alpha(root.fillFgColour, 0.82)
            }
        }
    }

    Loader {
        asynchronous: true
        width: parent.width

        active: PowerProfiles.degradationReason !== PerformanceDegradationReason.None
        visible: active

        height: active ? ((item as Item)?.implicitHeight ?? 0) : 0

        sourceComponent: StyledRect {
            width: parent?.width ?? root.width
            implicitHeight: child.implicitHeight + Tokens.padding.large

            color: Colours.palette.m3error
            radius: Tokens.rounding.large

            Column {
                id: child

                anchors.centerIn: parent

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -font.pointSize / 10

                        text: "warning"
                        color: Colours.palette.m3onError
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        // TRANSLATORS: charger or thermal warning: the battery cannot draw full power
                        text: Tr.tr("Performance degraded")
                        color: Colours.palette.m3onError
                        font: Tokens.font.title.small
                    }

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -font.pointSize / 10

                        text: "warning"
                        color: Colours.palette.m3onError
                    }
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter

                    text: root.perfDegradationToString(PowerProfiles.degradationReason)
                    color: Colours.palette.m3onError
                }
            }
        }
    }

    StyledRect {
        id: profiles

        readonly property int inset: 4
        readonly property real slotWidth: (width - inset * 2) / 3

        property string current: {
            const p = PowerProfiles.profile;
            if (p === PowerProfile.PowerSaver)
                return saver.icon;
            if (p === PowerProfile.Performance)
                return perf.icon;
            return balance.icon;
        }

        width: parent.width
        implicitHeight: 46

        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.full
        antialiasing: true

        GlassRim {
            z: 10
            radius: parent.radius
        }

        StyledRect {
            id: indicator

            color: Colours.palette.m3primary
            radius: Tokens.rounding.full
            state: profiles.current

            states: [
                State {
                    name: saver.icon

                    Fill {
                        item: saver
                    }
                },
                State {
                    name: balance.icon

                    Fill {
                        item: balance
                    }
                },
                State {
                    name: perf.icon

                    Fill {
                        item: perf
                    }
                }
            ]

            transitions: Transition {
                AnchorAnim {}
            }
        }

        Profile {
            id: saver

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: profiles.inset
            width: profiles.slotWidth
            height: parent.height - profiles.inset * 2

            profile: PowerProfile.PowerSaver
            icon: "energy_savings_leaf"
        }

        Profile {
            id: balance

            anchors.centerIn: parent
            width: profiles.slotWidth
            height: parent.height - profiles.inset * 2

            profile: PowerProfile.Balanced
            icon: "balance"
        }

        Profile {
            id: perf

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: profiles.inset
            width: profiles.slotWidth
            height: parent.height - profiles.inset * 2

            profile: PowerProfile.Performance
            icon: "rocket_launch"
        }
    }

    component CardContents: ColumnLayout {
        id: contents

        required property color accentColour
        required property color textColour
        required property color subTextColour

        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                text: root.hasBattery ? Icons.getBatteryIcon(root.percentage, false) : "power"
                color: contents.accentColour
                fontStyle: Tokens.font.icon.medium
                fill: 1
            }

            StyledText {
                text: Tr.tr("Battery")
                color: contents.textColour
                font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: root.statusText
                color: contents.subTextColour
                font: Tokens.font.body.small
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 3
                elide: Text.ElideRight
                text: root.etaText
                color: contents.subTextColour
                font: Tokens.font.body.small
            }

            RowLayout {
                Layout.alignment: Qt.AlignBottom | Qt.AlignRight
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    visible: root.isPlugged
                    text: "bolt"
                    color: contents.accentColour
                    fontStyle: Tokens.font.icon.large
                    fill: 1
                }

                StyledText {
                    text: root.hasBattery ? `${Math.round(root.percentage * 100)}%` : "—"
                    color: contents.textColour
                    font: Tokens.font.headline.small
                }
            }
        }
    }

    component Fill: AnchorChanges {
        required property Item item

        target: indicator
        anchors.left: item.left
        anchors.right: item.right
        anchors.top: item.top
        anchors.bottom: item.bottom
    }

    component Profile: Item {
        required property string icon
        required property int profile

        StateLayer {
            radius: Tokens.rounding.full
            color: profiles.current === parent.icon ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
            onClicked: PowerProfiles.profile = parent.profile
        }

        MaterialIcon {
            id: icon

            anchors.centerIn: parent

            text: parent.icon
            fontStyle: Tokens.font.icon.large
            color: profiles.current === text ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
            fill: profiles.current === text ? 1 : 0

            Behavior on fill {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }
    }
}
