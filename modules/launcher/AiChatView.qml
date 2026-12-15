pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services
import qs.modules.nexus

Item {
    id: root

    required property ScreenState screenState
    required property var composer

    property bool showModelPicker: false
    property bool showKeysDrawer: false
    property bool showHistoryDrawer: false
    property bool showMenuDrawer: false
    property string pickerMode: "chat" // "chat" | "image"

    readonly property bool anyOverlayOpen: showModelPicker || showKeysDrawer || showHistoryDrawer || showMenuDrawer

    readonly property var starterPrompts: [
        {
            icon: "view_carousel",
            title: Tr.tr("Desktop action"),
            subtitle: Tr.tr("Inspect windows & switch workspace"),
            prompt: "List my open windows and tell me what's currently focused.",
            action: "send"
        },
        {
            icon: "visibility",
            title: Tr.tr("See my screen"),
            subtitle: Tr.tr("Visual screen check via NIM VLM"),
            prompt: "Inspect my screen and summarize what I have open right now.",
            action: "send"
        },
        {
            icon: "description",
            title: Tr.tr("Create a PDF note"),
            subtitle: Tr.tr("Generate a real document file"),
            prompt: "Create a concise Markdown & PDF cheat sheet of useful Hyprland shortcuts saved to Documents.",
            action: "send"
        },
        {
            icon: "content_paste",
            title: Tr.tr("Clipboard summary"),
            subtitle: Tr.tr("Attach clipboard & analyze"),
            prompt: "Analyze or summarize the attached clipboard content concisely.",
            action: "clipboard"
        }
    ]

    property bool jumpToEndPending: false

    function closePopovers(): bool {
        if (showModelPicker || showKeysDrawer || showHistoryDrawer || showMenuDrawer) {
            showModelPicker = false;
            showKeysDrawer = false;
            showHistoryDrawer = false;
            showMenuDrawer = false;
            return true;
        }
        return false;
    }

    function parseMessageSegments(content: string, isUser: bool): var {
        if (!content || content.length === 0)
            return [];
        if (isUser)
            return [{ segType: "text", segText: content, segLang: "", segCode: "" }];

        const lines = content.split("\n");
        const segments = [];
        let textBuf = [];
        let codeBuf = [];
        let inFence = false;
        let fenceChar = "";
        let fenceLen = 0;
        let codeLang = "";

        const flushText = () => {
            if (textBuf.length === 0)
                return;
            while (textBuf.length > 0 && textBuf[0].trim() === "")
                textBuf.shift();
            while (textBuf.length > 0 && textBuf[textBuf.length - 1].trim() === "")
                textBuf.pop();
            if (textBuf.length > 0)
                segments.push({ segType: "text", segText: textBuf.join("\n"), segLang: "", segCode: "" });
            textBuf = [];
        };

        const flushCode = () => {
            segments.push({ segType: "code", segText: "", segLang: codeLang, segCode: codeBuf.join("\n") });
            codeBuf = [];
            codeLang = "";
            inFence = false;
            fenceChar = "";
            fenceLen = 0;
        };

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const m = /^\s*(`{3,}|~{3,})(.*)$/.exec(line);
            if (m) {
                const run = m[1];
                const rest = m[2];
                if (!inFence) {
                    if (run[0] === "`" && rest.indexOf("`") !== -1) {
                        textBuf.push(line);
                        continue;
                    }
                    flushText();
                    inFence = true;
                    fenceChar = run[0];
                    fenceLen = run.length;
                    codeLang = rest.trim().split(/\s+/)[0] || "";
                    continue;
                } else if (run[0] === fenceChar && run.length >= fenceLen && rest.trim() === "") {
                    flushCode();
                    continue;
                }
            }

            if (inFence)
                codeBuf.push(line);
            else
                textBuf.push(line);
        }

        if (inFence)
            flushCode();
        else
            flushText();

        if (segments.length === 0)
            return [{ segType: "text", segText: content, segLang: "", segCode: "" }];
        return segments;
    }

    function scrollToBottom(): void {
        if (messageList.count === 0)
            return;
        messageList.positionViewAtEnd();
    }

    function jumpToBottom(): void {
        if (messageList.count === 0)
            return;
        root.jumpToEndPending = true;
        const minY = messageList.originY;
        const maxY = minY + Math.max(0, messageList.contentHeight - messageList.height);
        scrollAnim.to = maxY;
        scrollAnim.restart();
    }

    function smoothScrollTo(targetY: real): void {
        if (messageList.count === 0)
            return;
        root.jumpToEndPending = false;
        const minY = messageList.originY;
        const maxY = minY + Math.max(0, messageList.contentHeight - messageList.height);
        const clamped = Math.max(minY, Math.min(maxY, targetY));
        scrollAnim.to = clamped;
        scrollAnim.restart();
    }

    function scrollBy(delta: real): void {
        smoothScrollTo(messageList.contentY + delta);
    }

    function scrollPage(direction: int): void {
        scrollBy(direction * Math.max(120, messageList.height * 0.75));
    }

    function openNexusAiSettings(): void {
        root.screenState.launcher = false;
        const idx = PageRegistry.pages.findIndex(p => p.icon === "auto_awesome");
        WindowFactory.pendingPageIdx = idx >= 0 ? idx : 0;
        WindowFactory.create();
    }

    Component.onCompleted: AiChat.refreshModels(true)

    Connections {
        function onMessageAppended(): void {
            Qt.callLater(root.scrollToBottom);
        }

        function onStreamUpdated(): void {
            if (messageList.isNearBottom)
                Qt.callLater(root.scrollToBottom);
        }

        target: AiChat
    }

    // Sharp underlying chat container (individual morphed menus sample and blur only their own region)
    Item {
        id: chatBackdropLayer

        anchors.fill: parent

        ColumnLayout {
            id: mainCol

            anchors.fill: parent
            spacing: Tokens.spacing.small

            // Top compact header bar (holds layout slots for morphing Model Pill and Keys Button)
            StyledRect {
                id: headerBar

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
                    spacing: Tokens.spacing.extraSmall

                    // Reserved layout slot for the morphing Model Pill
                    Item {
                        id: modelPillSlot

                        Layout.maximumWidth: 320
                        implicitWidth: Math.min(closedPillMeasure.implicitWidth + Tokens.padding.medium * 2, 320)
                        implicitHeight: 32

                        RowLayout {
                            id: closedPillMeasure

                            visible: false
                            spacing: 6

                            Item {
                                implicitWidth: 7
                                implicitHeight: 7
                            }

                            StyledText {
                                text: `${AiChat.activeProviderLabel} · ${AiChat.activeModelShort}`
                                font: Tokens.font.label.builders.small.weight(Font.Medium).build()
                            }

                            MaterialIcon {
                                text: "expand_more"
                                fontStyle: Tokens.font.icon.small
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    // Smoothly collapsing Panic active badge
                    Item {
                        readonly property bool active: Boolean(AiChat.capabilities.panicActive)

                        implicitWidth: active ? panicBtn.implicitWidth : 0
                        implicitHeight: panicBtn.implicitHeight
                        visible: implicitWidth > 0.5
                        opacity: active ? 1 : 0
                        clip: true

                        IconButton {
                            id: panicBtn

                            icon: "emergency"
                            type: IconButton.Filled
                            font: Tokens.font.icon.small
                            onClicked: AiChat.togglePanic(false)
                        }

                        Behavior on implicitWidth {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }

                        Behavior on opacity {
                            Anim {
                                type: Anim.FastEffects
                            }
                        }
                    }

                    // System Automation Agent / Chat mode toggle pill (right side)
                    StyledRect {
                        implicitWidth: toolsPillRow.implicitWidth + Tokens.padding.medium * 2
                        implicitHeight: 32
                        radius: Tokens.rounding.full
                        color: AiChat.agentMode ? Colours.palette.m3tertiaryContainer : Colours.tPalette.m3surfaceContainer
                        scale: agentHover.hovered ? 1.02 : 1

                        HoverHandler {
                            id: agentHover
                        }

                        StateLayer {
                            radius: parent.radius
                            color: AiChat.agentMode ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                            onClicked: {
                                AiChat.agentMode = !AiChat.agentMode;
                                AiChat.saveConfig();
                            }
                        }

                        RowLayout {
                            id: toolsPillRow

                            anchors.centerIn: parent
                            spacing: 4

                            MaterialIcon {
                                text: "smart_toy"
                                fontStyle: Tokens.font.icon.small
                                color: AiChat.agentMode ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                fill: AiChat.agentMode ? 1 : 0
                                scale: AiChat.agentMode ? 1.05 : 0.95

                                Behavior on color {
                                    CAnim {}
                                }

                                Behavior on fill {
                                    Anim {
                                        type: Anim.FastEffects
                                    }
                                }

                                Behavior on scale {
                                    Anim {
                                        type: Anim.FastSpatial
                                    }
                                }
                            }

                            StyledText {
                                text: AiChat.agentMode ? Tr.tr("Agent On") : Tr.tr("Chat")
                                font: Tokens.font.label.builders.small.weight(Font.Medium).build()
                                color: AiChat.agentMode ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant

                                Behavior on color {
                                    CAnim {}
                                }
                            }
                        }

                        Behavior on color {
                            CAnim {}
                        }

                        Behavior on implicitWidth {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }

                        Behavior on scale {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }
                    }

                    // Single reserved slot for the collapsible actions menu button (morphs into Menu / History / Keys)
                    Item {
                        id: menuBtnSlot

                        implicitWidth: menuSlotMeasurer.implicitWidth
                        implicitHeight: menuSlotMeasurer.implicitHeight

                        IconButton {
                            id: menuSlotMeasurer

                            visible: false
                            icon: "more_vert"
                            type: IconButton.Tonal
                            font: Tokens.font.icon.small
                        }
                    }
                }
            }

            // Main Chat Viewport (Empty state and Conversation list cross-fade smoothly)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Welcome / Empty State
                ColumnLayout {
                    id: emptyState

                    readonly property bool shown: AiChat.messages.length === 0

                    visible: opacity > 0.01
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.96
                    anchors.centerIn: parent
                    width: Math.min(parent.width - Tokens.padding.medium * 2, 540)
                    spacing: Tokens.spacing.medium

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    Behavior on scale {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }

                    StyledRect {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 46
                        implicitHeight: 46
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primaryContainer
                        scale: heroHover.hovered ? 1.08 : 1

                        HoverHandler {
                            id: heroHover
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "auto_awesome"
                            fontStyle: Tokens.font.icon.medium
                            color: Colours.palette.m3onPrimaryContainer
                            fill: 1
                        }

                        Behavior on scale {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 2

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("Caelestia AI")
                            font: Tokens.font.title.small
                            color: Colours.palette.m3onSurface
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: `${AiChat.activeProviderLabel} · ${AiChat.activeModelShort} · Img: ${AiChat.activeImageModelShort}`
                            font: Tokens.font.label.small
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
                                implicitHeight: 56
                                radius: Tokens.rounding.large
                                color: cardHover.hovered ? Colours.tPalette.m3surfaceContainerHighest : Colours.tPalette.m3surfaceContainerHigh
                                border.width: 1
                                border.color: cardHover.hovered ? Colours.palette.m3primary : Colours.tPalette.m3outlineVariant
                                scale: cardHover.hovered ? 1.015 : 1

                                HoverHandler {
                                    id: cardHover
                                }

                                StateLayer {
                                    radius: parent.radius
                                    onClicked: {
                                        if (starterCard.modelData.action === "clipboard") {
                                            AiChat.attachFromClipboard();
                                            root.composer.text = starterCard.modelData.prompt;
                                            root.composer.cursorPosition = root.composer.text.length;
                                            root.composer.forceActiveFocus();
                                        } else {
                                            AiChat.send(starterCard.modelData.prompt);
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.padding.small
                                    anchors.leftMargin: Tokens.padding.medium
                                    anchors.rightMargin: Tokens.padding.medium
                                    spacing: Tokens.spacing.small

                                    MaterialIcon {
                                        text: starterCard.modelData.icon
                                        fontStyle: Tokens.font.icon.medium
                                        color: Colours.palette.m3primary
                                        scale: cardHover.hovered ? 1.1 : 1

                                        Behavior on scale {
                                            Anim {
                                                type: Anim.FastSpatial
                                            }
                                        }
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

                                Behavior on color {
                                    CAnim {}
                                }

                                Behavior on border.color {
                                    CAnim {}
                                }

                                Behavior on scale {
                                    Anim {
                                        type: Anim.FastSpatial
                                    }
                                }
                            }
                        }
                    }
                }

                // Active Conversation Messages
                VerticalFadeListView {
                    id: messageList

                    readonly property bool shown: AiChat.messages.length > 0
                    readonly property real distFromBottom: (originY + contentHeight) - (contentY + height)
                    readonly property bool isNearBottom: count === 0 || contentHeight <= height || atYEnd || distFromBottom <= 48

                    visible: opacity > 0.01
                    opacity: shown ? 1 : 0
                    anchors.fill: parent
                    spacing: Tokens.spacing.small
                    topMargin: Tokens.padding.extraSmall
                    bottomMargin: Tokens.padding.extraSmall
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
                        property bool appeared: false

                        width: messageList.width
                        implicitHeight: bubble.implicitHeight
                        opacity: appeared ? 1 : 0
                        scale: appeared ? 1 : 0.96
                        transform: Translate {
                            y: msgWrap.appeared ? 0 : 12

                            Behavior on y {
                                Anim {
                                    type: Anim.DefaultSpatial
                                }
                            }
                        }
                        Component.onCompleted: appeared = true

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }

                        Behavior on scale {
                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }

                        StyledRect {
                            id: bubble

                            anchors.right: msgWrap.isUser ? parent.right : undefined
                            anchors.left: msgWrap.isUser ? undefined : parent.left
                            width: msgWrap.isUser ? Math.min(parent.width * 0.84, Math.max(150, bubbleCol.implicitWidth + Tokens.padding.medium * 2)) : parent.width * 0.96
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
                                        Layout.fillWidth: true
                                        text: `${msgWrap.modelData.provider || "ai"} · ${(msgWrap.modelData.model || "").split("/").pop().replace(/:latest$/, "")}`
                                        font: Tokens.font.label.small
                                        color: Colours.palette.m3onSurfaceVariant
                                        elide: Text.ElideRight
                                    }

                                    LoadingIndicator {
                                        visible: Boolean(msgWrap.modelData.streaming)
                                        animated: visible
                                        implicitSize: 16
                                    }

                                    IconButton {
                                        visible: !msgWrap.modelData.streaming && (msgWrap.modelData.content || "").length > 0
                                        icon: "content_copy"
                                        type: IconButton.Text
                                        font: Tokens.font.icon.small
                                        onClicked: AiChat.copyText(msgWrap.modelData.content)
                                    }
                                }

                                // Tool Execution Trace Chips
                                Flow {
                                    visible: AiChat.showToolTrace && !msgWrap.isUser && (msgWrap.modelData.toolEvents?.length ?? 0) > 0
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: msgWrap.modelData.toolEvents || []

                                        StyledRect {
                                            id: toolChip

                                            required property var modelData
                                            property bool chipReady: false

                                            implicitWidth: Math.min(toolChipRow.implicitWidth + Tokens.padding.small * 2, bubbleCol.width)
                                            implicitHeight: 24
                                            radius: Tokens.rounding.full
                                            color: modelData.status === "done" ? Colours.palette.m3tertiaryContainer : (modelData.status === "blocked" || modelData.status === "error" ? Colours.palette.m3errorContainer : Colours.tPalette.m3surfaceContainerHighest)
                                            opacity: chipReady ? 1 : 0
                                            scale: chipReady ? 1 : 0.85
                                            Component.onCompleted: chipReady = true

                                            Behavior on opacity {
                                                Anim {
                                                    type: Anim.FastEffects
                                                }
                                            }

                                            Behavior on scale {
                                                Anim {
                                                    type: Anim.FastSpatial
                                                }
                                            }

                                            RowLayout {
                                                id: toolChipRow

                                                anchors.centerIn: parent
                                                spacing: 4

                                                MaterialIcon {
                                                    text: toolChip.modelData.status === "done" ? "check_circle" : (toolChip.modelData.status === "blocked" ? "shield" : "error")
                                                    fontStyle: Tokens.font.icon.small
                                                    color: toolChip.modelData.status === "done" ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onErrorContainer
                                                }

                                                StyledText {
                                                    text: toolChip.modelData.title || toolChip.modelData.name || "action"
                                                    font: Tokens.font.label.small
                                                    color: toolChip.modelData.status === "done" ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onErrorContainer
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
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
                                            implicitHeight: 26
                                            radius: Tokens.rounding.small
                                            color: Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.12)

                                            RowLayout {
                                                id: msgAttRow

                                                anchors.centerIn: parent
                                                spacing: 5

                                                Image {
                                                    visible: msgAttChip.modelData.kind === "image" && Boolean(msgAttChip.modelData.path)
                                                    source: msgAttChip.modelData.path ? `file://${msgAttChip.modelData.path}` : ""
                                                    Layout.preferredWidth: 18
                                                    Layout.preferredHeight: 18
                                                    fillMode: Image.PreserveAspectCrop
                                                    sourceSize.width: 36
                                                    sourceSize.height: 36
                                                }

                                                MaterialIcon {
                                                    visible: !(msgAttChip.modelData.kind === "image" && Boolean(msgAttChip.modelData.path))
                                                    text: msgAttChip.modelData.kind === "pdf" ? "picture_as_pdf" : (msgAttChip.modelData.kind === "image" ? "image" : "description")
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

                                // Message body (text + fenced code blocks with copy button)
                                ColumnLayout {
                                    id: bodyBlocksCol

                                    readonly property string rawBody: {
                                        const isActiveStream = !msgWrap.isUser && msgWrap.modelData.streaming && msgWrap.modelData.id === AiChat.streamingMessageId;
                                        const body = isActiveStream ? AiChat.streamingContent : (msgWrap.modelData.content || "");
                                        if (!body && !msgWrap.isUser && msgWrap.modelData.streaming)
                                            return Tr.tr("Thinking / executing tools…");
                                        return body;
                                    }

                                    function syncSegments(): void {
                                        const next = root.parseMessageSegments(rawBody, msgWrap.isUser);
                                        if (segModel.count === next.length) {
                                            let allSameType = true;
                                            for (let i = 0; i < next.length; i++) {
                                                if (segModel.get(i).segType !== next[i].segType) {
                                                    allSameType = false;
                                                    break;
                                                }
                                            }
                                            if (allSameType) {
                                                for (let i = 0; i < next.length; i++) {
                                                    const row = segModel.get(i);
                                                    const n = next[i];
                                                    if (row.segText !== n.segText)
                                                        segModel.setProperty(i, "segText", n.segText);
                                                    if (row.segLang !== n.segLang)
                                                        segModel.setProperty(i, "segLang", n.segLang);
                                                    if (row.segCode !== n.segCode)
                                                        segModel.setProperty(i, "segCode", n.segCode);
                                                }
                                                return;
                                            }
                                        }
                                        segModel.clear();
                                        for (let i = 0; i < next.length; i++)
                                            segModel.append(next[i]);
                                    }

                                    Layout.fillWidth: true
                                    spacing: Tokens.spacing.small

                                    Component.onCompleted: syncSegments()
                                    onRawBodyChanged: syncSegments()

                                    ListModel {
                                        id: segModel
                                    }

                                    Repeater {
                                        model: segModel

                                        delegate: Item {
                                            id: segItem

                                            required property string segType
                                            required property string segText
                                            required property string segLang
                                            required property string segCode

                                            Layout.fillWidth: true
                                            implicitHeight: (segLoader.item as Item)?.implicitHeight ?? 0

                                            Loader {
                                                id: segLoader

                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                sourceComponent: segItem.segType === "code" ? codeBlockComp : textBlockComp

                                                Binding {
                                                    target: segLoader.item
                                                    property: "blockText"
                                                    value: segItem.segText
                                                    when: segItem.segType !== "code" && segLoader.item !== null
                                                }

                                                Binding {
                                                    target: segLoader.item
                                                    property: "blockLang"
                                                    value: segItem.segLang
                                                    when: segItem.segType === "code" && segLoader.item !== null
                                                }

                                                Binding {
                                                    target: segLoader.item
                                                    property: "blockCode"
                                                    value: segItem.segCode
                                                    when: segItem.segType === "code" && segLoader.item !== null
                                                }
                                            }

                                            Component {
                                                id: textBlockComp

                                                TextEdit {
                                                    property string blockText: ""

                                                    width: segItem.width
                                                    readOnly: true
                                                    selectByMouse: true
                                                    wrapMode: TextEdit.Wrap
                                                    textFormat: msgWrap.isUser ? TextEdit.PlainText : TextEdit.MarkdownText
                                                    text: blockText
                                                    font: Tokens.font.body.small
                                                    color: msgWrap.isUser ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                                    selectionColor: Colours.palette.m3primary
                                                    selectedTextColor: Colours.palette.m3onPrimary
                                                }
                                            }

                                            Component {
                                                id: codeBlockComp

                                                StyledRect {
                                                    id: codeCard

                                                    property string blockLang: ""
                                                    property string blockCode: ""
                                                    property bool copied: false

                                                    width: segItem.width
                                                    implicitHeight: codeCardCol.implicitHeight
                                                    radius: Tokens.rounding.medium
                                                    color: Colours.tPalette.m3surfaceContainerLowest
                                                    border.width: 1
                                                    border.color: Colours.tPalette.m3outlineVariant
                                                    clip: true

                                                    Timer {
                                                        id: copiedResetTimer

                                                        interval: 1500
                                                        onTriggered: codeCard.copied = false
                                                    }

                                                    ColumnLayout {
                                                        id: codeCardCol

                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        spacing: 0

                                                        // Code block header with language label & copy button
                                                        StyledRect {
                                                            Layout.fillWidth: true
                                                            implicitHeight: 30
                                                            color: Colours.tPalette.m3surfaceContainer

                                                            RowLayout {
                                                                anchors.fill: parent
                                                                anchors.leftMargin: Tokens.padding.small + 2
                                                                anchors.rightMargin: Tokens.padding.extraSmall
                                                                spacing: Tokens.spacing.extraSmall

                                                                MaterialIcon {
                                                                    text: "code"
                                                                    fontStyle: Tokens.font.icon.small
                                                                    color: Colours.palette.m3primary
                                                                }

                                                                StyledText {
                                                                    Layout.fillWidth: true
                                                                    text: codeCard.blockLang || Tr.tr("code")
                                                                    font: Tokens.font.mono.small
                                                                    color: Colours.palette.m3onSurfaceVariant
                                                                    elide: Text.ElideRight
                                                                }

                                                                StyledRect {
                                                                    implicitWidth: copyBtnRow.implicitWidth + Tokens.padding.small * 2
                                                                    implicitHeight: 22
                                                                    radius: Tokens.rounding.full
                                                                    color: codeCard.copied
                                                                        ? Colours.palette.m3tertiaryContainer
                                                                        : (copyHover.hovered ? Colours.tPalette.m3surfaceContainerHighest : "transparent")

                                                                    HoverHandler {
                                                                        id: copyHover
                                                                    }

                                                                    StateLayer {
                                                                        radius: parent.radius
                                                                        onClicked: {
                                                                            AiChat.copyText(codeCard.blockCode);
                                                                            codeCard.copied = true;
                                                                            copiedResetTimer.restart();
                                                                        }
                                                                    }

                                                                    RowLayout {
                                                                        id: copyBtnRow

                                                                        anchors.centerIn: parent
                                                                        spacing: 4

                                                                        MaterialIcon {
                                                                            text: codeCard.copied ? "check" : "content_copy"
                                                                            fontStyle: Tokens.font.icon.small
                                                                            color: codeCard.copied ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                                                        }

                                                                        StyledText {
                                                                            text: codeCard.copied ? Tr.tr("Copied") : Tr.tr("Copy")
                                                                            font: Tokens.font.label.small
                                                                            color: codeCard.copied ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        StyledRect {
                                                            Layout.fillWidth: true
                                                            implicitHeight: 1
                                                            color: Colours.tPalette.m3outlineVariant
                                                        }

                                                        Flickable {
                                                            id: codeFlick

                                                            Layout.fillWidth: true
                                                            implicitHeight: codeEdit.implicitHeight + Tokens.padding.small * 2
                                                            contentWidth: Math.max(width, codeEdit.implicitWidth + Tokens.padding.medium * 2)
                                                            contentHeight: implicitHeight
                                                            flickableDirection: Flickable.HorizontalFlick
                                                            interactive: contentWidth > width
                                                            boundsBehavior: Flickable.StopAtBounds
                                                            clip: true

                                                            TextEdit {
                                                                id: codeEdit

                                                                x: Tokens.padding.medium
                                                                y: Tokens.padding.small
                                                                width: Math.max(codeFlick.width - Tokens.padding.medium * 2, implicitWidth)
                                                                readOnly: true
                                                                selectByMouse: true
                                                                wrapMode: TextEdit.NoWrap
                                                                textFormat: TextEdit.PlainText
                                                                text: codeCard.blockCode
                                                                font: Tokens.font.mono.small
                                                                color: Colours.palette.m3onSurface
                                                                selectionColor: Colours.palette.m3primary
                                                                selectedTextColor: Colours.palette.m3onPrimary
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Generated Document / Image Artifact Cards
                                Repeater {
                                    model: msgWrap.modelData.artifacts || []

                                    StyledRect {
                                        id: artCard

                                        required property var modelData
                                        readonly property bool isImage: modelData.kind === "image" && Boolean(modelData.path)

                                        Layout.fillWidth: true
                                        implicitHeight: artCard.isImage ? imgArtCol.implicitHeight + Tokens.padding.small * 2 : artRow.implicitHeight + Tokens.padding.small * 2
                                        radius: Tokens.rounding.medium
                                        color: artHover.hovered ? Colours.tPalette.m3surfaceContainer : Colours.tPalette.m3surfaceContainerHighest
                                        border.width: 1
                                        border.color: artHover.hovered ? Colours.palette.m3primary : Colours.tPalette.m3outlineVariant

                                        HoverHandler {
                                            id: artHover
                                        }

                                        // Large showcase image card
                                        ColumnLayout {
                                            id: imgArtCol

                                            visible: artCard.isImage
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: Tokens.padding.small
                                            spacing: Tokens.spacing.extraSmall

                                            StyledClippingRect {
                                                id: imgShowcaseFrame

                                                Layout.fillWidth: true
                                                implicitHeight: {
                                                    if (imgPreview.implicitWidth > 0 && imgPreview.implicitHeight > 0 && width > 0)
                                                        return Math.max(180, Math.min(280, Math.round(width * (imgPreview.implicitHeight / imgPreview.implicitWidth))));
                                                    return 240;
                                                }
                                                radius: Tokens.rounding.medium
                                                color: Colours.tPalette.m3surfaceContainerLowest

                                                Image {
                                                    id: imgPreview

                                                    anchors.fill: parent
                                                    source: artCard.isImage ? `file://${artCard.modelData.path}` : ""
                                                    fillMode: Image.PreserveAspectFit
                                                    asynchronous: true
                                                    smooth: true
                                                    mipmap: true
                                                    opacity: status === Image.Ready ? 1 : 0

                                                    Behavior on opacity {
                                                        Anim {
                                                            type: Anim.FastEffects
                                                        }
                                                    }
                                                }

                                                LoadingIndicator {
                                                    anchors.centerIn: parent
                                                    visible: artCard.isImage && imgPreview.status === Image.Loading
                                                    animated: visible
                                                }

                                                StateLayer {
                                                    radius: parent.radius
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: AiChat.openArtifact(artCard.modelData.path)
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 4
                                                Layout.rightMargin: 2
                                                spacing: Tokens.spacing.small

                                                MaterialIcon {
                                                    text: "image"
                                                    fontStyle: Tokens.font.icon.small
                                                    color: Colours.palette.m3primary
                                                }

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: artCard.modelData.name || "image"
                                                    font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                                                    color: Colours.palette.m3onSurface
                                                    elide: Text.ElideMiddle
                                                }

                                                StyledText {
                                                    visible: Boolean(artCard.modelData.sizeLabel)
                                                    text: artCard.modelData.sizeLabel || ""
                                                    font: Tokens.font.label.small
                                                    color: Colours.palette.m3onSurfaceVariant
                                                }

                                                IconButton {
                                                    icon: "open_in_new"
                                                    type: IconButton.Tonal
                                                    font: Tokens.font.icon.small
                                                    onClicked: AiChat.openArtifact(artCard.modelData.path)
                                                }

                                                IconButton {
                                                    icon: "content_copy"
                                                    type: IconButton.Text
                                                    font: Tokens.font.icon.small
                                                    onClicked: AiChat.copyText(artCard.modelData.path)
                                                }
                                            }
                                        }

                                        // Compact document card
                                        RowLayout {
                                            id: artRow

                                            visible: !artCard.isImage
                                            anchors.fill: parent
                                            anchors.margins: Tokens.padding.small
                                            spacing: Tokens.spacing.small

                                            MaterialIcon {
                                                text: artCard.modelData.format === "pdf" ? "picture_as_pdf" : "description"
                                                fontStyle: Tokens.font.icon.medium
                                                color: Colours.palette.m3primary
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 1

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: artCard.modelData.name || "artifact"
                                                    font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                                                    color: Colours.palette.m3onSurface
                                                    elide: Text.ElideRight
                                                }

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: artCard.modelData.path || ""
                                                    font: Tokens.font.label.small
                                                    color: Colours.palette.m3onSurfaceVariant
                                                    elide: Text.ElideMiddle
                                                }
                                            }

                                            IconButton {
                                                icon: "open_in_new"
                                                type: IconButton.Tonal
                                                font: Tokens.font.icon.small
                                                onClicked: AiChat.openArtifact(artCard.modelData.path)
                                            }

                                            IconButton {
                                                icon: "content_copy"
                                                type: IconButton.Text
                                                font: Tokens.font.icon.small
                                                onClicked: AiChat.copyText(artCard.modelData.path)
                                            }
                                        }

                                        Behavior on color {
                                            CAnim {}
                                        }
                                    }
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

                                // System Automation Tool Approval Card
                                StyledRect {
                                    id: approvalCard

                                    readonly property string cardStatus: msgWrap.modelData.toolCard?.status ?? "pending"

                                    visible: Boolean(msgWrap.modelData.toolCard)
                                    Layout.fillWidth: true
                                    implicitHeight: toolCol.implicitHeight + Tokens.padding.medium * 2
                                    radius: Tokens.rounding.medium
                                    color: Colours.tPalette.m3surfaceContainerHighest
                                    border.width: 1
                                    border.color: cardStatus === "approved" ? Colours.palette.m3primary : (cardStatus === "denied" ? Colours.tPalette.m3outlineVariant : Colours.palette.m3tertiary)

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
                                                color: approvalCard.cardStatus === "approved" ? Colours.palette.m3primary : Colours.palette.m3tertiary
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
                                                    text: (msgWrap.modelData.toolCard?.category ?? "ring 3").toUpperCase()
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
                                                visible: approvalCard.cardStatus === "pending"
                                                type: ButtonBase.Filled
                                                icon: "check"
                                                text: Tr.tr("Approve & Run")
                                                onClicked: AiChat.resolveToolCard(msgWrap.modelData.id, true)
                                            }

                                            IconTextButton {
                                                visible: approvalCard.cardStatus === "pending"
                                                type: ButtonBase.Tonal
                                                icon: "close"
                                                text: Tr.tr("Deny")
                                                onClicked: AiChat.resolveToolCard(msgWrap.modelData.id, false)
                                            }

                                            StyledText {
                                                visible: approvalCard.cardStatus !== "pending"
                                                text: approvalCard.cardStatus === "approved" ? Tr.tr("✓ Approved") : Tr.tr("✕ Denied")
                                                font: Tokens.font.label.builders.small.weight(Font.Medium).build()
                                                color: approvalCard.cardStatus === "approved" ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                                            }
                                        }
                                    }

                                    Behavior on border.color {
                                        CAnim {}
                                    }
                                }
                            }
                        }
                    }

                    NumberAnimation {
                        id: scrollAnim

                        target: messageList
                        property: "contentY"
                        duration: Tokens.anim.durations.expressiveFastSpatial
                        easing.type: Easing.OutCubic

                        onFinished: {
                            if (root.jumpToEndPending) {
                                root.jumpToEndPending = false;
                                messageList.positionViewAtEnd();
                            }
                        }
                    }

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                // Floating Go-to-Bottom button when scrolled away from latest message
                StyledRect {
                    id: scrollBottomBtn

                    readonly property bool shown: messageList.shown && !messageList.isNearBottom

                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: Tokens.padding.small
                    anchors.bottomMargin: Tokens.padding.small
                    z: 5

                    visible: opacity > 0.01
                    opacity: shown ? 1 : 0
                    scale: shown ? (scrollBottomHover.hovered ? 1.06 : 1.0) : 0.85
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: Tokens.rounding.full
                    color: scrollBottomHover.hovered ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHighest
                    border.width: 1
                    border.color: scrollBottomHover.hovered ? Colours.palette.m3primary : Colours.tPalette.m3outlineVariant

                    GlassRim {
                        z: 4
                        radius: parent.radius
                    }

                    HoverHandler {
                        id: scrollBottomHover
                    }

                    StateLayer {
                        radius: parent.radius
                        onClicked: root.jumpToBottom()
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "arrow_downward"
                        fontStyle: Tokens.font.icon.small
                        color: scrollBottomHover.hovered ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                    }

                    Behavior on opacity {
                        Anim {
                            type: Anim.FastEffects
                        }
                    }

                    Behavior on scale {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    Behavior on color {
                        CAnim {}
                    }
                }
            }

            // Smoothly animated transient status notice
            Item {
                readonly property bool hasNotice: AiChat.statusNotice.length > 0

                Layout.fillWidth: true
                implicitHeight: hasNotice ? noticeCard.implicitHeight : 0
                visible: implicitHeight > 0.5
                opacity: hasNotice ? 1 : 0
                clip: true

                StyledRect {
                    id: noticeCard

                    anchors.left: parent.left
                    anchors.right: parent.right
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

                Behavior on implicitHeight {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }

            // Smoothly animated Pending Attachments Strip (above composer)
            Item {
                readonly property bool hasAtts: AiChat.attachments.length > 0

                Layout.fillWidth: true
                implicitHeight: hasAtts ? attFlow.implicitHeight : 0
                visible: implicitHeight > 0.5
                opacity: hasAtts ? 1 : 0
                clip: true

                Flow {
                    id: attFlow

                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: Tokens.spacing.small

                    Repeater {
                        model: AiChat.attachments

                        StyledRect {
                            id: attChip

                            required property var modelData
                            property bool chipShown: false

                            implicitWidth: Math.min(attRow.implicitWidth + Tokens.padding.small * 2, 220)
                            implicitHeight: 32
                            radius: Tokens.rounding.medium
                            color: Colours.palette.m3secondaryContainer
                            border.width: 1
                            border.color: Colours.tPalette.m3outlineVariant
                            opacity: chipShown ? 1 : 0
                            scale: chipShown ? 1 : 0.85
                            Component.onCompleted: chipShown = true

                            Behavior on opacity {
                                Anim {
                                    type: Anim.FastEffects
                                }
                            }

                            Behavior on scale {
                                Anim {
                                    type: Anim.FastSpatial
                                }
                            }

                            RowLayout {
                                id: attRow

                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.small
                                anchors.rightMargin: 4
                                spacing: 6

                                Image {
                                    visible: attChip.modelData.kind === "image" && Boolean(attChip.modelData.path)
                                    source: attChip.modelData.path ? `file://${attChip.modelData.path}` : ""
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 40
                                    sourceSize.height: 40
                                }

                                MaterialIcon {
                                    visible: !(attChip.modelData.kind === "image" && Boolean(attChip.modelData.path))
                                    text: attChip.modelData.kind === "pdf" ? "picture_as_pdf" : (attChip.modelData.kind === "image" ? "image" : (attChip.modelData.kind === "text" ? "description" : "attach_file"))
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

                Behavior on implicitHeight {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }
    }

    // Invisible outside-click catcher (no dim/blur over the rest of the launcher)
    MouseArea {
        z: 18
        anchors.fill: parent
        visible: root.anyOverlayOpen
        onClicked: root.closePopovers()
    }

    // =========================================================================
    // MORPHING CARD 1: Model Pill <-> Compact Frosted Provider & Model Card
    // Morphs smoothly from the pill's exact position and size (never spans full screen)
    // =========================================================================
    StyledClippingRect {
        id: modelMorphCard

        readonly property real closedX: headerBar.x + headerRow.x + modelPillSlot.x
        readonly property real closedY: headerBar.y + headerRow.y + modelPillSlot.y
        readonly property real closedW: modelPillSlot.width
        readonly property real closedH: modelPillSlot.height
        readonly property real openW: Math.min(root.width - 16, 404)
        readonly property real openX: Math.min(Math.max(8, closedX), root.width - openW - 8)
        readonly property real openH: Math.min(root.height - closedY - 8, pickerCol.implicitHeight + Tokens.padding.small * 2 + 4)

        readonly property var quickChips: {
            if (root.pickerMode === "image")
                return AiChat.customImageGenModels;
            if (AiChat.provider === "ollama")
                return AiChat.ollamaModels;
            if (AiChat.provider !== "nvidia")
                return [];
            const seen = ({});
            const merged = [];
            for (const m of AiChat.customNvidiaModels) {
                if (!seen[m]) {
                    seen[m] = true;
                    merged.push(m);
                }
            }
            for (const c of AiChat.nvidiaCatalogModels) {
                if (!seen[c]) {
                    seen[c] = true;
                    merged.push(c);
                }
            }
            return merged;
        }

        function applyCustomInput(): void {
            const val = customModelField.text.trim();
            if (!val)
                return;
            if (root.pickerMode === "image")
                AiChat.setImageGenModel(val);
            else
                AiChat.setModelForProvider(AiChat.provider, val);
            root.showModelPicker = false;
            root.composer.forceActiveFocus();
        }

        z: root.showModelPicker ? 26 : 20
        x: root.showModelPicker ? openX : closedX
        y: closedY
        width: root.showModelPicker ? openW : closedW
        height: root.showModelPicker ? openH : closedH
        radius: root.showModelPicker ? Tokens.rounding.large : closedH / 2
        color: "transparent"
        visible: opacity > 0.01
        opacity: 1
        scale: !root.showModelPicker && pillHover.hovered ? 1.015 : 1

        // Frosted blur of underlying chat when expanded
        MultiEffect {
            anchors.fill: parent
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            blurMultiplier: 1.2
            visible: !GameMode.enabled && (root.showModelPicker || modelMorphCard.width > modelMorphCard.closedW + 4)

            source: ShaderEffectSource {
                sourceItem: chatBackdropLayer
                sourceRect: Qt.rect(modelMorphCard.x, modelMorphCard.y, modelMorphCard.width, modelMorphCard.height)
            }
        }

        // Slightly translucent frosted glass surface tint
        StyledRect {
            anchors.fill: parent
            radius: modelMorphCard.radius
            color: root.showModelPicker ? Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.72) : Colours.tPalette.m3surfaceContainerHighest
            border.width: root.showModelPicker ? 1 : 0
            border.color: Colours.tPalette.m3outlineVariant

            GlassRim {
                z: 4
                radius: parent.radius
                visible: root.showModelPicker
            }

            Behavior on color {
                CAnim {}
            }
        }

        // Closed Pill Face
        Item {
            anchors.fill: parent
            visible: opacity > 0.01
            opacity: root.showModelPicker ? 0 : 1

            HoverHandler {
                id: pillHover
            }

            StateLayer {
                radius: modelMorphCard.radius
                color: Colours.palette.m3onSurface
                onClicked: {
                    root.showKeysDrawer = false;
                    root.showHistoryDrawer = false;
                    root.showMenuDrawer = false;
                    root.pickerMode = "chat";
                    root.showModelPicker = true;
                    customModelField.text = AiChat.model;
                    AiChat.refreshModels();
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.medium
                anchors.rightMargin: Tokens.padding.small
                spacing: 6

                StyledRect {
                    id: statusDot

                    implicitWidth: 7
                    implicitHeight: 7
                    radius: 4
                    color: {
                        if (AiChat.provider === "ollama")
                            return AiChat.ollamaOnline ? Colours.palette.m3tertiary : Colours.palette.m3error;
                        const k = AiChat.keyStatus[AiChat.provider]?.configured ?? false;
                        return k ? Colours.palette.m3tertiary : Colours.palette.m3error;
                    }

                    SequentialAnimation on opacity {
                        running: AiChat.streaming
                        loops: Animation.Infinite
                        onStopped: statusDot.opacity = 1

                        Anim {
                            from: 1
                            to: 0.35
                            duration: 450
                            type: Anim.FastEffects
                        }
                        Anim {
                            from: 0.35
                            to: 1
                            duration: 450
                            type: Anim.FastEffects
                        }
                    }

                    Behavior on color {
                        CAnim {}
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: `${AiChat.activeProviderLabel} · ${AiChat.activeModelShort}`
                    font: Tokens.font.label.builders.small.weight(Font.Medium).build()
                    color: Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                MaterialIcon {
                    text: "expand_more"
                    fontStyle: Tokens.font.icon.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        // Expanded Compact Picker Face
        VerticalFadeFlickable {
            id: pickerFlick

            anchors.fill: parent
            anchors.margins: Tokens.padding.small + 2
            contentHeight: pickerCol.implicitHeight
            clip: true
            visible: opacity > 0.01
            opacity: root.showModelPicker ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            ColumnLayout {
                id: pickerCol

                width: pickerFlick.width
                spacing: 6

                // Compact header with Chat / Image Gen segmented switch
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    StyledRect {
                        implicitWidth: modeTabRow.implicitWidth + 6
                        implicitHeight: 28
                        radius: Tokens.rounding.full
                        color: Colours.tPalette.m3surfaceContainer

                        RowLayout {
                            id: modeTabRow

                            anchors.centerIn: parent
                            spacing: 2

                            StyledRect {
                                implicitWidth: chatTabRow.implicitWidth + 16
                                implicitHeight: 22
                                radius: Tokens.rounding.full
                                color: root.pickerMode === "chat" ? Colours.palette.m3primaryContainer : "transparent"

                                StateLayer {
                                    radius: parent.radius
                                    onClicked: {
                                        root.pickerMode = "chat";
                                        customModelField.text = AiChat.model;
                                    }
                                }

                                RowLayout {
                                    id: chatTabRow

                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialIcon {
                                        text: "auto_awesome"
                                        fontStyle: Tokens.font.icon.small
                                        fill: root.pickerMode === "chat" ? 1 : 0
                                        color: root.pickerMode === "chat" ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                    }

                                    StyledText {
                                        text: Tr.tr("Chat / Agent")
                                        font: Tokens.font.label.small
                                        color: root.pickerMode === "chat" ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                    }
                                }

                                Behavior on color {
                                    CAnim {}
                                }
                            }

                            StyledRect {
                                implicitWidth: imgTabRow.implicitWidth + 16
                                implicitHeight: 22
                                radius: Tokens.rounding.full
                                color: root.pickerMode === "image" ? Colours.palette.m3primaryContainer : "transparent"

                                StateLayer {
                                    radius: parent.radius
                                    onClicked: {
                                        root.pickerMode = "image";
                                        customModelField.text = AiChat.imageGenModel;
                                    }
                                }

                                RowLayout {
                                    id: imgTabRow

                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialIcon {
                                        text: "image"
                                        fontStyle: Tokens.font.icon.small
                                        fill: root.pickerMode === "image" ? 1 : 0
                                        color: root.pickerMode === "image" ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                    }

                                    StyledText {
                                        text: Tr.tr("Image Gen")
                                        font: Tokens.font.label.small
                                        color: root.pickerMode === "image" ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                    }
                                }

                                Behavior on color {
                                    CAnim {}
                                }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledRect {
                        visible: root.pickerMode === "chat" && AiChat.provider === "nvidia" && (AiChat.keyStatus.nvidia?.configured ?? false)
                        implicitWidth: fetchRow.implicitWidth + 14
                        implicitHeight: 26
                        radius: Tokens.rounding.full
                        color: Colours.tPalette.m3surfaceContainer

                        StateLayer {
                            radius: parent.radius
                            onClicked: AiChat.fetchNvidiaCatalog()
                        }

                        RowLayout {
                            id: fetchRow

                            anchors.centerIn: parent
                            spacing: 4

                            MaterialIcon {
                                text: "cloud_sync"
                                fontStyle: Tokens.font.icon.small
                                color: Colours.palette.m3primary
                            }

                            StyledText {
                                text: AiChat.fetchingNvidiaModels ? Tr.tr("Loading…") : Tr.tr("Fetch NIM")
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onSurface
                            }
                        }
                    }

                    StyledRect {
                        implicitWidth: 26
                        implicitHeight: 26
                        radius: 13
                        color: "transparent"

                        StateLayer {
                            radius: parent.radius
                            onClicked: AiChat.refreshModels()
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "refresh"
                            fontStyle: Tokens.font.icon.small
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }

                    StyledRect {
                        implicitWidth: 26
                        implicitHeight: 26
                        radius: 13
                        color: "transparent"

                        StateLayer {
                            radius: parent.radius
                            onClicked: {
                                root.showModelPicker = false;
                                root.composer.forceActiveFocus();
                            }
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "close"
                            fontStyle: Tokens.font.icon.small
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }
                }

                // Clean inline model ID input (no overlapping outlined label)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    InlinePillInput {
                        id: customModelField

                        Layout.fillWidth: true
                        text: root.pickerMode === "image" ? AiChat.imageGenModel : AiChat.model
                        placeholderText: root.pickerMode === "image" ? Tr.tr("Cloudflare @cf/... or NVIDIA model ID…") : Tr.tr("Enter model ID…")
                        onAccepted: modelMorphCard.applyCustomInput()
                    }

                    StyledRect {
                        implicitWidth: useBtnText.implicitWidth + 22
                        implicitHeight: 32
                        radius: Tokens.rounding.full
                        color: customModelField.text.trim().length > 0 ? Colours.palette.m3primary : Colours.tPalette.m3surfaceContainer

                        StateLayer {
                            radius: parent.radius
                            disabled: customModelField.text.trim().length === 0
                            color: Colours.palette.m3onPrimary
                            onClicked: modelMorphCard.applyCustomInput()
                        }

                        StyledText {
                            id: useBtnText

                            anchors.centerIn: parent
                            text: Tr.tr("Use")
                            font: Tokens.font.label.builders.small.weight(Font.DemiBold).build()
                            color: customModelField.text.trim().length > 0 ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                        }
                    }
                }

                // Compact Provider Rows (Chat / Agent mode)
                ColumnLayout {
                    visible: root.pickerMode === "chat"
                    Layout.fillWidth: true
                    spacing: 3

                    Repeater {
                        model: AiChat.providerPresets

                        StyledRect {
                            id: presetRow

                            required property var modelData
                            readonly property bool selected: AiChat.provider === modelData.id

                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: Tokens.rounding.medium
                            color: selected ? Colours.palette.m3primaryContainer : "transparent"

                            StateLayer {
                                radius: parent.radius
                                color: presetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                onClicked: {
                                    AiChat.selectProvider(presetRow.modelData.id);
                                    customModelField.text = AiChat.model;
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 8
                                spacing: 8

                                StyledRect {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    radius: 7
                                    color: presetRow.selected ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.14) : Colours.tPalette.m3surfaceContainer

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: presetRow.modelData.icon
                                        fontStyle: Tokens.font.icon.small
                                        fill: presetRow.selected ? 1 : 0
                                        color: presetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3primary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: -1

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: presetRow.modelData.label
                                        font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                                        color: presetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: presetRow.modelData.defaultModel
                                        font: Tokens.font.label.small
                                        color: presetRow.selected ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.78) : Colours.palette.m3onSurfaceVariant
                                        elide: Text.ElideMiddle
                                    }
                                }

                                StyledRect {
                                    implicitWidth: badgeLabel.implicitWidth + 14
                                    implicitHeight: 20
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

                            Behavior on color {
                                CAnim {}
                            }
                        }
                    }
                }

                // Companion Image Gen Presets (Image Gen mode)
                ColumnLayout {
                    visible: root.pickerMode === "image"
                    Layout.fillWidth: true
                    spacing: 3

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.bottomMargin: 2
                        text: Tr.tr("Companion image model · 10k free Neurons/day on Cloudflare")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                    }

                    Repeater {
                        model: AiChat.imageGenPresets

                        StyledRect {
                            id: imgPresetRow

                            required property var modelData
                            readonly property bool selected: AiChat.imageGenModel === modelData.id

                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: Tokens.rounding.medium
                            color: selected ? Colours.palette.m3primaryContainer : "transparent"

                            StateLayer {
                                radius: parent.radius
                                color: imgPresetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                onClicked: {
                                    AiChat.setImageGenModel(imgPresetRow.modelData.id);
                                    customModelField.text = imgPresetRow.modelData.id;
                                    root.showModelPicker = false;
                                    root.composer.forceActiveFocus();
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 8
                                spacing: 8

                                StyledRect {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    radius: 7
                                    color: imgPresetRow.selected ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.14) : Colours.tPalette.m3surfaceContainer

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: imgPresetRow.modelData.icon
                                        fontStyle: Tokens.font.icon.small
                                        fill: imgPresetRow.selected ? 1 : 0
                                        color: imgPresetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3primary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: -1

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: imgPresetRow.modelData.label
                                        font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                                        color: imgPresetRow.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: imgPresetRow.modelData.subtitle
                                        font: Tokens.font.label.small
                                        color: imgPresetRow.selected ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.78) : Colours.palette.m3onSurfaceVariant
                                        elide: Text.ElideRight
                                    }
                                }

                                StyledRect {
                                    implicitWidth: imgBadgeLabel.implicitWidth + 14
                                    implicitHeight: 20
                                    radius: Tokens.rounding.full
                                    color: imgPresetRow.modelData.isLive ? Colours.palette.m3tertiaryContainer : Colours.tPalette.m3surfaceContainerHighest

                                    StyledText {
                                        id: imgBadgeLabel

                                        anchors.centerIn: parent
                                        text: imgPresetRow.modelData.badge
                                        font: Tokens.font.label.small
                                        color: imgPresetRow.modelData.isLive ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                    }
                                }
                            }

                            Behavior on color {
                                CAnim {}
                            }
                        }
                    }
                }

                // Compact single-row scrollable quick model chips (keeps popup compact)
                ListView {
                    visible: modelMorphCard.quickChips.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    implicitHeight: 26
                    orientation: ListView.Horizontal
                    spacing: 6
                    clip: true
                    model: modelMorphCard.quickChips

                    delegate: StyledRect {
                        id: quickChip

                        required property string modelData
                        readonly property bool active: root.pickerMode === "image" ? AiChat.imageGenModel === modelData : AiChat.model === modelData
                        readonly property string shortName: modelData.split("/").pop()

                        implicitWidth: Math.min(quickChipLabel.implicitWidth + 20, 190)
                        height: 26
                        radius: Tokens.rounding.full
                        color: active ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
                        border.width: 1
                        border.color: active ? Colours.palette.m3secondary : Colours.tPalette.m3outlineVariant

                        StateLayer {
                            radius: parent.radius
                            onClicked: {
                                if (root.pickerMode === "image")
                                    AiChat.setImageGenModel(quickChip.modelData);
                                else
                                    AiChat.setModelForProvider(AiChat.provider, quickChip.modelData);
                                customModelField.text = quickChip.modelData;
                                root.showModelPicker = false;
                                root.composer.forceActiveFocus();
                            }
                        }

                        StyledText {
                            id: quickChipLabel

                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            text: quickChip.shortName
                            font: Tokens.font.label.small
                            color: quickChip.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideMiddle
                            horizontalAlignment: Text.AlignHCenter
                        }

                        Behavior on color {
                            CAnim {}
                        }
                    }
                }
            }
        }

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on y {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on radius {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }
    }

    // =========================================================================
    // MORPHING CARD 2: Menu Button <-> Compact Collapsible Actions Menu
    // Houses New Chat, Chat History, Clear Chat, Cloud API Keys, Nexus Settings
    // =========================================================================
    StyledClippingRect {
        id: menuMorphCard

        readonly property real closedX: headerBar.x + headerRow.x + menuBtnSlot.x
        readonly property real closedY: headerBar.y + headerRow.y + menuBtnSlot.y
        readonly property real closedW: menuBtnSlot.width
        readonly property real closedH: menuBtnSlot.height
        readonly property real openW: 224
        readonly property real openX: Math.max(8, Math.min(closedX + closedW - openW, root.width - openW - 8))
        readonly property real openH: menuCol.implicitHeight + Tokens.padding.small * 2

        z: root.showMenuDrawer ? 26 : 20
        x: root.showMenuDrawer ? openX : closedX
        y: closedY
        width: root.showMenuDrawer ? openW : closedW
        height: root.showMenuDrawer ? openH : closedH
        radius: root.showMenuDrawer ? Tokens.rounding.large : closedH / 2
        color: "transparent"
        visible: opacity > 0.01
        opacity: (root.showKeysDrawer || root.showHistoryDrawer) ? 0 : 1
        scale: !root.showMenuDrawer && menuBtnHover.hovered ? 1.06 : 1

        MultiEffect {
            anchors.fill: parent
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            blurMultiplier: 1.2
            visible: !GameMode.enabled && (root.showMenuDrawer || menuMorphCard.width > menuMorphCard.closedW + 4)

            source: ShaderEffectSource {
                sourceItem: chatBackdropLayer
                sourceRect: Qt.rect(menuMorphCard.x, menuMorphCard.y, menuMorphCard.width, menuMorphCard.height)
            }
        }

        StyledRect {
            anchors.fill: parent
            radius: menuMorphCard.radius
            color: root.showMenuDrawer ? Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.72) : Colours.tPalette.m3surfaceContainerHighest
            border.width: root.showMenuDrawer ? 1 : 0
            border.color: Colours.tPalette.m3outlineVariant

            GlassRim {
                z: 4
                radius: parent.radius
                visible: root.showMenuDrawer
            }

            Behavior on color {
                CAnim {}
            }
        }

        // Closed Menu Button Face
        Item {
            anchors.fill: parent
            visible: opacity > 0.01
            opacity: root.showMenuDrawer ? 0 : 1

            HoverHandler {
                id: menuBtnHover
            }

            StateLayer {
                radius: menuMorphCard.radius
                color: Colours.palette.m3onSurface
                onClicked: {
                    root.showModelPicker = false;
                    root.showKeysDrawer = false;
                    root.showHistoryDrawer = false;
                    root.showMenuDrawer = true;
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: "more_vert"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurface
            }

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        // Expanded Collapsible Actions Menu
        ColumnLayout {
            id: menuCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.small
            spacing: 2
            visible: opacity > 0.01
            opacity: root.showMenuDrawer ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Repeater {
                model: [
                    {
                        id: "new",
                        icon: "edit_square",
                        label: Tr.tr("New chat"),
                        badge: "",
                        enabled: true
                    },
                    {
                        id: "history",
                        icon: "history",
                        label: Tr.tr("Chat history"),
                        badge: AiChat.chats.length > 0 ? `${AiChat.chats.length}` : "",
                        enabled: true
                    },
                    {
                        id: "clear",
                        icon: "delete_sweep",
                        label: Tr.tr("Clear chat"),
                        badge: "",
                        enabled: AiChat.messages.length > 0 || AiChat.attachments.length > 0
                    },
                    {
                        id: "keys",
                        icon: "key",
                        label: Tr.tr("Cloud API keys"),
                        badge: "",
                        enabled: true
                    },
                    {
                        id: "settings",
                        icon: "tune",
                        label: Tr.tr("AI & automation settings"),
                        badge: "",
                        enabled: true
                    }
                ]

                StyledRect {
                    id: menuRowItem

                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Tokens.rounding.medium
                    color: "transparent"
                    opacity: modelData.enabled ? 1 : 0.42

                    HoverHandler {
                        id: menuRowHover
                    }

                    StateLayer {
                        radius: parent.radius
                        disabled: !menuRowItem.modelData.enabled
                        onClicked: {
                            root.showMenuDrawer = false;
                            const actionId = menuRowItem.modelData.id;
                            if (actionId === "new") {
                                AiChat.newChat();
                                root.composer.forceActiveFocus();
                            } else if (actionId === "history") {
                                root.showHistoryDrawer = true;
                            } else if (actionId === "clear") {
                                AiChat.clearChat();
                                root.composer.forceActiveFocus();
                            } else if (actionId === "keys") {
                                root.showKeysDrawer = true;
                            } else if (actionId === "settings") {
                                root.openNexusAiSettings();
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 8
                        spacing: 8

                        StyledRect {
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: 24
                            radius: 7
                            color: menuRowHover.hovered && menuRowItem.modelData.enabled ? Colours.palette.m3primaryContainer : Qt.alpha(Colours.palette.m3primary, 0.14)
                            scale: menuRowHover.hovered && menuRowItem.modelData.enabled ? 1.06 : 1

                            Behavior on color {
                                CAnim {}
                            }

                            Behavior on scale {
                                Anim {
                                    type: Anim.FastSpatial
                                }
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: menuRowItem.modelData.icon
                                fontStyle: Tokens.font.icon.small
                                color: menuRowHover.hovered && menuRowItem.modelData.enabled ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3primary
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: menuRowItem.modelData.label
                            font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                            color: Colours.palette.m3onSurface
                            elide: Text.ElideRight
                        }

                        StyledRect {
                            visible: menuRowItem.modelData.badge.length > 0
                            implicitWidth: menuBadgeTxt.implicitWidth + 12
                            implicitHeight: 18
                            radius: Tokens.rounding.full
                            color: Colours.tPalette.m3surfaceContainer

                            StyledText {
                                id: menuBadgeTxt

                                anchors.centerIn: parent
                                text: menuRowItem.modelData.badge
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onSurfaceVariant
                            }
                        }
                    }
                }
            }
        }

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on y {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on radius {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }
    }

    // =========================================================================
    // MORPHING CARD 3: Cloud API Keys Panel (morphs out of menuBtnSlot)
    // =========================================================================
    StyledClippingRect {
        id: keysMorphCard

        readonly property real closedX: headerBar.x + headerRow.x + menuBtnSlot.x
        readonly property real closedY: headerBar.y + headerRow.y + menuBtnSlot.y
        readonly property real closedW: menuBtnSlot.width
        readonly property real closedH: menuBtnSlot.height
        readonly property real openW: Math.min(root.width - 16, 408)
        readonly property real openX: Math.max(8, Math.min(closedX + closedW - openW, root.width - openW - 8))
        readonly property real openH: keysCol.implicitHeight + (Tokens.padding.small + 2) * 2

        z: root.showKeysDrawer ? 26 : 22
        x: root.showKeysDrawer ? openX : closedX
        y: closedY
        width: root.showKeysDrawer ? openW : closedW
        height: root.showKeysDrawer ? openH : closedH
        radius: root.showKeysDrawer ? Tokens.rounding.large : closedH / 2
        color: "transparent"
        visible: opacity > 0.01
        opacity: root.showKeysDrawer ? 1 : 0

        // Frosted blur of underlying chat when expanded
        MultiEffect {
            anchors.fill: parent
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            blurMultiplier: 1.2
            visible: !GameMode.enabled && (root.showKeysDrawer || keysMorphCard.width > keysMorphCard.closedW + 4)

            source: ShaderEffectSource {
                sourceItem: chatBackdropLayer
                sourceRect: Qt.rect(keysMorphCard.x, keysMorphCard.y, keysMorphCard.width, keysMorphCard.height)
            }
        }

        StyledRect {
            anchors.fill: parent
            radius: keysMorphCard.radius
            color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.72)
            border.width: root.showKeysDrawer ? 1 : 0
            border.color: Colours.tPalette.m3outlineVariant

            GlassRim {
                z: 4
                radius: parent.radius
                visible: root.showKeysDrawer
            }
        }

        // Expanded API Keys Face
        ColumnLayout {
            id: keysCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.small + 2
            spacing: 6
            visible: opacity > 0.01
            opacity: root.showKeysDrawer ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                StyledRect {
                    implicitWidth: 24
                    implicitHeight: 24
                    radius: 7
                    color: Qt.alpha(Colours.palette.m3primary, 0.14)

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "key"
                        fontStyle: Tokens.font.icon.small
                        color: Colours.palette.m3primary
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Cloud API Keys")
                    font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                    color: Colours.palette.m3onSurface
                }

                StyledRect {
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 13
                    color: "transparent"

                    StateLayer {
                        radius: parent.radius
                        onClicked: {
                            root.showKeysDrawer = false;
                            root.composer.forceActiveFocus();
                        }
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "close"
                        fontStyle: Tokens.font.icon.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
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
                label: "Gemini"
                providerId: "gemini"
                placeholder: "AIza..."
                configured: AiChat.keyStatus.gemini?.configured ?? false
                hint: AiChat.keyStatus.gemini?.hint ?? ""
            }

            KeyRow {
                label: "CF Account"
                providerId: "cloudflare_account"
                placeholder: "32-char Account ID"
                inputEchoMode: TextInput.Normal
                configured: AiChat.keyStatus.cloudflare_account?.configured ?? false
                hint: AiChat.keyStatus.cloudflare_account?.hint ?? ""
            }

            KeyRow {
                label: "CF AI Token"
                providerId: "cloudflare"
                placeholder: "Workers AI Token"
                configured: AiChat.keyStatus.cloudflare?.configured ?? false
                hint: AiChat.keyStatus.cloudflare?.hint ?? ""
            }
        }

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on y {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on radius {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }
    }

    // =========================================================================
    // MORPHING CARD 4: Frosted Chat History Drawer (morphs out of menuBtnSlot)
    // =========================================================================
    StyledClippingRect {
        id: historyMorphCard

        readonly property real closedX: headerBar.x + headerRow.x + menuBtnSlot.x
        readonly property real closedY: headerBar.y + headerRow.y + menuBtnSlot.y
        readonly property real closedW: menuBtnSlot.width
        readonly property real closedH: menuBtnSlot.height
        readonly property real openW: Math.min(root.width - 16, 404)
        readonly property real openX: Math.max(8, Math.min(closedX + closedW - openW, root.width - openW - 8))
        readonly property real openH: Math.min(root.height - closedY - 8, historyHeaderRow.implicitHeight + Math.min(240, Math.max(68, historyListCol.implicitHeight)) + (Tokens.padding.small + 2) * 2 + 8)

        z: root.showHistoryDrawer ? 26 : 22
        x: root.showHistoryDrawer ? openX : closedX
        y: closedY
        width: root.showHistoryDrawer ? openW : closedW
        height: root.showHistoryDrawer ? openH : closedH
        radius: root.showHistoryDrawer ? Tokens.rounding.large : closedH / 2
        color: "transparent"
        visible: opacity > 0.01
        opacity: root.showHistoryDrawer ? 1 : 0

        MultiEffect {
            anchors.fill: parent
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            blurMultiplier: 1.2
            visible: !GameMode.enabled && (root.showHistoryDrawer || historyMorphCard.width > historyMorphCard.closedW + 4)

            source: ShaderEffectSource {
                sourceItem: chatBackdropLayer
                sourceRect: Qt.rect(historyMorphCard.x, historyMorphCard.y, historyMorphCard.width, historyMorphCard.height)
            }
        }

        StyledRect {
            anchors.fill: parent
            radius: historyMorphCard.radius
            color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.72)
            border.width: root.showHistoryDrawer ? 1 : 0
            border.color: Colours.tPalette.m3outlineVariant

            GlassRim {
                z: 4
                radius: parent.radius
                visible: root.showHistoryDrawer
            }
        }

        // Expanded Chat History Face
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.small + 2
            spacing: 6
            visible: opacity > 0.01
            opacity: root.showHistoryDrawer ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            RowLayout {
                id: historyHeaderRow

                Layout.fillWidth: true
                spacing: 6

                StyledRect {
                    implicitWidth: 24
                    implicitHeight: 24
                    radius: 7
                    color: Qt.alpha(Colours.palette.m3primary, 0.14)

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "history"
                        fontStyle: Tokens.font.icon.small
                        color: Colours.palette.m3primary
                    }
                }

                StyledText {
                    text: Tr.tr("Chat History")
                    font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                    color: Colours.palette.m3onSurface
                }

                StyledRect {
                    implicitWidth: countTxt.implicitWidth + 12
                    implicitHeight: 18
                    radius: Tokens.rounding.full
                    color: Colours.tPalette.m3surfaceContainer

                    StyledText {
                        id: countTxt

                        anchors.centerIn: parent
                        text: `${AiChat.chats.length}`
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledRect {
                    implicitWidth: newChatPillRow.implicitWidth + 14
                    implicitHeight: 26
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3primaryContainer

                    StateLayer {
                        radius: parent.radius
                        onClicked: {
                            AiChat.newChat();
                            root.showHistoryDrawer = false;
                            root.composer.forceActiveFocus();
                        }
                    }

                    RowLayout {
                        id: newChatPillRow

                        anchors.centerIn: parent
                        spacing: 4

                        MaterialIcon {
                            text: "add"
                            fontStyle: Tokens.font.icon.small
                            color: Colours.palette.m3onPrimaryContainer
                        }

                        StyledText {
                            text: Tr.tr("New")
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onPrimaryContainer
                        }
                    }
                }

                StyledRect {
                    visible: AiChat.chats.length > 0
                    implicitWidth: clearAllTxt.implicitWidth + 14
                    implicitHeight: 26
                    radius: Tokens.rounding.full
                    color: Qt.alpha(Colours.palette.m3error, 0.14)

                    StateLayer {
                        radius: parent.radius
                        onClicked: AiChat.deleteAllChats()
                    }

                    StyledText {
                        id: clearAllTxt

                        anchors.centerIn: parent
                        text: Tr.tr("Delete All")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3error
                    }
                }

                StyledRect {
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 13
                    color: "transparent"

                    StateLayer {
                        radius: parent.radius
                        onClicked: {
                            root.showHistoryDrawer = false;
                            root.composer.forceActiveFocus();
                        }
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "close"
                        fontStyle: Tokens.font.icon.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }

            VerticalFadeFlickable {
                id: historyFlick

                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: historyListCol.implicitHeight
                clip: true

                ColumnLayout {
                    id: historyListCol

                    width: historyFlick.width
                    spacing: 4

                    StyledText {
                        visible: AiChat.chats.length === 0
                        Layout.fillWidth: true
                        Layout.topMargin: 16
                        Layout.bottomMargin: 16
                        horizontalAlignment: Text.AlignHCenter
                        text: Tr.tr("No saved chats yet. Start a conversation!")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    Repeater {
                        model: AiChat.chats

                        StyledRect {
                            id: chatHistRow

                            required property var modelData
                            readonly property bool active: AiChat.activeChatId === modelData.id
                            readonly property int msgCount: Array.isArray(modelData.messages) ? modelData.messages.length : 0

                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: Tokens.rounding.medium
                            color: active ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainer

                            StateLayer {
                                radius: parent.radius
                                color: chatHistRow.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                onClicked: {
                                    AiChat.loadChat(chatHistRow.modelData.id);
                                    root.showHistoryDrawer = false;
                                    root.composer.forceActiveFocus();
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 6
                                spacing: 8

                                StyledRect {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    radius: 7
                                    color: chatHistRow.active ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.14) : Colours.tPalette.m3surfaceContainerHigh

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: chatHistRow.active ? "chat_bubble" : "forum"
                                        fontStyle: Tokens.font.icon.small
                                        fill: chatHistRow.active ? 1 : 0
                                        color: chatHistRow.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3primary
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: -1

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: chatHistRow.modelData.title || Tr.tr("New chat")
                                        font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                                        color: chatHistRow.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: `${chatHistRow.msgCount} msgs · ${AiChat.formatChatTime(chatHistRow.modelData.updatedAt)}`
                                        font: Tokens.font.label.small
                                        color: chatHistRow.active ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.78) : Colours.palette.m3onSurfaceVariant
                                        elide: Text.ElideRight
                                    }
                                }

                                StyledRect {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    radius: 13
                                    color: "transparent"
                                    opacity: chatHistRow.msgCount > 0 ? 1 : 0.35

                                    StateLayer {
                                        radius: parent.radius
                                        disabled: chatHistRow.msgCount === 0
                                        onClicked: AiChat.clearChatHistory(chatHistRow.modelData.id)
                                    }

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: "cleaning_services"
                                        fontStyle: Tokens.font.icon.small
                                        color: chatHistRow.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                                    }
                                }

                                StyledRect {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    radius: 13
                                    color: "transparent"

                                    StateLayer {
                                        radius: parent.radius
                                        onClicked: AiChat.deleteChat(chatHistRow.modelData.id)
                                    }

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: "delete_outline"
                                        fontStyle: Tokens.font.icon.small
                                        color: chatHistRow.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3error
                                    }
                                }
                            }

                            Behavior on color {
                                CAnim {}
                            }
                        }
                    }
                }
            }
        }

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on y {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on radius {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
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
        property int inputEchoMode: TextInput.Password

        Layout.fillWidth: true
        spacing: 6

        StyledText {
            Layout.preferredWidth: 82
            text: keyRowRoot.label
            font: Tokens.font.label.builders.small.weight(Font.Medium).build()
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        InlinePillInput {
            id: keyInput

            Layout.fillWidth: true
            echoMode: keyRowRoot.inputEchoMode
            placeholderText: keyRowRoot.configured ? Tr.tr("Saved (%1)").arg(keyRowRoot.hint) : keyRowRoot.placeholder
            onAccepted: {
                if (text.trim()) {
                    AiChat.saveApiKey(keyRowRoot.providerId, text.trim());
                    text = "";
                }
            }
        }

        StyledRect {
            readonly property bool canAct: keyInput.text.trim().length > 0 || keyRowRoot.configured

            implicitWidth: keyBtnTxt.implicitWidth + 18
            implicitHeight: 32
            radius: Tokens.rounding.full
            color: keyInput.text.trim().length > 0 ? Colours.palette.m3primary : Colours.tPalette.m3surfaceContainer

            StateLayer {
                radius: parent.radius
                disabled: !parent.canAct
                onClicked: {
                    AiChat.saveApiKey(keyRowRoot.providerId, keyInput.text.trim());
                    keyInput.text = "";
                }
            }

            StyledText {
                id: keyBtnTxt

                anchors.centerIn: parent
                text: keyInput.text.trim() ? Tr.tr("Save") : (keyRowRoot.configured ? Tr.tr("Clear") : Tr.tr("Save"))
                font: Tokens.font.label.small
                color: keyInput.text.trim().length > 0 ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
            }
        }
    }
}
