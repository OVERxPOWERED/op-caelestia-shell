import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

/** One line in an AI pop-up: optional icon, label, and a quiet detail or tick on the right. */
Item {
    id: root

    property string icon
    property string label
    property string detail
    property bool selected
    property bool danger
    property bool available: true
    property int elideMode: Text.ElideRight
    property color ink: danger ? Colours.palette.m3error : selected ? Colours.palette.m3primary : Colours.palette.m3onSurface

    readonly property alias hovered: state.containsMouse
    default property alias trailing: extra.data

    signal clicked

    Layout.fillWidth: true
    implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: Math.round(name.implicitHeight + Tokens.padding.medium * 1.7)
    opacity: available ? 1 : 0.4

    StateLayer {
        id: state

        radius: 11
        color: root.ink
        disabled: !root.available
        stateOpacity: containsMouse ? 0.13 : 0
        onClicked: root.clicked()
    }

    RowLayout {
        id: row

        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        MaterialIcon {
            visible: root.icon.length > 0
            text: root.icon
            fontStyle: Tokens.font.icon.medium
            color: root.danger || root.selected ? root.ink : Colours.palette.m3onSurfaceVariant
            fill: root.selected ? 1 : 0
        }

        StyledText {
            id: name

            Layout.fillWidth: true
            text: root.label
            font: root.selected ? Tokens.font.body.builders.small.weight(Font.DemiBold).build() : Tokens.font.body.small
            color: root.ink
            elide: root.elideMode
        }

        StyledText {
            visible: text.length > 0
            text: root.detail
            font: Tokens.font.label.small
            color: Colours.palette.m3onSurfaceVariant
        }

        Row {
            id: extra

            visible: children.length > 0
        }
    }
}
