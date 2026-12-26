pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

/** The activities in progress, above the lower group of the bar. */
StyledRect {
    id: root

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.full
    clip: true
    implicitWidth: Tokens.sizes.bar.innerWidth
    implicitHeight: rings.implicitHeight + rings.y * 2

    GlassRim {
        z: 10
        radius: root.radius
    }

    Column {
        id: rings

        readonly property real ringSize: root.implicitWidth * 0.76

        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round((root.implicitWidth - ringSize) / 2)
        spacing: Tokens.spacing.small

        Repeater {
            model: ScriptModel {
                values: Activities.keys
            }

            ActivityMark {
                anchors.horizontalCenter: rings.horizontalCenter
                size: rings.ringSize
            }
        }
    }

    Behavior on implicitHeight {
        Anim {
            type: Anim.FastSpatial
        }
    }
}
