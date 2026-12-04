pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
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

    readonly property bool aiMode: screenState.launcherAiMode
    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge

    function toggleAiMode(): void {
        showAttachMenu = false;
        screenState.launcherAiMode = !screenState.launcherAiMode;
        search.text = "";
        search.forceActiveFocus();
    }

    function sendAiPrompt(): void {
        showAttachMenu = false;
        const prompt = search.text.trim();
        if (!prompt && AiChat.attachments.length === 0)
            return;
        search.text = "";
        AiChat.send(prompt);
    }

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

    // Floating attachment source picker popover (above the '+' button in AI mode)
    StyledRect {
        id: attachPopover

        visible: root.aiMode && root.showAttachMenu
        z: 20

        anchors.left: bottomBar.left
        anchors.bottom: bottomBar.top
        anchors.bottomMargin: Tokens.spacing.small

        implicitWidth: attachMenuCol.implicitWidth + Tokens.padding.small * 2
        implicitHeight: attachMenuCol.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainerHigh
        border.width: 1
        border.color: Colours.tPalette.m3outlineVariant

        GlassRim {
            z: 4
            radius: parent.radius
        }

        ColumnLayout {
            id: attachMenuCol

            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            spacing: 2

            AttachOption {
                icon: "upload_file"
                label: Tr.tr("Pick file or image…")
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
                    search.forceActiveFocus();
                }
            }

            AttachOption {
                icon: "science"
                label: Tr.tr("Attach sample asset")
                onTriggered: {
                    root.showAttachMenu = false;
                    AiChat.attachSampleAsset();
                    search.forceActiveFocus();
                }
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

        // Attach asset '+' button (AI mode only)
        IconButton {
            visible: root.aiMode
            Layout.alignment: Qt.AlignVCenter
            icon: root.showAttachMenu ? "close" : "add"
            type: root.showAttachMenu ? IconButton.Filled : IconButton.Tonal
            radius: Tokens.rounding.full
            onClicked: root.showAttachMenu = !root.showAttachMenu
        }

        SearchBar {
            id: search

            objectName: "launcherSearch"
            Layout.fillWidth: true

            topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
            bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

            searchIcon.text: root.aiMode ? "auto_awesome" : "search"
            placeholderText: root.aiMode ? Tr.tr("Ask %1 (%2)…").arg(AiChat.activeProviderLabel).arg(AiChat.activeModelShort) : Tr.tr("Type \"%1\" for commands").arg(GlobalConfig.launcher.actionPrefix)

            onAccepted: {
                if (root.aiMode) {
                    root.sendAiPrompt();
                    return;
                }

                const prefix = GlobalConfig.launcher.actionPrefix;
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
                        if (Colours.scheme === "dynamic" && currentItem.modelData.path !== Wallpapers.actualCurrent)
                            Wallpapers.previewColourLock = true;
                        Wallpapers.setWallpaper(currentItem.modelData.path);
                        root.screenState.launcher = false;
                    } else if (text.startsWith(prefix)) {
                        if (text.startsWith(`${prefix}calc `))
                            currentItem.onClicked();
                        else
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

            Keys.onUpPressed: {
                if (!root.aiMode)
                    list.currentList?.decrementCurrentIndex();
            }
            Keys.onDownPressed: {
                if (!root.aiMode)
                    list.currentList?.incrementCurrentIndex();
            }

            Keys.onEscapePressed: {
                if (root.showAttachMenu) {
                    root.showAttachMenu = false;
                    return;
                }
                if (root.aiMode && list.aiView?.closePopovers())
                    return;
                root.screenState.launcher = false;
            }

            Keys.onPressed: event => {
                if (root.aiMode)
                    return;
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
                forceActiveFocus();
            }

            Connections {
                function onLauncherChanged(): void {
                    root.showAttachMenu = false;
                    if (root.screenState.launcher) {
                        if (root.screenState.launcherInitialSearch) {
                            search.text = root.screenState.launcherInitialSearch;
                            root.screenState.launcherInitialSearch = "";
                        }
                        search.forceActiveFocus();
                    } else {
                        search.text = "";
                    }
                }

                function onSessionChanged(): void {
                    if (!root.screenState.session)
                        search.forceActiveFocus();
                }

                target: root.screenState
            }
        }

        // Send / Stop button (AI mode only)
        IconButton {
            visible: root.aiMode
            Layout.alignment: Qt.AlignVCenter
            icon: AiChat.streaming ? "stop" : "arrow_upward"
            type: IconButton.Filled
            radius: Tokens.rounding.full
            enabled: AiChat.streaming || search.text.trim().length > 0 || AiChat.attachments.length > 0
            opacity: enabled ? 1 : 0.45
            onClicked: {
                if (AiChat.streaming)
                    AiChat.stop();
                else
                    root.sendAiPrompt();
            }
        }

        // AI / Apps mode switch pill (always accessible on the launcher bar)
        IconTextButton {
            Layout.alignment: Qt.AlignVCenter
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
            search.forceActiveFocus();
        }
        onRejected: {
            root.screenState.freezeFocus = false;
            search.forceActiveFocus();
        }
    }

    component AttachOption: StyledRect {
        id: optRoot

        required property string icon
        required property string label

        signal triggered

        Layout.fillWidth: true
        implicitWidth: optRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: 36
        radius: Tokens.rounding.medium
        color: "transparent"

        StateLayer {
            radius: parent.radius
            onClicked: optRoot.triggered()
        }

        RowLayout {
            id: optRow

            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.small
            anchors.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: optRoot.icon
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3primary
            }

            StyledText {
                text: optRoot.label
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurface
            }
        }
    }
}
