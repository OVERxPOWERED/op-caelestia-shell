pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

StyledRect {
    id: root

    property alias text: inputField.text
    property string placeholderText: ""
    property alias echoMode: inputField.echoMode

    signal accepted

    function grabFocus(): void {
        inputField.forceActiveFocus();
    }

    implicitHeight: 32
    radius: Tokens.rounding.medium
    color: Colours.tPalette.m3surfaceContainerLowest
    border.width: inputField.activeFocus ? 1.5 : 1
    border.color: inputField.activeFocus ? Colours.palette.m3primary : Colours.tPalette.m3outlineVariant

    Behavior on border.color {
        CAnim {}
    }

    StyledText {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        text: root.placeholderText
        font: Tokens.font.body.small
        color: Colours.palette.m3onSurfaceVariant
        elide: Text.ElideRight
        opacity: inputField.text.length === 0 ? 0.72 : 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    TextInput {
        id: inputField

        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        font: Tokens.font.body.small
        color: Colours.palette.m3onSurface
        selectionColor: Colours.palette.m3primary
        selectedTextColor: Colours.palette.m3onPrimary
        selectByMouse: true
        onAccepted: root.accepted()
    }
}
