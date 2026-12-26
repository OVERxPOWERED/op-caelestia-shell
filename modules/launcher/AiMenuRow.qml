import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

/** One line in an AI pop-up, with the look of a row in components/controls/Menu.qml. */
StyledRect {
    id: root

    property string icon
    property string label
    property string detail
    property bool selected
    property bool danger
    property bool available: true
    // Rows at the edge of the pop-up follow its rounder corners
    property bool first
    property bool last
    property int elideMode: Text.ElideRight
    readonly property color ink: selected ? Colours.palette.m3onPrimaryContainer : danger ? Colours.palette.m3error : Colours.palette.m3onSurface
    readonly property color quietInk: selected || danger ? ink : Colours.palette.m3onSurfaceVariant

    readonly property alias hovered: state.containsMouse
    default property alias trailing: extra.data

    signal clicked

    Layout.fillWidth: true
    implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: row.implicitHeight + Tokens.padding.medium * 2
    opacity: available ? 1 : 0.4

    radius: selected ? Tokens.rounding.medium : Tokens.rounding.extraSmall
    topLeftRadius: first ? Tokens.rounding.medium : radius
    topRightRadius: topLeftRadius
    bottomLeftRadius: last ? Tokens.rounding.medium : radius
    bottomRightRadius: bottomLeftRadius
    color: Qt.alpha(Colours.palette.m3primaryContainer, selected ? 1 : 0)

    Behavior on radius {
        Anim {}
    }

    StateLayer {
        id: state

        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        color: root.ink
        disabled: !root.available
        onClicked: root.clicked()
    }

    RowLayout {
        id: row

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.small

        MaterialIcon {
            visible: root.icon.length > 0
            text: root.icon
            color: root.quietInk
        }

        StyledText {
            Layout.fillWidth: true
            text: root.label
            color: root.ink
            elide: root.elideMode
        }

        StyledText {
            Layout.leftMargin: Tokens.spacing.medium
            visible: text.length > 0
            text: root.detail
            font: Tokens.font.label.small
            color: root.quietInk
        }

        Row {
            id: extra

            visible: children.length > 0
        }
    }
}
