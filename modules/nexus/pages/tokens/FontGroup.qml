pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

/** The three sizes of one kind of text. */
ColumnLayout {
    id: root

    required property string title
    required property var style
    property alias first: header.first

    Layout.fillWidth: true
    spacing: TokenConfig.appearance.spacing.extraSmall / 2

    SectionHeader {
        id: header

        text: root.title
    }

    Repeater {
        model: [
            { label: Tr.tr("Small"), option: root.style.small },
            { label: Tr.tr("Medium"), option: root.style.medium },
            { label: Tr.tr("Large"), option: root.style.large }
        ]

        StepperRow {
            required property var modelData
            required property int index

            Layout.fillWidth: true
            first: index === 0
            last: index === 2
            label: modelData.label
            value: modelData.option.size
            from: 8
            to: 72
            stepSize: 1
            showReset: true
            onMoved: v => modelData.option.size = v
            onReset: modelData.option.resetOption("size")
        }
    }
}
