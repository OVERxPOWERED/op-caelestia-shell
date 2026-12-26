pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

/** One activity in the bar. How it looks says whether its end is known, see docs/activities.md. */
Column {
    id: root

    required property string modelData
    property real size

    readonly property var activity: Activities.items[modelData]
    readonly property string kind: activity?.kind ?? ""
    readonly property color tone: activity?.tone === "error" ? Activities.errorColour : kind === "ended" ? Activities.doneColour : Colours.palette.m3primary

    spacing: 1

    Component.onCompleted: arrive.start()
    onKindChanged: arrive.start()

    Item {
        id: mark

        implicitWidth: root.size
        implicitHeight: root.kind === "open" ? root.size * 0.6 : root.size

        // Fills up, or a short arc that keeps going round
        Loader {
            id: ring

            readonly property bool endless: root.kind === "unknown"

            anchors.fill: parent
            active: endless || root.kind === "known"

            sourceComponent: CircularProgress {
                strokeWidth: 3
                spacing: 2
                hasEndIndicator: !ring.endless
                fgColour: root.tone
                bgColour: Qt.alpha(Colours.palette.m3onSurface, 0.14)
                value: ring.endless ? 0.2 : root.activity?.progress ?? 0
                opacity: root.activity?.paused ? 0.5 : 1

                rotation: ring.endless ? Activities.step * 15 : 0
            }
        }

        // Runs until it is stopped
        StyledRect {
            id: dot

            anchors.centerIn: parent
            visible: root.kind === "open"
            implicitWidth: root.size * 0.36
            implicitHeight: implicitWidth
            radius: Tokens.rounding.full
            color: root.tone

            opacity: root.activity?.paused ? 0.5 : 0.65 + 0.35 * Math.cos(Activities.step * Math.PI / 12)
        }

        // Waits for the user
        StyledRect {
            anchors.fill: parent
            visible: root.kind === "ask"
            radius: Tokens.rounding.full
            color: Activities.askColour

            CustomMouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Activities.show(root.modelData)
            }
        }

        MaterialIcon {
            anchors.centerIn: parent
            visible: root.kind !== "open"
            text: root.activity?.icon ?? ""
            fontStyle: root.kind === "ended" ? Tokens.font.icon.large : Tokens.font.icon.small
            color: root.kind === "ask" ? (Colours.light ? "#ffffff" : "#2b1700") : root.tone
            fill: 1
        }

        Anim {
            id: arrive

            target: mark
            property: "scale"
            from: 0.4
            to: 1
            type: Anim.DefaultSpatial
        }
    }

    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: text.length > 0
        text: root.activity?.label ?? ""
        font: Tokens.font.label.small
        color: Colours.palette.m3onSurfaceVariant
    }
}
