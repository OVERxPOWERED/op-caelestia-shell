pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.filedialog
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property ScreenState screenState
    required property var panels
    required property real maxHeight

    property bool showAttachMenu: false
    property bool _settingAiHistory: false

    readonly property alias aiComposer: aiComposer
    readonly property bool aiMode: screenState.launcherAiMode
    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge

    function focusActiveInput(): void {
        if (root.aiMode)
            aiComposer.forceActiveFocus();
        else
            search.forceActiveFocus();
    }

    function toggleAiMode(): void {
        showAttachMenu = false;
        screenState.launcherAiMode = !screenState.launcherAiMode;
        search.text = "";
        Qt.callLater(root.focusActiveInput);
    }

    function sendAiPrompt(): void {
        showAttachMenu = false;
        const prompt = aiComposer.text.trim();
        if (!prompt && AiChat.attachments.length === 0)
            return;
        aiComposer.text = "";
        AiChat.currentDraft = "";
        AiChat.send(prompt);
    }

    function openAiNewChat(initialPrompt: string): void {
        showAttachMenu = false;
        aiComposer.text = "";
        AiChat.newChat();
        screenState.launcherAiMode = true;
        if (initialPrompt)
            AiChat.send(initialPrompt);
        else
            Qt.callLater(root.focusActiveInput);
    }

    onAiModeChanged: Qt.callLater(root.focusActiveInput)

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: bottomBar.height + listWrapper.height + padding + bottomBar.anchors.bottomMargin

    Item {
        id: listWrapper

        implicitWidth: list.width
        implicitHeight: list.height + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: bottomBar.top
        anchors.bottomMargin: root.padding

        ContentList {
            id: list

            content: root
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight - bottomBar.implicitHeight - root.padding * 3
            search: search
            padding: root.padding
            rounding: root.rounding
        }
    }

    // Scrim to click-away when attach menu is morphed open
    MouseArea {
        z: 18
        anchors.fill: parent
        visible: root.aiMode && root.showAttachMenu
        onClicked: root.showAttachMenu = false
    }

    // Morphing '+' Attach Button <-> Frosted Glass Attach List (morphs directly from button & back!)
    StyledClippingRect {
        id: attachMorphCard

        readonly property bool open: root.aiMode && root.showAttachMenu
        readonly property real slotX: bottomBar.x + attachSlotContainer.x
        readonly property real slotY: bottomBar.y + attachSlotContainer.y
        readonly property real slotSize: attachBtnMeasurer.implicitWidth
        readonly property real openW: attachMenuCol.implicitWidth + Tokens.padding.small * 2
        readonly property real openH: attachMenuCol.implicitHeight + Tokens.padding.small * 2

        z: 25
        x: slotX
        y: open ? slotY + slotSize - openH : slotY
        width: open ? openW : slotSize
        height: open ? openH : slotSize
        radius: open ? Tokens.rounding.large : slotSize / 2
        color: "transparent"
        visible: root.aiMode && opacity > 0.01
        opacity: root.aiMode ? 1 : 0
        scale: root.aiMode ? ( !open && attachHover.hovered ? 1.06 : 1 ) : 0.7

        // Frosted blur of listWrapper behind the morphed attach menu
        MultiEffect {
            anchors.fill: parent
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1.0
            blurMax: 64
            blurMultiplier: 1.2
            visible: !GameMode.enabled && (attachMorphCard.open || attachMorphCard.height > attachMorphCard.slotSize + 4)

            source: ShaderEffectSource {
                sourceItem: listWrapper
                sourceRect: Qt.rect(attachMorphCard.x - listWrapper.x, attachMorphCard.y - listWrapper.y, attachMorphCard.width, attachMorphCard.height)
            }
        }

        StyledRect {
            anchors.fill: parent
            radius: attachMorphCard.radius
            color: attachMorphCard.open ? Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0.72) : Colours.palette.m3secondaryContainer
            border.width: attachMorphCard.open ? 1 : 0
            border.color: Colours.tPalette.m3outlineVariant

            GlassRim {
                z: 4
                radius: parent.radius
            }

            Behavior on color {
                CAnim {}
            }
        }

        // Closed '+' button face
        Item {
            anchors.fill: parent
            visible: opacity > 0.01
            opacity: attachMorphCard.open ? 0 : 1

            HoverHandler {
                id: attachHover
            }

            StateLayer {
                radius: attachMorphCard.radius
                color: Colours.palette.m3onSecondaryContainer
                onClicked: root.showAttachMenu = true
            }

            MaterialIcon {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                text: "add"
                fontStyle: Tokens.font.icon.medium
                color: Colours.palette.m3onSecondaryContainer
            }

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        // Expanded Attach List Face
        ColumnLayout {
            id: attachMenuCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.small
            spacing: 2
            visible: opacity > 0.01
            opacity: attachMorphCard.open ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            AttachOption {
                icon: "upload_file"
                label: Tr.tr("Pick file, PDF, or image…")
                onTriggered: {
                    root.showAttachMenu = false;
                    root.screenState.freezeFocus = true;
                    assetPicker.open();
                }
            }

            AttachOption {
                icon: "content_paste"
                label: Tr.tr("Attach from clipboard")
                onTriggered: {
                    root.showAttachMenu = false;
                    AiChat.attachFromClipboard();
                    root.focusActiveInput();
                }
            }

            AttachOption {
                icon: "screenshot_monitor"
                label: Tr.tr("Capture full screen")
                onTriggered: {
                    root.showAttachMenu = false;
                    AiChat.captureScreen(root.screenState);
                }
            }

            AttachOption {
                icon: "crop"
                label: Tr.tr("Capture screen region")
                onTriggered: {
                    root.showAttachMenu = false;
                    AiChat.captureArea(root.screenState);
                }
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

    RowLayout {
        id: bottomBar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        anchors.bottomMargin: CUtils.clamp(root.padding - Config.border.thickness, 0, root.padding)
        spacing: Tokens.spacing.small

        // Reserved layout slot for the morphing '+' attach button
        Item {
            id: attachSlotContainer

            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: root.aiMode ? 0 : -Tokens.spacing.small
            implicitWidth: root.aiMode ? attachBtnMeasurer.implicitWidth : 0
            implicitHeight: attachBtnMeasurer.implicitHeight
            visible: implicitWidth > 0.5

            IconButton {
                id: attachBtnMeasurer

                visible: false
                implicitWidth: search.implicitHeight
                implicitHeight: search.implicitHeight
                icon: "add"
                type: IconButton.Tonal
                radius: Tokens.rounding.full
            }

            Behavior on implicitWidth {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            Behavior on Layout.leftMargin {
                Anim {
                    type: Anim.FastSpatial
                }
            }
        }

        // Cross-fading single input container so SearchBar <-> AI Composer never snaps RowLayout geometry
        Item {
            id: inputSlot

            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: root.aiMode ? aiComposerBox.implicitHeight : search.implicitHeight

            Behavior on implicitHeight {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            SearchBar {
                id: search

                objectName: "launcherSearch"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter

                visible: opacity > 0.01
                opacity: root.aiMode ? 0 : 1
                scale: root.aiMode ? 0.985 : 1
                enabled: !root.aiMode

                topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
                bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

                placeholderText: Tr.tr("\"%1\" commands · \"%2\" calc · \"%3\" ask AI").arg(GlobalConfig.launcher.actionPrefix).arg(GlobalConfig.launcher.calcPrefix).arg(GlobalConfig.launcher.aiPrefix)

                onAccepted: {
                    const prefix = GlobalConfig.launcher.actionPrefix;
                    const calcPrefix = GlobalConfig.launcher.calcPrefix;
                    const aiPrefix = GlobalConfig.launcher.aiPrefix;

                    if (aiPrefix && text.startsWith(aiPrefix)) {
                        const initialPrompt = text.slice(aiPrefix.length).trim();
                        text = "";
                        root.openAiNewChat(initialPrompt);
                        return;
                    }

                    if (text.trim() === `${prefix}ai` || text.startsWith(`${prefix}ai `)) {
                        const initialPrompt = text.slice(prefix.length + 2).trim();
                        text = "";
                        root.screenState.launcherAiMode = true;
                        if (initialPrompt)
                            AiChat.send(initialPrompt);
                        return;
                    }

                    const currentItem = list.currentList?.currentItem;
                    if (currentItem) {
                        if (list.showWallpapers) {
                            if (Colours.scheme === "dynamic" && currentItem.modelData.path !== Wallpapers.effectiveActual)
                                Wallpapers.previewColourLock = true;
                            Wallpapers.setWallpaper(currentItem.modelData.path);
                            root.screenState.launcher = false;
                        } else if ((calcPrefix && text.startsWith(calcPrefix)) || text.startsWith(`${prefix}calc `)) {
                            if (typeof currentItem.onClicked === "function")
                                currentItem.onClicked();
                        } else if (text.startsWith(prefix)) {
                            currentItem.modelData.onClicked(list.currentList);
                        } else {
                            if (root.screenState.launcherPickCallback) {
                                root.screenState.launcherPickCallback(currentItem.modelData);
                                root.screenState.launcherPickCallback = undefined;
                            } else {
                                Apps.launch(currentItem.modelData);
                            }
                            root.screenState.launcher = false;
                        }
                    }
                }

                Keys.onUpPressed: list.currentList?.decrementCurrentIndex()
                Keys.onDownPressed: list.currentList?.incrementCurrentIndex()

                Keys.onEscapePressed: root.screenState.launcher = false

                Keys.onPressed: event => {
                    if (!GlobalConfig.launcher.vimKeybinds)
                        return;

                    if (event.modifiers & Qt.ControlModifier) {
                        if (event.key === Qt.Key_J || event.key === Qt.Key_N) {
                            list.currentList?.incrementCurrentIndex();
                            event.accepted = true;
                        } else if (event.key === Qt.Key_K || event.key === Qt.Key_P) {
                            list.currentList?.decrementCurrentIndex();
                            event.accepted = true;
                        }
                    } else if (event.key === Qt.Key_Tab) {
                        list.currentList?.incrementCurrentIndex();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                        list.currentList?.decrementCurrentIndex();
                        event.accepted = true;
                    }
                }

                Component.onCompleted: {
                    if (root.screenState.launcherInitialSearch) {
                        search.text = root.screenState.launcherInitialSearch;
                        root.screenState.launcherInitialSearch = "";
                    }
                    root.focusActiveInput();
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

                Connections {
                    function onLauncherChanged(): void {
                        root.showAttachMenu = false;
                        if (root.screenState.launcher) {
                            if (root.screenState.launcherInitialSearch) {
                                search.text = root.screenState.launcherInitialSearch;
                                root.screenState.launcherInitialSearch = "";
                            }
                            root.focusActiveInput();
                        } else {
                            search.text = "";
                        }
                    }

                    function onSessionChanged(): void {
                        if (!root.screenState.session)
                            root.focusActiveInput();
                    }

                    target: root.screenState
                }
            }

            // Multi-line AI Composer (Shift+Enter for newline, Enter to send, Up/Down for prompt history)
            StyledRect {
                id: aiComposerBox

                readonly property int vPad: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom

                visible: opacity > 0.01
                opacity: root.aiMode ? 1 : 0
                scale: root.aiMode ? 1 : 0.985
                enabled: root.aiMode

                implicitHeight: Math.max(search.implicitHeight, Math.min(126, aiComposer.paintedHeight + vPad * 2))
                radius: Math.min(Tokens.rounding.extraLarge, height / 2)
                color: Colours.tPalette.m3surfaceContainer

                Elevation {
                    anchors.fill: parent
                    radius: aiComposerBox.radius
                    z: -1
                    visible: !GameMode.enabled
                    level: 2
                }

                StateLayer {
                    cursorShape: Qt.IBeamCursor
                    disabled: aiComposer.activeFocus
                    radius: aiComposerBox.radius
                    onClicked: aiComposer.forceActiveFocus()
                }

                GlassRim {
                    z: 2
                    radius: aiComposerBox.radius
                }

                MaterialIcon {
                    id: aiComposerIcon

                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.leftMargin: Tokens.padding.large
                    anchors.topMargin: Math.round((search.implicitHeight - height) / 2)

                    text: "auto_awesome"
                    color: aiComposer.activeFocus ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    fill: aiComposer.activeFocus ? 1 : 0
                    fontStyle: Tokens.font.icon.builders.medium.scale(0.9).build()

                    Behavior on color {
                        CAnim {}
                    }

                    Behavior on fill {
                        Anim {
                            type: Anim.FastEffects
                        }
                    }
                }

                Flickable {
                    id: aiFlick

                    function ensureCursorVisible(): void {
                        const r = aiComposer.cursorRectangle;
                        if (r.y < contentY)
                            contentY = r.y;
                        else if (r.y + r.height > contentY + height)
                            contentY = Math.max(0, r.y + r.height - height);
                    }

                    anchors.left: aiComposerIcon.right
                    anchors.right: aiClearBtn.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Tokens.spacing.medium
                    anchors.rightMargin: Tokens.spacing.small
                    anchors.topMargin: aiComposerBox.vPad
                    anchors.bottomMargin: aiComposerBox.vPad

                    contentWidth: width
                    contentHeight: aiComposer.paintedHeight
                    clip: true

                    StyledText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        text: Tr.tr("Ask %1… (Shift+Enter: newline)").arg(AiChat.activeProviderLabel)
                        color: Colours.palette.m3onSurfaceVariant
                        font: aiComposer.font
                        elide: Text.ElideRight
                        opacity: aiComposer.text ? 0 : 1

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }
                    }

                    TextEdit {
                        id: aiComposer

                        width: aiFlick.width
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        color: Colours.palette.m3onSurface
                        selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                        selectedTextColor: Colours.palette.m3onSurface
                        font: Tokens.font.body.small
                        cursorVisible: activeFocus

                        onCursorRectangleChanged: aiFlick.ensureCursorVisible()
                        onTextChanged: {
                            AiChat.currentDraft = text;
                            if (!root._settingAiHistory)
                                AiChat.resetHistoryCursor();
                        }

                        Component.onCompleted: {
                            if (AiChat.currentDraft && !text) {
                                root._settingAiHistory = true;
                                text = AiChat.currentDraft;
                                cursorPosition = text.length;
                                root._settingAiHistory = false;
                            }
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) && !(event.modifiers & Qt.ShiftModifier)) {
                                event.accepted = true;
                                AiChat.pasteSmart(() => aiComposer.paste());
                                return;
                            }
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                if (event.modifiers & Qt.ShiftModifier) {
                                    aiComposer.insert(aiComposer.cursorPosition, "\n");
                                    event.accepted = true;
                                    return;
                                }
                                root.sendAiPrompt();
                                event.accepted = true;
                                return;
                            }

                            if (event.key === Qt.Key_Up) {
                                if (event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) {
                                    list.aiView?.scrollBy(-80);
                                    event.accepted = true;
                                    return;
                                }
                                const before = aiComposer.text.slice(0, aiComposer.cursorPosition);
                                if (!before.includes("\n")) {
                                    root._settingAiHistory = true;
                                    aiComposer.text = AiChat.navigateHistory(-1, aiComposer.text);
                                    aiComposer.cursorPosition = aiComposer.text.length;
                                    root._settingAiHistory = false;
                                    event.accepted = true;
                                    return;
                                }
                            } else if (event.key === Qt.Key_Down) {
                                if (event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) {
                                    list.aiView?.scrollBy(80);
                                    event.accepted = true;
                                    return;
                                }
                                const after = aiComposer.text.slice(aiComposer.cursorPosition);
                                if (!after.includes("\n")) {
                                    root._settingAiHistory = true;
                                    aiComposer.text = AiChat.navigateHistory(1, aiComposer.text);
                                    aiComposer.cursorPosition = aiComposer.text.length;
                                    root._settingAiHistory = false;
                                    event.accepted = true;
                                    return;
                                }
                            } else if (event.key === Qt.Key_PageUp) {
                                list.aiView?.scrollPage(-1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_PageDown) {
                                list.aiView?.scrollPage(1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (root.showAttachMenu) {
                                    root.showAttachMenu = false;
                                    event.accepted = true;
                                    return;
                                }
                                if (list.aiView?.closePopovers()) {
                                    event.accepted = true;
                                    return;
                                }
                                root.screenState.launcher = false;
                                event.accepted = true;
                            }
                        }

                        Connections {
                            function onCurrentDraftChanged(): void {
                                if (!AiChat.currentDraft && aiComposer.text) {
                                    root._settingAiHistory = true;
                                    aiComposer.text = "";
                                    root._settingAiHistory = false;
                                }
                            }

                            target: AiChat
                        }
                    }
                }

                IconButton {
                    id: aiClearBtn

                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.rightMargin: Tokens.padding.medium
                    anchors.topMargin: Math.round((search.implicitHeight - height) / 2)

                    icon: "clear"
                    type: IconButton.Text
                    radius: Tokens.rounding.full
                    radiusMorph: false
                    enabled: aiComposer.text.length > 0
                    stateLayer.hoverEnabled: enabled
                    opacity: enabled ? 1 : 0
                    scale: enabled ? 1 : 0.75
                    onClicked: {
                        aiComposer.text = "";
                        AiChat.currentDraft = "";
                        AiChat.resetHistoryCursor();
                        aiComposer.forceActiveFocus();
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

                Behavior on implicitHeight {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on radius {
                    Anim {
                        type: Anim.FastSpatial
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
        }

        // Smoothly revealed Send / Stop button (AI mode only)
        Item {
            Layout.alignment: Qt.AlignVCenter
            Layout.rightMargin: root.aiMode ? 0 : -Tokens.spacing.small
            implicitWidth: root.aiMode ? sendBtn.implicitWidth : 0
            implicitHeight: sendBtn.implicitHeight
            visible: implicitWidth > 0.5
            opacity: root.aiMode ? 1 : 0
            scale: root.aiMode ? 1 : 0.7
            clip: true

            IconButton {
                id: sendBtn

                readonly property bool ready: AiChat.streaming || aiComposer.text.trim().length > 0 || AiChat.attachments.length > 0

                implicitWidth: search.implicitHeight
                implicitHeight: search.implicitHeight
                icon: AiChat.streaming ? "stop" : "arrow_upward"
                type: IconButton.Filled
                radius: Tokens.rounding.full
                enabled: ready
                opacity: ready ? 1 : 0.45
                scale: ready ? 1 : 0.92
                onClicked: {
                    if (AiChat.streaming)
                        AiChat.stop();
                    else
                        root.sendAiPrompt();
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

            Behavior on implicitWidth {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            Behavior on Layout.rightMargin {
                Anim {
                    type: Anim.FastSpatial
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

        // AI / Apps mode switch pill (matches search bar height for clean symmetry)
        IconTextButton {
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: search.implicitHeight
            horizontalPadding: Tokens.padding.large
            type: root.aiMode ? ButtonBase.Filled : ButtonBase.Tonal
            icon: root.aiMode ? "apps" : "auto_awesome"
            text: root.aiMode ? Tr.tr("Apps") : Tr.tr("AI")
            radius: Tokens.rounding.full
            onClicked: root.toggleAiMode()
        }
    }

    FileDialog {
        id: assetPicker

        title: Tr.tr("Attach file or image to AI chat")
        filterLabel: Tr.tr("All files")
        filters: ["*"]
        onAccepted: path => {
            root.screenState.freezeFocus = false;
            AiChat.attachFile(path);
            root.focusActiveInput();
        }
        onRejected: {
            root.screenState.freezeFocus = false;
            root.focusActiveInput();
        }
    }

    component AttachOption: StyledRect {
        id: optRoot

        required property string icon
        required property string label

        signal triggered

        Layout.fillWidth: true
        implicitWidth: optRow.implicitWidth + 16
        implicitHeight: 34
        radius: Tokens.rounding.medium
        color: "transparent"

        HoverHandler {
            id: optHover
        }

        StateLayer {
            radius: parent.radius
            onClicked: optRoot.triggered()
        }

        RowLayout {
            id: optRow

            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 8
            spacing: 8

            StyledRect {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                radius: 7
                color: optHover.hovered ? Colours.palette.m3primaryContainer : Qt.alpha(Colours.palette.m3primary, 0.14)
                scale: optHover.hovered ? 1.06 : 1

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
                    text: optRoot.icon
                    fontStyle: Tokens.font.icon.small
                    color: optHover.hovered ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3primary
                }
            }

            StyledText {
                text: optRoot.label
                font: Tokens.font.label.builders.medium.weight(Font.Medium).build()
                color: Colours.palette.m3onSurface
            }
        }
    }
}
