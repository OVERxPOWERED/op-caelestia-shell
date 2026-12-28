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
    // Minutes over seconds, or hours over minutes, like the clock below it
    readonly property list<string> time: {
        if (kind !== "open")
            return [];
        const parts = (activity?.label ?? "").split(":");
        return parts.length > 2 ? [`${parts[0]}h`, parts[1]] : parts.map(p => p.padStart(2, "0"));
    }

    spacing: kind === "open" ? Tokens.spacing.extraSmall : 1

    Component.onCompleted: arrive.start()
    onKindChanged: arrive.start()

    Item {
        id: mark

        implicitWidth: root.size
        implicitHeight: root.kind === "voice" ? voice.implicitHeight : root.size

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

                rotation: ring.endless && !root.activity?.paused ? Activities.step * 15 : 0
            }
        }

        // Runs until it is stopped
        Loader {
            anchors.fill: parent
            active: root.kind === "open"

            sourceComponent: MorphMark {
                icon: root.activity?.paused ? "pause" : root.activity?.icon ?? ""
                colour: root.tone
                inkColour: root.activity?.tone === "error" ? Activities.errorInkColour : Colours.palette.m3onPrimary
                still: root.activity?.paused ?? false
            }
        }

        Loader {
            id: voice

            anchors.horizontalCenter: parent.horizontalCenter
            active: root.kind === "voice"

            sourceComponent: VoiceMark {
                size: root.size
            }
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

        CentredIcon {
            visible: root.kind !== "open" && root.kind !== "voice"
            text: root.activity?.icon ?? ""
            fontStyle: root.kind === "ended" ? Tokens.font.icon.large : Tokens.font.icon.medium
            color: root.kind === "ask" ? (Colours.light ? "#ffffff" : "#2b1700") : root.tone
            fill: 1
        }

        Anim {
            id: arrive

            target: mark
            property: "scale"
            from: 0.4
            to: 1
            type: Anim.FastSpatial
        }
    }

    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: text.length > 0 && root.kind !== "open"
        text: root.activity?.label ?? ""
        font: Tokens.font.label.small
        color: root.activity?.tone === "error" && root.kind !== "open" ? Activities.errorColour : Colours.palette.m3onSurfaceVariant
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.time.length > 0
        spacing: -4

        Repeater {
            model: root.time

            StyledText {
                required property string modelData

                anchors.horizontalCenter: parent?.horizontalCenter
                text: modelData
                font: Tokens.font.body.small
                color: root.tone
            }
        }
    }
}
