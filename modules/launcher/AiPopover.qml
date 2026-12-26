import QtQuick
import QtQuick.Effects
import qs.components
import qs.components.effects
import qs.services

/**
 * Frosted pop-up for the AI view. The compositor only blurs what is behind the whole launcher,
 * so the chat under a pop-up is blurred here, and AiChatView cuts the sharp chat out from under
 * it (see AiMenus.holes). Without that cut, sharp text shows through the glass.
 */
Item {
    id: root

    required property Item backdrop
    property bool open
    property bool up
    property bool alignRight
    property real radius: 18
    property real reveal: open ? 1 : 0

    readonly property int bleed: 64

    default property alias content: body.data

    visible: reveal > 0.01
    enabled: open
    opacity: Math.min(1, reveal * 1.8)
    scale: 0.86 + 0.14 * reveal
    transformOrigin: up ? (alignRight ? Item.BottomRight : Item.BottomLeft) : (alignRight ? Item.TopRight : Item.TopLeft)

    RectangularShadow {
        anchors.fill: parent
        radius: root.radius
        blur: 34
        offset.y: 10
        color: Qt.alpha(Colours.palette.m3shadow, 0.45)
        visible: !GameMode.enabled
    }

    StyledClippingRect {
        anchors.fill: parent
        radius: root.radius
        color: GameMode.enabled ? Colours.palette.m3surfaceContainerHigh : "transparent"

        ShaderEffectSource {
            id: grab

            x: -root.bleed
            y: -root.bleed
            width: root.width + root.bleed * 2
            height: root.height + root.bleed * 2
            visible: false
            live: root.visible
            sourceItem: root.visible && !GameMode.enabled ? root.backdrop : null
            sourceRect: Qt.rect(root.x - root.bleed, root.y - root.bleed, width, height)
        }

        MultiEffect {
            x: grab.x
            y: grab.y
            width: grab.width
            height: grab.height
            visible: !GameMode.enabled
            source: grab
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
            saturation: 0.5
            brightness: 0.05
        }

        // Keeps text readable when a bright message is underneath
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Colours.palette.m3surface, 0.25)
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.palette.m3onSurface, 0.17)
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha(Colours.palette.m3onSurface, 0.09)
                }
            }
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

    Behavior on reveal {
        Anim {
            type: root.open ? Anim.DefaultSpatial : Anim.FastEffects
        }
    }

    Behavior on height {
        enabled: root.open

        Anim {
            type: Anim.FastSpatial
        }
    }
}
