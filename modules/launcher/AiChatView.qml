pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services

Item {
    id: root

    required property ScreenState screenState
    required property SearchBar search

    property bool showModelPicker: false
    property bool showKeysDrawer: false
    property string nvidiaKeyDraft: ""
    property string openrouterKeyDraft: ""
    property string geminiKeyDraft: ""

    readonly property var starterPrompts: [
        {
            icon: "view_carousel",
            title: Tr.tr("Hyprland tips"),
            subtitle: Tr.tr("Explain workspace rules & binds"),
            prompt: "Give me 3 concise Hyprland workflow tips for power users.",
            action: "send"
        },
        {
            icon: "terminal",
            title: Tr.tr("Bash one-liner"),
            subtitle: Tr.tr("Find largest cache folders"),
            prompt: "Write a safe bash one-liner to show the top 10 largest folders in ~/.cache.",
            action: "send"
        },
        {
            icon: "bolt",
            title: Tr.tr("Preview automation"),
            subtitle: Tr.tr("See Phase-2 tool approval card"),
            prompt: "Preview a desktop automation action to switch my wallpaper and sync the theme.",
            action: "automation"
        },
        {
            icon: "content_paste",
            title: Tr.tr("Clipboard summary"),
            subtitle: Tr.tr("Attach clipboard & summarize"),
            prompt: "Summarize the attached clipboard content concisely.",
            action: "clipboard"
        }
    ]

    function closePopovers(): bool {
        if (showModelPicker || showKeysDrawer) {
            showModelPicker = false;
            showKeysDrawer = false;
            return true;
        }
        return false;
    }

    function scrollToBottom(): void {
        if (messageList.count > 0)
            messageList.positionViewAtEnd();
    }

    Component.onCompleted: AiChat.refreshModels()

    Connections {
        function onMessageAppended(): void {
            Qt.callLater(root.scrollToBottom);
        }

        function onStreamUpdated(): void {
            if (messageList.atYEnd || AiChat.streaming)
                Qt.callLater(root.scrollToBottom);
        }

        target: AiChat
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        // Top compact header bar: Provider/Model switcher, Tools toggle, API Keys, Clear
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: headerRow.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerHigh

            GlassRim {
                z: 4
                radius: parent.radius
            }

            RowLayout {
                id: headerRow

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small
                spacing: Tokens.spacing.small

                // Provider & Model selector pill
                StyledRect {
                    implicitWidth: Math.min(modelPillRow.implicitWidth + Tokens.padding.medium * 2, 290)
                    implicitHeight: 34
                    radius: Tokens.rounding.full
                    color: root.showModelPicker ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHighest

                    StateLayer {
                        radius: parent.radius
                        color: root.showModelPicker ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        onClicked: {
                            root.showKeysDrawer = false;
                            root.showModelPicker = !root.showModelPicker;
                            if (root.showModelPicker)
                                AiChat.refreshModels();
                        }
                    }

                    RowLayout {
                        id: modelPillRow

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        StyledRect {
                            implicitWidth: 8
                            implicitHeight: 8
                            radius: 4
                            color: {
                                if (AiChat.provider === "ollama")
                                    return AiChat.ollamaOnline ? Colours.palette.m3tertiary : Colours.palette.m3error;
                                if (AiChat.provider === "mock")
                                    return Colours.palette.m3secondary;
                                return Colours.palette.m3primary;
                            }
                        }

                        StyledText {
                            text: `${AiChat.activeProviderLabel} · ${AiChat.activeModelShort}`
                            font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                            color: root.showModelPicker ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                            elide: Text.ElideRight
                        }

                        MaterialIcon {
                            text: root.showModelPicker ? "expand_less" : "expand_more"
                            fontStyle: Tokens.font.icon.small
                            color: root.showModelPicker ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                        }
                    }
                }

                // Phase 2 Automation Tools Preview toggle pill
                StyledRect {
                    implicitWidth: toolsPillRow.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: 34
                    radius: Tokens.rounding.full
                    color: AiChat.agentMode ? Colours.palette.m3tertiaryContainer : Colours.tPalette.m3surfaceContainer

                    StateLayer {
                        radius: parent.radius
                        color: AiChat.agentMode ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                        onClicked: AiChat.agentMode = !AiChat.agentMode
                    }

                    RowLayout {
                        id: toolsPillRow

                        anchors.centerIn: parent
                        spacing: 5

                        MaterialIcon {
                            text: "smart_toy"
                            fontStyle: Tokens.font.icon.small
                            color: AiChat.agentMode ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                            fill: AiChat.agentMode ? 1 : 0
                        }

                        StyledText {
                            text: AiChat.agentMode ? Tr.tr("Agent On") : Tr.tr("Tools")
                            font: Tokens.font.label.builders.small.weight(Font.Medium).build()
                            color: AiChat.agentMode ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                // API Keys button
                IconButton {
                    icon: "key"
                    type: root.showKeysDrawer ? IconButton.Filled : IconButton.Tonal
                    font: Tokens.font.icon.small
                    onClicked: {
                        root.showModelPicker = false;
                        root.showKeysDrawer = !root.showKeysDrawer;
                    }
                }

                // Clear / New Chat button
                IconButton {
                    icon: "delete_sweep"
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    enabled: AiChat.messages.length > 0 || AiChat.attachments.length > 0
                    opacity: enabled ? 1 : 0.4
                    onClicked: AiChat.clearChat()
                }
            }
        }

        // Collapsible Provider & Model Picker panel
        StyledRect {
            visible: root.showModelPicker
            Layout.fillWidth: true
            implicitHeight: pickerCol.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerHigh
            border.width: 1
            border.color: Colours.tPalette.m3outlineVariant

            ColumnLayout {
                id: pickerCol

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true

                    StyledText {
                        text: Tr.tr("Model & Provider")
                        font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                        color: Colours.palette.m3onSurface
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconButton {
                        icon: "refresh"
                        type: IconButton.Text
                        font: Tokens.font.icon.small
                        onClicked: AiChat.refreshModels()
                    }
                }

                Repeater {
                    model: AiChat.providerPresets

                    StyledRect {
                        id: presetRow

                        required property var modelData
                        readonly property bool selected: AiChat.provider === modelData.id

                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Tokens.rounding.medium
                        color: selected ? Colours.palette.m3primaryContainer : "transparent"

                        StateLayer {
                            radius: parent.radius
                            color: presetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                            onClicked: {
                                AiChat.selectProvider(presetRow.modelData.id);
                                root.showModelPicker = false;
                                root.search.forceActiveFocus();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Tokens.padding.small
                            anchors.rightMargin: Tokens.padding.small
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                text: presetRow.modelData.icon
                                fontStyle: Tokens.font.icon.small
                                color: presetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3primary
                            }

                            StyledText {
                                text: presetRow.modelData.label
                                font: Tokens.font.body.builders.small.weight(Font.Medium).build()
                                color: presetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: presetRow.modelData.defaultModel
                                font: Tokens.font.label.small
                                color: presetRow.selected ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.8) : Colours.palette.m3onSurfaceVariant
                                elide: Text.ElideRight
                            }

                            StyledRect {
                                implicitWidth: badgeLabel.implicitWidth + Tokens.padding.medium
                                implicitHeight: 22
                                radius: Tokens.rounding.full
                                color: presetRow.modelData.isLive ? Colours.palette.m3tertiaryContainer : Colours.tPalette.m3surfaceContainerHighest

                                StyledText {
                                    id: badgeLabel

                                    anchors.centerIn: parent
                                    text: presetRow.modelData.badge
                                    font: Tokens.font.label.small
                                    color: presetRow.modelData.isLive ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                }
                            }
                        }
                    }
                }

                // Installed local Ollama models quick selector
                Flow {
                    visible: AiChat.ollamaModels.length > 0
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Repeater {
                        model: AiChat.ollamaModels

                        StyledRect {
                            id: ollamaChip

                            required property string modelData
                            readonly property bool active: AiChat.provider === "ollama" && AiChat.model === modelData

                            implicitWidth: ollamaChipLabel.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: 26
                            radius: Tokens.rounding.full
                            color: active ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
                            border.width: 1
                            border.color: active ? Colours.palette.m3secondary : Colours.tPalette.m3outlineVariant

                            StateLayer {
                                radius: parent.radius
                                onClicked: {
                                    AiChat.selectProvider("ollama", ollamaChip.modelData);
                                    root.showModelPicker = false;
                                    root.search.forceActiveFocus();
                                }
                            }

                            StyledText {
                                id: ollamaChipLabel

                                anchors.centerIn: parent
                                text: `ollama: ${ollamaChip.modelData}`
                                font: Tokens.font.label.small
                                color: ollamaChip.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            }
                        }
                    }
                }
            }
        }

        // Collapsible API Keys panel (saves locally to ~/.config/caelestia/ai-keys.json chmod 600)
        StyledRect {
            visible: root.showKeysDrawer
            Layout.fillWidth: true
            implicitHeight: keysCol.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerHigh
            border.width: 1
            border.color: Colours.tPalette.m3outlineVariant

            ColumnLayout {
                id: keysCol

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                RowLayout {
                    Layout.fillWidth: true

                    StyledText {
                        text: Tr.tr("Cloud API Keys")
                        font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                        color: Colours.palette.m3onSurface
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledText {
                        text: Tr.tr("Saved to ~/.config/caelestia/ai-keys.json (0600)")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                KeyRow {
                    label: "NVIDIA NIM"
                    providerId: "nvidia"
                    placeholder: "nvapi-..."
                    configured: AiChat.keyStatus.nvidia?.configured ?? false
                    hint: AiChat.keyStatus.nvidia?.hint ?? ""
                }

                KeyRow {
                    label: "OpenRouter"
                    providerId: "openrouter"
                    placeholder: "sk-or-v1-..."
                    configured: AiChat.keyStatus.openrouter?.configured ?? false
                    hint: AiChat.keyStatus.openrouter?.hint ?? ""
                }

                KeyRow {
                    label: "Google Gemini"
                    providerId: "gemini"
                    placeholder: "AIza..."
                    configured: AiChat.keyStatus.gemini?.configured ?? false
                    hint: AiChat.keyStatus.gemini?.hint ?? ""
                }
            }
        }

        // Main Chat Viewport (Empty state or Conversation list)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Welcome / Empty State
            ColumnLayout {
                visible: AiChat.messages.length === 0
                anchors.centerIn: parent
                width: Math.min(parent.width - Tokens.padding.large * 2, 560)
                spacing: Tokens.spacing.medium

                StyledRect {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 54
                    implicitHeight: 54
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3primaryContainer

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "auto_awesome"
                        fontStyle: Tokens.font.icon.large
                        color: Colours.palette.m3onPrimaryContainer
                        fill: 1
                    }
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 2

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Caelestia AI")
                        font: Tokens.font.title.medium
                        color: Colours.palette.m3onSurface
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: AiChat.provider === "ollama" && AiChat.ollamaOnline ? Tr.tr("Live local chat with Ollama · %1").arg(AiChat.activeModelShort) : Tr.tr("Interactive UI preview · %1 (%2)").arg(AiChat.activeProviderLabel).arg(AiChat.activeModelShort)
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Tokens.spacing.small
                    rowSpacing: Tokens.spacing.small

                    Repeater {
                        model: root.starterPrompts

                        StyledRect {
                            id: starterCard

                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: 62
                            radius: Tokens.rounding.large
                            color: Colours.tPalette.m3surfaceContainerHigh
                            border.width: 1
                            border.color: Colours.tPalette.m3outlineVariant

                            StateLayer {
                                radius: parent.radius
                                onClicked: {
                                    if (starterCard.modelData.action === "automation") {
                                        AiChat.agentMode = true;
                                        AiChat.selectProvider("mock");
                                        AiChat.send(starterCard.modelData.prompt);
                                    } else if (starterCard.modelData.action === "clipboard") {
                                        AiChat.attachFromClipboard();
                                        root.search.text = starterCard.modelData.prompt;
                                        root.search.forceActiveFocus();
                                    } else {
                                        AiChat.send(starterCard.modelData.prompt);
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: Tokens.padding.medium
                                spacing: Tokens.spacing.small

                                MaterialIcon {
                                    text: starterCard.modelData.icon
                                    fontStyle: Tokens.font.icon.medium
                                    color: Colours.palette.m3primary
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: starterCard.modelData.title
                                        font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                                        color: Colours.palette.m3onSurface
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: starterCard.modelData.subtitle
                                        font: Tokens.font.label.small
                                        color: Colours.palette.m3onSurfaceVariant
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Active Conversation Messages
            VerticalFadeListView {
                id: messageList

                visible: AiChat.messages.length > 0
                anchors.fill: parent
                spacing: Tokens.spacing.medium
                topMargin: Tokens.padding.small
                bottomMargin: Tokens.padding.small

                model: ScriptModel {
                    values: AiChat.messages
                }

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: messageList
                }

                delegate: Item {
                    id: msgWrap

                    required property var modelData
                    readonly property bool isUser: modelData.role === "user"

                    width: messageList.width
                    implicitHeight: bubble.implicitHeight

                    StyledRect {
                        id: bubble

                        anchors.right: msgWrap.isUser ? parent.right : undefined
                        anchors.left: msgWrap.isUser ? undefined : parent.left
                        width: msgWrap.isUser ? Math.min(parent.width * 0.82, Math.max(160, bubbleCol.implicitWidth + Tokens.padding.medium * 2)) : parent.width * 0.96
                        implicitHeight: bubbleCol.implicitHeight + Tokens.padding.medium * 2
                        radius: Tokens.rounding.large
                        color: msgWrap.isUser ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh
                        border.width: msgWrap.isUser ? 0 : 1
                        border.color: Colours.tPalette.m3outlineVariant

                        ColumnLayout {
                            id: bubbleCol

                            anchors.fill: parent
                            anchors.margins: Tokens.padding.medium
                            spacing: Tokens.spacing.small

                            // Assistant meta header
                            RowLayout {
                                visible: !msgWrap.isUser
                                Layout.fillWidth: true
                                spacing: Tokens.spacing.small

                                MaterialIcon {
                                    text: "auto_awesome"
                                    fontStyle: Tokens.font.icon.small
                                    color: Colours.palette.m3primary
                                    fill: 1
                                }

                                StyledText {
                                    text: `${msgWrap.modelData.provider || "ai"} · ${(msgWrap.modelData.model || "").replace(/:latest$/, "")}`
                                    font: Tokens.font.label.small
                                    color: Colours.palette.m3onSurfaceVariant
                                }

                                LoadingIndicator {
                                    visible: Boolean(msgWrap.modelData.streaming)
                                    animated: visible
                                    implicitSize: 16
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                IconButton {
                                    visible: !msgWrap.modelData.streaming && (msgWrap.modelData.content || "").length > 0
                                    icon: "content_copy"
                                    type: IconButton.Text
                                    font: Tokens.font.icon.small
                                    onClicked: AiChat.copyText(msgWrap.modelData.content)
                                }
                            }

                            // User message attachment chips
                            Flow {
                                visible: (msgWrap.modelData.attachments?.length ?? 0) > 0
                                Layout.fillWidth: true
                                spacing: Tokens.spacing.small

                                Repeater {
                                    model: msgWrap.modelData.attachments || []

                                    StyledRect {
                                        id: msgAttChip

                                        required property var modelData

                                        implicitWidth: msgAttRow.implicitWidth + Tokens.padding.small * 2
                                        implicitHeight: 28
                                        radius: Tokens.rounding.small
                                        color: Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.12)

                                        RowLayout {
                                            id: msgAttRow

                                            anchors.centerIn: parent
                                            spacing: 5

                                            Image {
                                                visible: msgAttChip.modelData.kind === "image" && Boolean(msgAttChip.modelData.path)
                                                source: msgAttChip.modelData.path ? `file://${msgAttChip.modelData.path}` : ""
                                                Layout.preferredWidth: 20
                                                Layout.preferredHeight: 20
                                                fillMode: Image.PreserveAspectCrop
                                                sourceSize.width: 40
                                                sourceSize.height: 40
                                            }

                                            MaterialIcon {
                                                visible: !(msgAttChip.modelData.kind === "image" && Boolean(msgAttChip.modelData.path))
                                                text: msgAttChip.modelData.kind === "image" ? "image" : "description"
                                                fontStyle: Tokens.font.icon.small
                                                color: Colours.palette.m3onPrimaryContainer
                                            }

                                            StyledText {
                                                text: msgAttChip.modelData.name || "asset"
                                                font: Tokens.font.label.small
                                                color: Colours.palette.m3onPrimaryContainer
                                            }
                                        }
                                    }
                                }
                            }

                            // Message text (selectable Markdown for assistant, clean wrap for user)
                            TextEdit {
                                Layout.fillWidth: true
                                readOnly: true
                                selectByMouse: true
                                wrapMode: TextEdit.Wrap
                                textFormat: msgWrap.isUser ? TextEdit.PlainText : TextEdit.MarkdownText
                                text: {
                                    const body = msgWrap.modelData.content || "";
                                    if (!body && msgWrap.modelData.streaming)
                                        return Tr.tr("Thinking...");
                                    return body;
                                }
                                font: Tokens.font.body.medium
                                color: msgWrap.isUser ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                selectionColor: Colours.palette.m3primary
                                selectedTextColor: Colours.palette.m3onPrimary
                            }

                            // Error strip
                            StyledRect {
                                visible: Boolean(msgWrap.modelData.error)
                                Layout.fillWidth: true
                                implicitHeight: errRow.implicitHeight + Tokens.padding.small * 2
                                radius: Tokens.rounding.small
                                color: Colours.palette.m3errorContainer

                                RowLayout {
                                    id: errRow

                                    anchors.fill: parent
                                    anchors.margins: Tokens.padding.small
                                    spacing: Tokens.spacing.small

                                    MaterialIcon {
                                        text: "error"
                                        fontStyle: Tokens.font.icon.small
                                        color: Colours.palette.m3onErrorContainer
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: msgWrap.modelData.error || ""
                                        font: Tokens.font.label.small
                                        color: Colours.palette.m3onErrorContainer
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }

                            // Phase 2 System Automation Tool Approval Card Preview
                            StyledRect {
                                visible: Boolean(msgWrap.modelData.toolCard)
                                Layout.fillWidth: true
                                implicitHeight: toolCol.implicitHeight + Tokens.padding.medium * 2
                                radius: Tokens.rounding.medium
                                color: Colours.tPalette.m3surfaceContainerHighest
                                border.width: 1
                                border.color: Colours.palette.m3tertiary

                                ColumnLayout {
                                    id: toolCol

                                    anchors.fill: parent
                                    anchors.margins: Tokens.padding.medium
                                    spacing: Tokens.spacing.small

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small

                                        MaterialIcon {
                                            text: "bolt"
                                            fontStyle: Tokens.font.icon.small
                                            color: Colours.palette.m3tertiary
                                            fill: 1
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: msgWrap.modelData.toolCard?.title ?? ""
                                            font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                                            color: Colours.palette.m3onSurface
                                            elide: Text.ElideRight
                                        }

                                        StyledRect {
                                            implicitWidth: catLabel.implicitWidth + Tokens.padding.small * 2
                                            implicitHeight: 20
                                            radius: Tokens.rounding.full
                                            color: Colours.palette.m3tertiaryContainer

                                            StyledText {
                                                id: catLabel

                                                anchors.centerIn: parent
                                                text: (msgWrap.modelData.toolCard?.category ?? "tool").toUpperCase()
                                                font: Tokens.font.label.small
                                                color: Colours.palette.m3onTertiaryContainer
                                            }
                                        }
                                    }

                                    StyledRect {
                                        Layout.fillWidth: true
                                        implicitHeight: cmdText.implicitHeight + Tokens.padding.small * 2
                                        radius: Tokens.rounding.small
                                        color: Colours.tPalette.m3surfaceContainerLowest

                                        StyledText {
                                            id: cmdText

                                            anchors.fill: parent
                                            anchors.margins: Tokens.padding.small
                                            text: `$ ${msgWrap.modelData.toolCard?.command ?? ""}`
                                            font: Tokens.font.mono.small
                                            color: Colours.palette.m3primary
                                            wrapMode: Text.WrapAnywhere
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: msgWrap.modelData.toolCard?.summary ?? ""
                                        font: Tokens.font.label.small
                                        color: Colours.palette.m3onSurfaceVariant
                                        wrapMode: Text.Wrap
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small

                                        IconTextButton {
                                            visible: (msgWrap.modelData.toolCard?.status ?? "pending") === "pending"
                                            type: ButtonBase.Filled
                                            icon: "check"
                                            text: Tr.tr("Approve")
                                            onClicked: AiChat.resolveToolCard(msgWrap.modelData.id, true)
                                        }

                                        IconTextButton {
                                            visible: (msgWrap.modelData.toolCard?.status ?? "pending") === "pending"
                                            type: ButtonBase.Tonal
                                            icon: "close"
                                            text: Tr.tr("Deny")
                                            onClicked: AiChat.resolveToolCard(msgWrap.modelData.id, false)
                                        }

                                        StyledText {
                                            visible: (msgWrap.modelData.toolCard?.status ?? "pending") !== "pending"
                                            text: msgWrap.modelData.toolCard?.status === "approved" ? Tr.tr("✓ Approved (Phase 2 preview)") : Tr.tr("✕ Skipped")
                                            font: Tokens.font.label.builders.small.weight(Font.Medium).build()
                                            color: msgWrap.modelData.toolCard?.status === "approved" ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Transient status notice (e.g. empty clipboard)
        StyledRect {
            visible: AiChat.statusNotice.length > 0
            Layout.fillWidth: true
            implicitHeight: noticeRow.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.medium
            color: Colours.palette.m3secondaryContainer

            RowLayout {
                id: noticeRow

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.medium
                anchors.rightMargin: Tokens.padding.small
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: "info"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.m3onSecondaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    text: AiChat.statusNotice
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSecondaryContainer
                    elide: Text.ElideRight
                }

                IconButton {
                    icon: "close"
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    onClicked: AiChat.statusNotice = ""
                }
            }
        }

        // Pending Attachments Strip (above composer)
        Flow {
            visible: AiChat.attachments.length > 0
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Repeater {
                model: AiChat.attachments

                StyledRect {
                    id: attChip

                    required property var modelData

                    implicitWidth: Math.min(attRow.implicitWidth + Tokens.padding.small * 2, 240)
                    implicitHeight: 34
                    radius: Tokens.rounding.medium
                    color: Colours.palette.m3secondaryContainer
                    border.width: 1
                    border.color: Colours.tPalette.m3outlineVariant

                    RowLayout {
                        id: attRow

                        anchors.fill: parent
                        anchors.leftMargin: Tokens.padding.small
                        anchors.rightMargin: 4
                        spacing: 6

                        Image {
                            visible: attChip.modelData.kind === "image" && Boolean(attChip.modelData.path)
                            source: attChip.modelData.path ? `file://${attChip.modelData.path}` : ""
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: 44
                            sourceSize.height: 44
                        }

                        MaterialIcon {
                            visible: !(attChip.modelData.kind === "image" && Boolean(attChip.modelData.path))
                            text: attChip.modelData.kind === "image" ? "image" : (attChip.modelData.kind === "text" ? "description" : "attach_file")
                            fontStyle: Tokens.font.icon.small
                            color: Colours.palette.m3onSecondaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: `${attChip.modelData.name}${attChip.modelData.sizeLabel ? ` (${attChip.modelData.sizeLabel})` : ""}`
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSecondaryContainer
                            elide: Text.ElideMiddle
                        }

                        IconButton {
                            icon: "close"
                            type: IconButton.Text
                            font: Tokens.font.icon.small
                            onClicked: AiChat.removeAttachment(attChip.modelData.id)
                        }
                    }
                }
            }
        }
    }

    component KeyRow: RowLayout {
        id: keyRowRoot

        required property string label
        required property string providerId
        required property string placeholder
        required property bool configured
        required property string hint

        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        StyledText {
            Layout.preferredWidth: 112
            text: keyRowRoot.label
            font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
            color: Colours.palette.m3onSurface
        }

        StyledTextField {
            id: keyInput

            Layout.fillWidth: true
            verticalPadding: Tokens.padding.small
            horizontalPadding: Tokens.padding.medium
            echoMode: TextInput.Password
            placeholderText: keyRowRoot.configured ? Tr.tr("Saved (%1) — paste to replace").arg(keyRowRoot.hint) : keyRowRoot.placeholder
            onAccepted: {
                if (text.trim()) {
                    AiChat.saveApiKey(keyRowRoot.providerId, text.trim());
                    text = "";
                }
            }
        }

        TextButton {
            type: ButtonBase.Tonal
            text: keyInput.text.trim() ? Tr.tr("Save") : (keyRowRoot.configured ? Tr.tr("Clear") : Tr.tr("Save"))
            enabled: keyInput.text.trim().length > 0 || keyRowRoot.configured
            onClicked: {
                AiChat.saveApiKey(keyRowRoot.providerId, keyInput.text.trim());
                keyInput.text = "";
            }
        }
    }
}
