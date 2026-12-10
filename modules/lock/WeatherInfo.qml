import "weather"
import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services

StyledRect {
    id: root

    required property int rootHeight
    property Item blurSource: null
    property real absX: 0
    property real absY: 0
    property bool compact: false
    property bool borderless: false
    readonly property bool showForecast: !compact && rootHeight >= Tokens.sizes.lock.showForecastHeight
    readonly property var today: Weather.forecast.length > 0 ? Weather.forecast[0] : null

    implicitHeight: {
        if (compact)
            return compactLayout.implicitHeight + Tokens.padding.large * 2;
        const base = brief.implicitHeight + brief.anchors.topMargin;
        if (showForecast)
            return base + Tokens.spacing.largeIncreased + forecast.implicitHeight + forecast.anchors.margins;
        return base + Tokens.padding.large;
    }
    radius: Config.lock.useLegacyLayout ? Tokens.rounding.extraExtraLarge : Tokens.rounding.extraLarge
    color: Config.lock.useLegacyLayout ? Colours.tPalette.m3surfaceContainer : "transparent"
    antialiasing: true

    GlassBackdrop {
        visible: !Config.lock.useLegacyLayout && !root.borderless && root.blurSource !== null
        blurSource: root.blurSource
        absX: root.absX
        absY: root.absY
        radius: root.radius
    }

    GlassRim {
        z: 10
        visible: !root.borderless
        radius: root.radius
        deepBevel: Config.lock.useLegacyLayout
    }

    Timer {
        running: true
        triggeredOnStart: true
        repeat: true
        interval: 900000 // 15 minutes
        onTriggered: Weather.reload()
    }

    // Modern Material 3 Expressive weather layout
    ColumnLayout {
        id: compactLayout

        visible: root.compact
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: heroRow.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.large
            color: Qt.alpha(Colours.palette.m3secondaryContainer, root.borderless ? 0.45 : 0.72)

            RowLayout {
                id: heroRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        animate: true
                        text: Weather.temp
                        color: Colours.palette.m3onSecondaryContainer
                        font: Tokens.font.headline.builders.large.scale(1.05).weight(Font.DemiBold).width(85).build()
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            animate: true
                            text: Weather.description
                            color: Colours.palette.m3onSecondaryContainer
                            font: Tokens.font.title.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: Weather.city.length > 0
                            text: `• ${Weather.city}`
                            color: Qt.alpha(Colours.palette.m3onSecondaryContainer, 0.75)
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }
                    }
                }

                MaterialShape {
                    Layout.alignment: Qt.AlignVCenter
                    implicitSize: 48
                    shape: Weather.icon.includes("sun") || Weather.icon.includes("clear") ? MaterialShape.Sunny : MaterialShape.Cookie9Sided
                    color: Colours.palette.m3secondary

                    MaterialIcon {
                        anchors.centerIn: parent
                        animate: true
                        text: Weather.icon
                        color: Colours.palette.m3onSecondary
                        fontStyle: Tokens.font.icon.builders.large.scale(1.15).build()
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Repeater {
                model: [
                    {
                        icon: "thermostat",
                        label: Tr.tr("Feels"),
                        value: Weather.feelsLike,
                        accent: Colours.palette.m3primary
                    },
                    {
                        icon: "swap_vert",
                        label: Tr.tr("Hi / Lo"),
                        value: `${Weather.formatTemp(root.today?.maxTempC, true)} / ${Weather.formatTemp(root.today?.minTempC, true)}`,
                        accent: Colours.palette.m3tertiary
                    },
                    {
                        icon: "water_drop",
                        label: Tr.tr("Humid"),
                        value: `${Weather.humidity}%`,
                        accent: Colours.palette.m3secondary
                    }
                ]

                StyledRect {
                    id: chip

                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: chipCol.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.medium
                    color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, root.borderless ? 0.35 : 0.56)

                    ColumnLayout {
                        id: chipCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.padding.small
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            MaterialIcon {
                                Layout.alignment: Qt.AlignVCenter
                                text: chip.modelData.icon
                                color: chip.modelData.accent
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: chip.modelData.label
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.small
                                elide: Text.ElideRight
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            animate: true
                            text: chip.modelData.value
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.label.large
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // Legacy layout
    BriefInfo {
        id: brief

        visible: !root.compact
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Tokens.padding.large

        rootHeight: root.rootHeight
    }

    Loader {
        id: forecast

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large

        active: root.showForecast
        asynchronous: true

        sourceComponent: Forecast {}
    }
}
