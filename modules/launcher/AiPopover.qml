import QtQuick
import QtQuick.Effects
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

/**
 * Pop-up for the AI view that looks like components/controls/Menu.qml. The compositor only blurs what
 * is behind the whole launcher, so the chat under a pop-up is blurred here, and AiChatView cuts the
 * sharp chat out from under it (see AiMenus.holes). Without that cut, sharp text shows through the glass.
 */
Item {
    id: root

    required property Item backdrop
    property bool open
    property bool up
    property bool alignRight
    property real radius: Tokens.rounding.large
    // Unfolds from the button it belongs to
    property real unfold: open ? 1 : 0.1

    readonly property int bleed: 64

    default property alias content: body.data

    visible: open || opacity > 0
    enabled: open
    opacity: open ? 1 : 0

    transform: Scale {
        yScale: root.unfold
        origin.y: root.up ? root.height : 0
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on unfold {
        Anim {}
    }

    Elevation {
        anchors.fill: parent
        radius: root.radius
        level: 3
    }

    StyledClippingRect {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"

        ShaderEffectSource {
            id: grab

            x: -root.bleed
            y: -root.bleed
            width: root.width + root.bleed * 2
            height: root.height + root.bleed * 2
            visible: false
            live: root.visible
            sourceItem: root.visible && !GameMode.enabled && Colours.transparency.enabled ? root.backdrop : null
            sourceRect: Qt.rect(root.x - root.bleed, root.y - root.bleed, width, height)
        }

        MultiEffect {
            x: grab.x
            y: grab.y
            width: grab.width
            height: grab.height
            visible: !GameMode.enabled && Colours.transparency.enabled
            source: grab
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
        }

        Rectangle {
            anchors.fill: parent
            color: GameMode.enabled ? Colours.palette.m3surfaceContainer : Colours.tPalette.m3surfaceContainer
        }

        Item {
            id: body

            anchors.fill: parent
        }
    }

    GlassRim {
        radius: root.radius
        deepBevel: true
    }

    // Clicks between rows must not fall through to the click-away area
    MouseArea {
        z: -1
        anchors.fill: parent
        onWheel: event => event.accepted = true
    }

    Behavior on height {
        enabled: root.open

        Anim {
            type: Anim.FastSpatial
        }
    }
}
