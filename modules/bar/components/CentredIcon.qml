import QtQuick
import qs.components

/**
 * An icon in the exact middle of its parent. Icons are drawn centred in a square that stands on the
 * baseline, while the text around it is taller at the top, which shows inside a small ring.
 */
MaterialIcon {
    id: root

    anchors.centerIn: parent
    anchors.alignWhenCentered: false
    anchors.verticalCenterOffset: height / 2 - baselineOffset + info.pixelSize / 2
    // Native rendering only draws on whole pixels
    renderType: Text.CurveRendering

    FontInfo {
        id: info

        font: root.font
    }
}
