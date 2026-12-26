pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

/** Every pop-up of the AI view: model picker, actions, chat history, API keys and attachments. */
Item {
    id: root

    required property var view
    required property var launcher
    required property Item backdrop
    required property real topY

    readonly property alias holes: holeTexture
    readonly property bool cutting: picker.visible || actions.visible || history.visible || keys.visible || attach.visible
    readonly property real pad: Tokens.padding.extraSmall
    readonly property bool imageMode: view.pickerMode === "image"

    readonly property var models: {
        if (imageMode)
            return AiChat.imageGenPresets.map(p => p.id).concat(AiChat.customImageGenModels).filter((m, i, a) => a.indexOf(m) === i);
        const own = {
            nvidia: [...AiChat.customNvidiaModels, ...AiChat.nvidiaCatalogModels],
            ollama: AiChat.ollamaModels
        }[AiChat.provider] ?? [];
        return [AiChat.model, ...own].filter((m, i, a) => m && a.indexOf(m) === i);
    }
    readonly property var matches: {
        const q = modelField.text.trim().toLowerCase();
        return q ? models.filter(m => m.toLowerCase().includes(q)) : models;
    }

    function pickModel(id: string): void {
        if (!id)
            return;
        if (imageMode)
            AiChat.setImageGenModel(id);
        else
            AiChat.setModelForProvider(AiChat.provider, id);
        done();
    }

    function done(): void {
        view.closePopovers();
        view.composer.forceActiveFocus();
    }

    function swap(from: string, to: string): void {
        view[from] = false;
        view[to] = true;
    }

    anchors.fill: parent

    Keys.onEscapePressed: done()

    Item {
        id: holeLayer

        anchors.fill: parent
        visible: root.cutting

        Hole {
            card: picker
        }

        Hole {
            card: actions
        }

        Hole {
            card: history
        }

        Hole {
            card: keys
        }

        Hole {
            card: attach
        }
    }

    ShaderEffectSource {
        id: holeTexture

        anchors.fill: parent
        visible: false
        sourceItem: root.cutting ? holeLayer : null
        hideSource: true
    }

    // Providers on the left, their models on the right
    AiPopover {
        id: picker

        readonly property real rowH: probe.implicitHeight

        backdrop: root.backdrop
        open: root.view.showModelPicker
        y: root.topY
        width: Math.min(root.width, rowH * 17)
        height: Math.min(root.height - y, Math.max(sources.implicitHeight, rowH * 6.6 + modelField.implicitHeight) + root.pad * 2)

        onOpenChanged: {
            modelField.text = "";
            if (open)
                modelField.grabFocus();
        }

        AiMenuRow {
            id: probe

            visible: false
            label: "X"
        }

        StyledRect {
            anchors.fill: modelColumn
            radius: Tokens.rounding.medium
            color: Colours.tPalette.m3surfaceContainerHigh
        }

        ColumnLayout {
            id: sources

            x: root.pad
            y: root.pad
            width: Math.round((picker.width - root.pad * 3) * 0.4)
            spacing: 0

            Repeater {
                model: AiChat.providerPresets

                AiMenuRow {
                    id: source

                    required property var modelData
                    required property int index
                    readonly property bool local: modelData.id === "ollama"

                    first: index === 0
                    icon: modelData.icon
                    label: modelData.label.replace(" NIM", "").replace(" (Local)", "").replace("Google ", "")
                    detail: modelData.isLive ? (local ? Tr.tr("Local") : "") : (local ? Tr.tr("Off") : Tr.tr("Add key"))
                    selected: !root.imageMode && AiChat.provider === modelData.id
                    onClicked: {
                        if (!modelData.isLive && !local) {
                            root.swap("showModelPicker", "showKeysDrawer");
                            return;
                        }
                        root.view.pickerMode = "chat";
                        modelField.text = "";
                        AiChat.selectProvider(modelData.id);
                    }
                }
            }

            Separator {}

            AiMenuRow {
                last: true
                icon: "image"
                label: Tr.tr("Images")
                selected: root.imageMode
                onClicked: {
                    root.view.pickerMode = "image";
                    modelField.text = "";
                }
            }
        }

        ColumnLayout {
            id: modelColumn

            anchors.left: sources.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: root.pad
            anchors.rightMargin: root.pad
            anchors.topMargin: root.pad
            anchors.bottomMargin: root.pad
            spacing: root.pad

            ListView {
                id: modelList

                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 0
                boundsBehavior: Flickable.StopAtBounds
                model: root.matches

                delegate: AiMenuRow {
                    required property string modelData
                    required property int index
                    readonly property var preset: root.imageMode ? AiChat.imageGenPresets.find(p => p.id === modelData) : null
                    readonly property bool current: modelData === (root.imageMode ? AiChat.imageGenModel : AiChat.model)

                    width: modelList.width
                    label: preset?.label.replace("CF · ", "") ?? modelData.split("/").pop()
                    elideMode: Text.ElideMiddle
                    selected: current
                    detail: current ? "" : modelData.includes("/") && !preset ? modelData.replace("@cf/", "").split("/")[0] : ""
                    first: index === 0
                    onClicked: root.pickModel(modelData)
                }

                StyledText {
                    anchors.centerIn: parent
                    width: parent.width - 24
                    visible: modelList.count === 0
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: Tr.tr("Not in the list. Press Enter to use it anyway.")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.margins: root.pad
                spacing: root.pad

                InlinePillInput {
                    id: modelField

                    Layout.fillWidth: true
                    radius: Tokens.rounding.full
                    color: Colours.tPalette.m3surfaceContainer
                    placeholderText: Tr.tr("Search or enter a model ID")
                    onAccepted: root.pickModel(root.matches[0] ?? text.trim())
                }

                IconButton {
                    icon: "refresh"
                    type: IconButton.Text
                    font: Tokens.font.icon.medium
                    disabled: AiChat.fetchingNvidiaModels
                    onClicked: {
                        AiChat.refreshModels();
                        if (AiChat.provider === "nvidia" && !root.imageMode && AiChat.keyStatus.nvidia?.configured)
                            AiChat.fetchNvidiaCatalog();
                    }
                }
            }
        }
    }

    AiPopover {
        id: actions

        backdrop: root.backdrop
        open: root.view.showMenuDrawer
        alignRight: true
        x: root.width - width
        y: root.topY
        width: actionCol.implicitWidth + root.pad * 2
        height: actionCol.implicitHeight + root.pad * 2

        ColumnLayout {
            id: actionCol

            x: root.pad
            y: root.pad
            width: actions.width - root.pad * 2
            spacing: 0

            AiMenuRow {
                first: true
                icon: "edit_square"
                label: Tr.tr("New chat")
                onClicked: {
                    AiChat.newChat();
                    root.done();
                }
            }

            AiMenuRow {
                icon: "history"
                label: Tr.tr("Chat history")
                detail: AiChat.chats.length > 0 ? `${AiChat.chats.length}` : ""
                onClicked: root.swap("showMenuDrawer", "showHistoryDrawer")
            }

            Separator {}

            AiMenuRow {
                icon: "key"
                label: Tr.tr("API keys")
                onClicked: root.swap("showMenuDrawer", "showKeysDrawer")
            }

            AiMenuRow {
                icon: "tune"
                label: Tr.tr("AI and automation settings")
                onClicked: {
                    root.view.closePopovers();
                    root.view.openNexusAiSettings();
                }
            }

            Separator {}

            AiMenuRow {
                last: true
                icon: "delete_sweep"
                label: Tr.tr("Clear this chat")
                danger: true
                available: AiChat.messages.length > 0 || AiChat.attachments.length > 0
                onClicked: {
                    AiChat.clearChat();
                    root.done();
                }
            }
        }
    }

    AiPopover {
        id: history

        property bool confirming

        backdrop: root.backdrop
        open: root.view.showHistoryDrawer
        alignRight: true
        x: root.width - width
        y: root.topY
        width: Math.min(root.width, probe.implicitHeight * 12.5)
        height: Math.min(root.height - y, historyHead.implicitHeight + (AiChat.chats.length ? chatList.count * (probe.implicitHeight + 1) + historyFoot.implicitHeight + root.pad : probe.implicitHeight * 2.4) + root.pad * 3)

        onOpenChanged: confirming = false

        PopHeader {
            id: historyHead

            title: Tr.tr("Chat history")
            from: "showHistoryDrawer"
        }

        StyledText {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: historyHead.implicitHeight / 2
            visible: AiChat.chats.length === 0
            text: Tr.tr("Chats you start will be kept here")
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }

        ListView {
            id: chatList

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: historyHead.bottom
            anchors.bottom: historyFoot.top
            anchors.margins: root.pad
            clip: true
            spacing: 0
            boundsBehavior: Flickable.StopAtBounds
            model: AiChat.chats

            delegate: AiMenuRow {
                id: chatRow

                required property var modelData

                width: chatList.width
                label: modelData.title || Tr.tr("New chat")
                selected: AiChat.activeChatId === modelData.id
                detail: hovered || bin.containsMouse ? "" : AiChat.formatChatTime(modelData.updatedAt)
                onClicked: {
                    AiChat.loadChat(modelData.id);
                    root.done();
                }

                MaterialIcon {
                    visible: chatRow.hovered || bin.containsMouse
                    text: "delete"
                    color: bin.containsMouse ? Colours.palette.m3error : chatRow.quietInk

                    MouseArea {
                        id: bin

                        anchors.fill: parent
                        anchors.margins: -5
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: AiChat.deleteChat(chatRow.modelData.id)
                    }
                }
            }
        }

        RowLayout {
            id: historyFoot

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.pad
            visible: AiChat.chats.length > 0
            spacing: 0

            AiMenuRow {
                visible: history.confirming
                label: Tr.tr("Keep them")
                onClicked: history.confirming = false
            }

            AiMenuRow {
                last: true
                icon: "delete"
                label: history.confirming ? Tr.tr("Delete all %1 chats").arg(AiChat.chats.length) : Tr.tr("Delete all…")
                danger: true
                onClicked: {
                    if (history.confirming)
                        AiChat.deleteAllChats();
                    history.confirming = !history.confirming;
                }
            }
        }
    }

    AiPopover {
        id: keys

        backdrop: root.backdrop
        open: root.view.showKeysDrawer
        alignRight: true
        x: root.width - width
        y: root.topY
        width: Math.min(root.width, probe.implicitHeight * 14.5)
        height: Math.min(root.height - y, keysHead.implicitHeight + keyCol.implicitHeight + root.pad * 3 + Tokens.padding.small)

        PopHeader {
            id: keysHead

            title: Tr.tr("API keys")
            from: "showKeysDrawer"
        }

        Flickable {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: keysHead.bottom
            anchors.bottom: parent.bottom
            anchors.margins: root.pad
            contentHeight: keyCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: keyCol

                width: parent.width
                spacing: Tokens.spacing.small

                KeyRow {
                    label: "NVIDIA"
                    providerId: "nvidia"
                    placeholder: "nvapi-…"
                }

                KeyRow {
                    label: "OpenRouter"
                    providerId: "openrouter"
                    placeholder: "sk-or-v1-…"
                }

                KeyRow {
                    label: "Gemini"
                    providerId: "gemini"
                    placeholder: "AIza…"
                }

                KeyRow {
                    label: Tr.tr("Cloudflare ID")
                    providerId: "cloudflare_account"
                    placeholder: Tr.tr("32-character account ID")
                    secret: false
                }

                KeyRow {
                    label: Tr.tr("Cloudflare token")
                    providerId: "cloudflare"
                    placeholder: Tr.tr("Workers AI token")
                }
            }
        }
    }

    AiPopover {
        id: attach

        backdrop: root.backdrop
        open: root.launcher.showAttachMenu
        up: true
        y: root.height - height
        width: attachCol.implicitWidth + root.pad * 2
        height: attachCol.implicitHeight + root.pad * 2

        ColumnLayout {
            id: attachCol

            x: root.pad
            y: root.pad
            width: attach.width - root.pad * 2
            spacing: 0

            AiMenuRow {
                first: true
                icon: "upload_file"
                label: Tr.tr("File, PDF or image")
                onClicked: root.launcher.pickAttachment()
            }

            AiMenuRow {
                icon: "content_paste"
                label: Tr.tr("From clipboard")
                onClicked: {
                    root.done();
                    AiChat.attachFromClipboard();
                }
            }

            Separator {}

            AiMenuRow {
                icon: "screenshot_monitor"
                label: Tr.tr("Whole screen")
                onClicked: {
                    root.done();
                    AiChat.captureScreen(root.view.screenState);
                }
            }

            AiMenuRow {
                last: true
                icon: "crop"
                label: Tr.tr("Part of the screen")
                onClicked: {
                    root.done();
                    AiChat.captureArea(root.view.screenState);
                }
            }
        }
    }

    component Hole: Rectangle {
        id: hole

        required property Item card

        x: card.x
        y: card.y
        width: card.width
        height: card.height
        radius: card.radius
        opacity: card.opacity
        transform: Scale {
            yScale: hole.card.unfold
            origin.y: hole.card.up ? hole.height : 0
        }
        visible: card.visible
        antialiasing: true
    }

    component Separator: Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: root.pad
        Layout.bottomMargin: root.pad
        Layout.leftMargin: Tokens.padding.medium
        Layout.rightMargin: Tokens.padding.medium
        implicitHeight: 1
        color: Colours.palette.m3outlineVariant
    }

    component PopHeader: AiMenuRow {
        id: head

        required property string title
        required property string from

        anchors.left: parent?.left
        anchors.right: parent?.right
        anchors.top: parent?.top
        anchors.margins: root.pad
        first: true
        icon: "chevron_left"
        label: title
        onClicked: root.swap(from, "showMenuDrawer")
    }

    component KeyRow: RowLayout {
        id: keyRow

        required property string label
        required property string providerId
        required property string placeholder
        property bool secret: true
        readonly property var status: AiChat.keyStatus[providerId]
        readonly property bool saved: status?.configured ?? false
        readonly property bool typed: input.text.trim().length > 0

        function commit(): void {
            AiChat.saveApiKey(providerId, input.text.trim());
            input.text = "";
        }

        Layout.fillWidth: true
        spacing: root.pad

        StyledText {
            Layout.preferredWidth: probe.implicitHeight * 3.6
            Layout.leftMargin: Tokens.padding.medium
            text: keyRow.label
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        InlinePillInput {
            id: input

            Layout.fillWidth: true
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainerHigh
            echoMode: keyRow.secret ? TextInput.Password : TextInput.Normal
            placeholderText: keyRow.saved ? Tr.tr("Saved (%1)").arg(keyRow.status?.hint ?? "") : keyRow.placeholder
            onAccepted: {
                if (keyRow.typed)
                    keyRow.commit();
            }
        }

        TextButton {
            Layout.preferredWidth: probe.implicitHeight * 2.4
            Layout.rightMargin: Tokens.padding.small
            type: keyRow.typed ? TextButton.Filled : TextButton.Tonal
            text: keyRow.saved && !keyRow.typed ? Tr.tr("Remove") : Tr.tr("Save")
            disabled: !keyRow.saved && !keyRow.typed
            onClicked: keyRow.commit()
        }
    }
}
