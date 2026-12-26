pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.components.containers
import qs.services

// The picture of the old theme that ThemeSpread opens a hole in. Clicks go through it.
Variants {
    model: ThemeSpread.active ? Screens.screens : []

    StyledWindow {
        id: win

        required property ShellScreen modelData
        readonly property point center: Qt.point(ThemeSpread.origin.x - modelData.x, ThemeSpread.origin.y - modelData.y)
        // Far enough to clear the corner furthest from the cursor
        readonly property real reach: Math.hypot(Math.max(center.x, width - center.x), Math.max(center.y, height - center.y)) + 60

        screen: modelData
        name: "themespread"
        surfaceFormat.opaque: false
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        mask: Region {}

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        Item {
            anchors.fill: parent
            layer.enabled: ThemeSpread.stage === "spreading"
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                maskEnabled: true
                maskInverted: true
                maskThresholdMin: 0.5
                maskSpreadAtMin: 0.2
                maskSource: hole
            }

            ScreencopyView {
                anchors.fill: parent
                // Dropping the source when done frees the capture before the window closes
                captureSource: ThemeSpread.stage === "idle" ? null : win.modelData
                live: false
                paintCursor: false
                onHasContentChanged: {
                    if (hasContent)
                        ThemeSpread.screenCaptured(win.modelData.name);
                }
            }
        }

        ShaderEffectSource {
            id: hole

            anchors.fill: parent
            visible: false
            hideSource: true
            sourceItem: Item {
                width: win.width
                height: win.height

                Rectangle {
                    x: win.center.x - radius
                    y: win.center.y - radius
                    width: radius * 2
                    height: radius * 2
                    radius: edge.radius
                    antialiasing: true
                }
            }
        }

        // A bright edge in the new theme's colour
        Rectangle {
            id: edge

            x: win.center.x - radius
            y: win.center.y - radius
            width: radius * 2
            height: radius * 2
            visible: ThemeSpread.stage === "spreading"
            color: "transparent"
            border.width: 3
            border.color: Colours.palette.m3primary
            opacity: 1 - (radius / win.reach) ** 3
            antialiasing: true

            NumberAnimation on radius {
                running: ThemeSpread.stage === "spreading"
                from: 0
                to: win.reach
                duration: ThemeSpread.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.45, 0, 0.15, 1, 1, 1]
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: -14
                color: "transparent"
                radius: parent.radius + 14
                border.width: 14
                border.color: Qt.alpha(Colours.palette.m3primary, 0.22)
                antialiasing: true
            }
        }
    }
}
