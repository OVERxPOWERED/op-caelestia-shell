pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.effects

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property real maxWidth
    required property real maxHeight

    readonly property bool shouldBeActive: screenState.overview
    readonly property real actualWidth: content.implicitWidth + Tokens.padding.large * 2
    property real offsetScale: shouldBeActive ? 0 : 1

    visible: offsetScale < 1
    clip: offsetScale > 0.01
    implicitWidth: actualWidth * (1 - offsetScale)
    implicitHeight: content.implicitHeight + Tokens.padding.large * 2
    opacity: 1 - offsetScale

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            OverviewState.reset();
    }

    Behavior on offsetScale {
        Anim {}
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large
        anchors.leftMargin: Tokens.padding.large + (-root.actualWidth - 5) * root.offsetScale

        active: root.shouldBeActive || root.visible

        sourceComponent: OverviewContent {
            screen: root.screen
            maxAvailableWidth: Math.max(280, root.maxWidth - Tokens.padding.large * 2)
            maxAvailableHeight: Math.max(240, root.maxHeight - Tokens.padding.large * 2)
            onCloseRequested: root.screenState.overview = false
        }
    }

    BlurWave {
        target: content
        active: root.shouldBeActive
        direction: "leftToRight"
        waveHeight: 0.45
        blurLayers: 4
        duration: 600
        easingType: Easing.OutQuad
        blurStrength: 1.0
        blurMax: 32
        cornerRadius: Tokens.rounding.large
    }
}
