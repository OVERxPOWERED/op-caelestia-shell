pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Caelestia.Config
import qs.components
import qs.services

/**
 * A shape that turns into the next one now and then, for what runs until it is stopped. It rests in
 * between, as every frame that moves redraws the whole panel.
 */
Item {
    id: root

    required property string icon
    required property color colour
    required property color inkColour
    property bool still

    readonly property list<int> shapes: [MaterialShape.Cookie9Sided, MaterialShape.Sunny, MaterialShape.Clover4Leaf, MaterialShape.Cookie6Sided, MaterialShape.SoftBurst, MaterialShape.Cookie4Sided]
    property int turn

    Timer {
        interval: 8000
        running: !root.still
        repeat: true
        onTriggered: root.turn++
    }

    MaterialShape {
        anchors.centerIn: parent
        implicitSize: root.width
        shape: root.still ? MaterialShape.Circle : root.shapes[root.turn % root.shapes.length]
        color: root.colour
        opacity: root.still ? 0.6 : 1
        rotation: root.turn * 60

        animationEasing: Tokens.anim.expressiveDefaultSpatial
        animationDuration: Tokens.anim.durations.expressiveDefaultSpatial * Tokens.anim.durations.scale

        Behavior on rotation {
            Anim {}
        }

        Behavior on color {
            CAnim {}
        }
    }

    CentredIcon {
        text: root.icon
        fontStyle: Tokens.font.icon.medium
        color: root.inkColour
        fill: 1
    }
}
