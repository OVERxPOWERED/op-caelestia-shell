pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

ColumnLayout {
    id: root

    readonly property real minWidth: 260

    spacing: Tokens.spacing.large

    Repeater {
        model: ScriptModel {
            values: Activities.keys
        }

        RowLayout {
            id: row

            required property string modelData
            readonly property var activity: Activities.items[modelData]
            readonly property string kind: modelData.split(":")[0]
            readonly property bool ended: activity?.kind === "ended"
            readonly property bool failed: activity?.tone === "error" && kind !== "recording" && kind !== "capture"
            // A coding agent or a command: the button leads to its terminal
            readonly property bool terminal: !!activity?.pid && !ended

            spacing: Tokens.spacing.large

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: root.minWidth
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: row.activity?.title ?? ""
                    textFormat: Text.PlainText
                    font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                    color: row.failed ? Activities.errorColour : Colours.palette.m3onSurface
                    elide: Text.ElideMiddle
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: row.activity?.detail ?? ""
                    textFormat: Text.PlainText
                    wrapMode: row.kind === "voice" ? Text.Wrap : Text.NoWrap
                    maximumLineCount: row.kind === "voice" ? 4 : 1
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }

                StyledRect {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    visible: row.activity?.kind === "known"
                    implicitHeight: 4
                    radius: 2
                    color: Qt.alpha(Colours.palette.m3onSurface, 0.14)

                    StyledRect {
                        width: parent.width * Math.max(0, row.activity?.progress ?? 0)
                        height: parent.height
                        radius: 2
                        color: row.failed ? Activities.errorColour : Colours.palette.m3primary
                    }
                }
            }

            IconButton {
                visible: row.kind === "voice" && !row.ended
                icon: VoiceTyping.isPaused ? "play_arrow" : "pause"
                type: IconButton.Tonal
                onClicked: VoiceTyping.togglePause()
            }

            IconButton {
                visible: row.kind === "voice" && !row.ended
                icon: "close"
                type: IconButton.Tonal
                onClicked: VoiceTyping.cancel()
            }

            IconButton {
                visible: row.kind === "voice" && !row.ended
                icon: "check"
                type: IconButton.Filled
                onClicked: VoiceTyping.finish()
            }

            IconButton {
                visible: row.kind === "download" && row.failed && !!row.activity?.sticky
                icon: "folder_open"
                type: IconButton.Tonal
                onClicked: Quickshell.execDetached(["xdg-open", Activities.downloadDir])
            }

            IconButton {
                visible: row.kind !== "capture" && row.kind !== "voice"
                icon: row.terminal ? "arrow_outward" : row.kind === "download" && row.failed && row.activity?.sticky ? "close" : row.ended ? (row.kind === "download" ? "folder_open" : "close") : row.kind === "recording" ? "stop" : row.kind === "focus" ? (FocusTimer.running ? "pause" : "play_arrow") : "folder_open"
                type: row.activity?.kind === "ask" ? IconButton.Filled : IconButton.Tonal
                onClicked: {
                    if (row.terminal)
                        Activities.show(row.modelData);
                    else if (row.kind === "recording")
                        Recorder.stop();
                    else if (row.kind === "focus")
                        FocusTimer.toggle();
                    else if (row.kind === "download" && row.failed && row.activity?.sticky)
                        Activities.dismiss(row.modelData);
                    else if (row.kind === "download")
                        Quickshell.execDetached(["xdg-open", Activities.downloadDir]);
                    else
                        Activities.dismiss(row.modelData);
                }
            }
        }
    }

    StyledText {
        visible: Activities.keys.length === 0
        text: Tr.tr("Nothing in progress")
        font: Tokens.font.body.small
        color: Colours.palette.m3onSurfaceVariant
    }
}
