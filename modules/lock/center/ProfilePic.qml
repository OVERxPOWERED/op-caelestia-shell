pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.components.images
import qs.services
import qs.utils

Item {
    id: root

    required property int centerWidth
    property var lockObj: null
    property bool editorMode: false
    readonly property color bgColour: Colours.tPalette.m3surfaceContainerHighest

    readonly property var shapeEnumMap: ({
        ClamShell: MaterialShape.ClamShell,
        Circle: MaterialShape.Circle,
        Cookie4Sided: MaterialShape.Cookie4Sided,
        Cookie6Sided: MaterialShape.Cookie6Sided,
        Cookie9Sided: MaterialShape.Cookie9Sided,
        Cookie12Sided: MaterialShape.Cookie12Sided,
        Sunny: MaterialShape.Sunny,
        VerySunny: MaterialShape.VerySunny,
        SoftBurst: MaterialShape.SoftBurst,
        Pentagon: MaterialShape.Pentagon,
        Gem: MaterialShape.Gem,
        Arch: MaterialShape.Arch,
        Slanted: MaterialShape.Slanted,
        Diamond: MaterialShape.Diamond,
        Clover4Leaf: MaterialShape.Clover4Leaf,
        Ghostish: MaterialShape.Ghostish
    })

    property string randomShapeName: "ClamShell"

    function pickRandomShape(): void {
        const keys = Object.keys(shapeEnumMap);
        if (keys.length <= 1)
            return;
        let next = keys[Math.floor(Math.random() * keys.length)];
        if (next === randomShapeName)
            next = keys[(keys.indexOf(next) + 1) % keys.length];
        randomShapeName = next;
    }

    readonly property int resolvedShape: {
        const name = (Config.lock.randomProfileShape && !editorMode)
            ? randomShapeName
            : (Config.lock.profileShape || "ClamShell");
        return shapeEnumMap[name] ?? MaterialShape.ClamShell;
    }

    Component.onCompleted: {
        if (Config.lock.randomProfileShape && !editorMode)
            pickRandomShape();
    }

    Connections {
        target: root.lockObj?.lock ?? null

        function onLockedChanged(): void {
            if (root.lockObj?.lock?.locked && Config.lock.randomProfileShape && !root.editorMode)
                root.pickRandomShape();
        }
    }

    readonly property int boxSize: root.resolvedShape === MaterialShape.ClamShell
        ? Math.round(centerWidth * 0.7)
        : Math.round(centerWidth * 0.54)

    implicitWidth: boxSize
    implicitHeight: {
        shape.shape;
        shape.morphProgress;
        shape.height;
        const b = shape.pathBounds();
        return b.height > 0 ? Math.ceil(b.height) : boxSize;
    }

    MaterialShape {
        id: shape

        anchors.centerIn: parent
        anchors.verticalCenterOffset: {
            shape.shape;
            shape.morphProgress;
            shape.height;
            const b = shape.pathBounds();
            return b.height > 0 ? Math.round(shape.height / 2 - (b.y + b.height / 2)) : 0;
        }
        implicitSize: root.boxSize

        shape: root.resolvedShape
        color: Qt.alpha(root.bgColour, 1)
        opacity: root.bgColour.a
        layer.enabled: true
    }

    MaterialIcon {
        anchors.centerIn: parent

        text: "person"
        color: Colours.palette.m3onSurfaceVariant
        fontStyle: Tokens.font.icon.size(root.centerWidth / 4).build()
        visible: pfp.status !== Image.Ready
    }

    CachingImage {
        id: pfp

        anchors.fill: shape
        path: `${Paths.home}/.face`

        layer.enabled: true
        layer.effect: Mask {
            maskSource: shape
        }
    }
}
