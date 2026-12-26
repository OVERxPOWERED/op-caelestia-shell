pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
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
    required property var launcher

    property bool showModelPicker: false
    property bool showKeysDrawer: false
    property bool showHistoryDrawer: false
    property bool showMenuDrawer: false
    property string pickerMode: "chat" // "chat" | "image"

    readonly property bool anyOverlayOpen: showModelPicker || showKeysDrawer || showHistoryDrawer || showMenuDrawer || launcher.showAttachMenu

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
            subtitle: Tr.tr("Describe what is on it right now"),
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
        if (anyOverlayOpen) {
            launcher.showAttachMenu = false;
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
        // positionViewAtEnd leaves out the bottom margin, which would keep the edge fade on the last message
        if (messageList.contentHeight > messageList.height)
            messageList.contentY = messageList.originY + messageList.contentHeight - messageList.height + messageList.bottomMargin;
    }

    function jumpToBottom(): void {
        if (messageList.count === 0)
            return;
        root.jumpToEndPending = true;
        messageList.followEnd = true;
        const minY = messageList.originY;
        const maxY = minY + Math.max(0, messageList.contentHeight - messageList.height);
        scrollAnim.to = maxY;
        scrollAnim.restart();
    }

    function smoothScrollTo(targetY: real): void {
        if (messageList.count === 0)
            return;
        root.jumpToEndPending = false;
        messageList.followEnd = false;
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
            messageList.followEnd = true;
            Qt.callLater(root.scrollToBottom);
        }

        function onStreamUpdated(): void {
            if (messageList.followEnd || messageList.isNearBottom)
                Qt.callLater(root.scrollToBottom);
        }

        target: AiChat
    }

    // While a pop-up is open the sharp chat is cut out from under it, so its glass is clear
    Item {
        anchors.fill: parent
        layer.enabled: menus.cutting && !GameMode.enabled
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            maskEnabled: true
            maskInverted: true
            maskThresholdMin: 0.5
            maskSpreadAtMin: 0.2
            maskSource: menus.holes
        }

        Item {
            id: chatBackdropLayer

            anchors.fill: parent

            ColumnLayout {
                id: mainCol

                anchors.fill: parent
                spacing: Tokens.spacing.small

                // Top compact header bar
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

                        StyledRect {
                            id: modelPill

                            Layout.maximumWidth: 320
                            implicitWidth: pillRow.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: 32
                            radius: height / 2
                            color: root.showModelPicker ? Qt.alpha(Colours.palette.m3primary, 0.22) : Colours.tPalette.m3surfaceContainerHighest

                            StateLayer {
                                radius: parent.radius
                                onClicked: {
                                    root.closePopovers();
                                    root.pickerMode = "chat";
                                    root.showModelPicker = true;
                                    AiChat.refreshModels();
                                }
                            }

                            RowLayout {
                                id: pillRow

                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.medium
                                anchors.rightMargin: Tokens.padding.medium
                                spacing: 6

                                StyledRect {
                                    id: statusDot

                                    readonly property bool ready: AiChat.provider === "ollama" ? AiChat.ollamaOnline : (AiChat.keyStatus[AiChat.provider]?.configured ?? false)

                                    implicitWidth: 7
                                    implicitHeight: 7
                                    radius: 4
                                    color: ready ? Colours.palette.m3tertiary : Colours.palette.m3error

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
                                    rotation: root.showModelPicker ? 180 : 0

                                    Behavior on rotation {
                                        Anim {
                                            type: Anim.FastSpatial
                                        }
                                    }
                                }
                            }

                            Behavior on color {
                                CAnim {}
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

                        IconButton {
                            icon: "more_vert"
                            type: root.showMenuDrawer || root.showHistoryDrawer || root.showKeysDrawer ? IconButton.Filled : IconButton.Tonal
                            font: Tokens.font.icon.small
                            onClicked: {
                                root.closePopovers();
                                root.showMenuDrawer = true;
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
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Tr.tr("Caelestia AI")
                                font: Tokens.font.title.small
                                color: Colours.palette.m3onSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: Tr.tr("Ask anything, or start with one of these")
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onSurfaceVariant
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            uniformCellWidths: true
                            columnSpacing: Tokens.spacing.small
                            rowSpacing: Tokens.spacing.small

                            Repeater {
                                model: root.starterPrompts

                                StyledRect {
                                    id: starterCard

                                    required property var modelData

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    implicitHeight: starterText.implicitHeight + Tokens.padding.medium * 2
                                    radius: Tokens.rounding.large
                                    color: cardHover.hovered ? Colours.tPalette.m3surfaceContainerHighest : Colours.tPalette.m3surfaceContainerHigh

                                    GlassRim {
                                        z: 4
                                        radius: parent.radius
                                    }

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
                                        anchors.margins: Tokens.padding.medium
                                        spacing: Tokens.spacing.medium

                                        MaterialIcon {
                                            Layout.alignment: Qt.AlignTop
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
                                            id: starterText

                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignTop
                                            spacing: 2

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
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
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

                    // Active Conversation Messages
                    VerticalFadeListView {
                        id: messageList

                        readonly property bool shown: AiChat.messages.length > 0
                        readonly property real distFromBottom: (originY + contentHeight) - (contentY + height)
                        readonly property bool isNearBottom: count === 0 || contentHeight <= height || atYEnd || distFromBottom <= 48

                        // Follow the newest message until the user scrolls away from it. Bubbles get their final
                        // height after they are created, so one jump to the end is not enough
                        property bool followEnd: true

                        onMovementStarted: followEnd = false
                        onMovementEnded: followEnd = isNearBottom
                        onContentHeightChanged: {
                            if (followEnd && !root.jumpToEndPending)
                                Qt.callLater(root.scrollToBottom);
                        }

                        fadeAmount: 0.05
                        visible: opacity > 0.01
                        opacity: shown ? 1 : 0
                        anchors.fill: parent
                        spacing: Tokens.spacing.medium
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

                            FontMetrics {
                                id: userTextMetrics

                                font: Tokens.font.body.small
                            }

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
                                width: msgWrap.isUser ? Math.min(parent.width * 0.84, bubbleCol.implicitWidth + Tokens.padding.medium * 2) : parent.width * 0.96
                                implicitHeight: bubbleCol.implicitHeight + Tokens.padding.medium * 2
                                radius: Tokens.rounding.large
                                color: msgWrap.isUser ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh

                                GlassRim {
                                    z: 4
                                    radius: parent.radius
                                    visible: !msgWrap.isUser
                                }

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
                                            text: [msgWrap.modelData.provider || Tr.tr("Assistant"), (msgWrap.modelData.model || "").split("/").pop().replace(/:latest$/, "")].filter(Boolean).join(" · ")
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
                                                // The unwrapped text width: lets a user bubble be as wide as its text needs
                                                implicitWidth: msgWrap.isUser ? Math.ceil(Math.max(0, ...segText.split("\n").map(l => userTextMetrics.advanceWidth(l)))) + 2 : 0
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
                                    root.scrollToBottom();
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
    }

    // Click away to close
    MouseArea {
        z: 18
        anchors.fill: parent
        visible: root.anyOverlayOpen
        onClicked: root.closePopovers()
    }

    AiMenus {
        id: menus

        z: 20
        view: root
        launcher: root.launcher
        backdrop: chatBackdropLayer
        topY: headerBar.y + headerBar.height + Tokens.spacing.small
    }
}
