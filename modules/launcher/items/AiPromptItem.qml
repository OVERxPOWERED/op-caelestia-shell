import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

Item {
    id: root

    required property var list

    readonly property string prompt: {
        const text = list.search.text;
        const prefix = GlobalConfig.launcher.aiPrefix;
        if (prefix && text.startsWith(prefix))
            return text.slice(prefix.length).trim();
        return "";
    }

    function onClicked(): void {
        const initialPrompt = root.prompt;
        root.list.search.text = "";
        AiChat.newChat();
        root.list.screenState.launcherAiMode = true;
        if (initialPrompt)
            AiChat.send(initialPrompt);
    }

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.onClicked()
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        MaterialIcon {
            text: "auto_awesome"
            color: Colours.palette.m3primary
            fontStyle: Tokens.font.icon.extraLarge
            Layout.alignment: Qt.AlignVCenter
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.prompt ? Tr.tr("Ask %1: %2").arg(AiChat.activeProviderLabel).arg(root.prompt) : Tr.tr("Ask %1 in a new chat").arg(AiChat.activeProviderLabel)
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.prompt ? Tr.tr("Starts a new chat (%1) · Press Enter to send").arg(AiChat.activeModelShort) : Tr.tr("Type a question to start a new chat with %1").arg(AiChat.activeModelShort)
                font: Tokens.font.body.small
                color: Colours.palette.m3outline
                elide: Text.ElideRight
            }
        }
    }
}
