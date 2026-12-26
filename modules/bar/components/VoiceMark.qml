pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

/**
 * Voice typing in the bar: a microphone that swells with the voice, above a small level meter. It moves
 * with `Activities.step`, since smooth movement would redraw the whole panel at the full frame rate.
 */
Column {
    id: root

    property real size
    readonly property bool live: VoiceTyping.isListening
    readonly property int step: Activities.step
    property real loudness
    property list<real> levels: [0, 0, 0, 0]

    onStepChanged: {
        const show = live && VoiceTyping.liveWaveform;
        // Falls slower than it rises, like the needle of a meter
        levels = levels.map((old, i) => Math.max(show ? Math.min(1, VoiceTyping.barLevels[i] * 1.4) : 0, old * 0.7));
        loudness = Math.max(live ? VoiceTyping.audioLevel : 0, loudness * 0.7);
    }

    spacing: Tokens.spacing.extraSmall

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        implicitWidth: root.size
        implicitHeight: root.size

        MaterialShape {
            anchors.centerIn: parent
            implicitSize: root.size
            shape: root.live ? MaterialShape.Cookie9Sided : MaterialShape.Circle
            color: Colours.palette.m3primary
            opacity: root.live ? 1 : 0.6
            scale: 0.84 + Math.min(0.16, root.loudness * 0.3)

            animationEasing: Tokens.anim.expressiveDefaultSpatial
            animationDuration: Tokens.anim.durations.expressiveFastSpatial * Tokens.anim.durations.scale
        }

        CentredIcon {
            text: VoiceTyping.isPaused ? "mic_off" : "mic"
            fontStyle: Tokens.font.icon.medium
            color: Colours.palette.m3onPrimary
            fill: 1
        }

        CustomMouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: VoiceTyping.toggle()
        }
    }

    Column {
        id: meter

        // The four bands of the sound, mirrored around the middle
        readonly property list<int> bands: [3, 1, 0, 1, 2]
        readonly property list<real> share: [0.55, 0.8, 1, 0.8, 0.55]
        readonly property real thickness: Math.max(2, Math.round(root.size * 0.09))

        anchors.horizontalCenter: parent.horizontalCenter
        spacing: thickness
        bottomPadding: thickness

        Repeater {
            model: meter.bands.length

            StyledRect {
                required property int index
                readonly property real level: root.levels[meter.bands[index]]

                anchors.horizontalCenter: parent?.horizontalCenter
                implicitWidth: Math.round(meter.thickness + (root.size * 0.8 - meter.thickness) * level * meter.share[index])
                implicitHeight: meter.thickness
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary
                opacity: 0.45 + level * 0.55
            }
        }
    }
}
