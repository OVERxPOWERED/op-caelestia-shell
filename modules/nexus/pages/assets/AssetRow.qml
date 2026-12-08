pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

// Editable shell image asset row. Copies picked files into `Paths.assetsdir` (or
// replaces `targetPath` in place, e.g. ~/.face) so user uploads survive moving sources.
ConnectedRect {
    id: root

    required property string label
    required property string subtext

    // Path of the file to manage directly, instead of a config option
    property string targetPath
    // Name of the option, also used as the name of the copied file
    property string option
    // The option's current value, and the value it falls back to
    property string value
    property string defaultValue
    // What the option currently resolves to, shown as the preview
    property url previewSource
    // Optional custom label override when `value === defaultValue`
    property string defaultLabel: Tr.tr("Shell default")
    // Applies the path of the copy to the option, and restores the option's default
    property var write
    property var reset

    // Animated assets are previewed with an animated image
    property bool previewAnimated
    property list<string> filters: ["png", "jpg", "jpeg", "webp", "svg"]
    property string fallbackIcon: "broken_image"

    // Checked on disk rather than read off the preview
    property bool filePresent
    property int revision

    readonly property bool fileManaged: root.targetPath !== ""
    readonly property string targetDir: root.targetPath.slice(0, root.targetPath.lastIndexOf("/"))
    readonly property bool customized: root.fileManaged ? root.filePresent : root.value !== root.defaultValue
    readonly property url preview: {
        const source = root.fileManaged ? Qt.resolvedUrl(root.targetPath) : root.previewSource;
        return root.revision > 0 ? `${source}?v=${root.revision}` : source;
    }
    readonly property string sourceLabel: {
        if (root.fileManaged)
            return root.filePresent ? Paths.shortenHome(root.targetPath) : Tr.tr("None");

        if (root.value === root.defaultValue || root.value === "caelestia")
            return root.defaultLabel;
        if (!root.value)
            return Tr.tr("None");
        return Paths.shortenHome(root.value);
    }
    readonly property bool previewFailed: {
        const status = root.previewAnimated ? animatedPreview.status : staticPreview.status;
        return status === Image.Error || status === Image.Null;
    }

    function checkFile(): void {
        if (root.fileManaged)
            checkProcess.running = true;
    }

    function choose(source: string): void {
        const dot = source.lastIndexOf(".");
        const ext = dot > source.lastIndexOf("/") ? source.slice(dot).toLowerCase() : "";
        const target = root.fileManaged ? root.targetPath : `${Paths.assetsdir}/${root.option}${ext}`;
        const dir = root.fileManaged ? root.targetDir : Paths.assetsdir;

        if (source === target)
            return;

        const previous = root.value.startsWith(`${Paths.assetsdir}/`) ? root.value : "";

        copyProcess.previous = root.fileManaged ? "" : previous;
        copyProcess.source = source;
        copyProcess.copyTarget = target;
        copyProcess.command = ["sh", "-c", "mkdir -p \"$1\" && cp -- \"$2\" \"$3\"", "sh", dir, source, target];
        copyProcess.running = true;
    }

    function resetAsset(): void {
        if (root.fileManaged) {
            if (!CUtils.deleteFile(Qt.resolvedUrl(root.targetPath))) {
                Toaster.toast(Tr.tr("Failed to reset asset"), Paths.shortenHome(root.targetPath), "error", Toast.Error);
                return;
            }

            root.filePresent = false;
            root.revision++;
            Toaster.toast(Tr.tr("Asset reset"), Tr.tr("Using the shell's default image again"), "settings_backup_restore", Toast.Info);
            return;
        }

        if (root.value.startsWith(`${Paths.assetsdir}/`))
            CUtils.deleteFile(Qt.resolvedUrl(root.value));

        root.reset();
        Toaster.toast(Tr.tr("Asset reset"), Tr.tr("Using the shell's default image again"), "settings_backup_restore", Toast.Info);
    }

    Layout.fillWidth: true
    implicitHeight: rowLayout.implicitHeight + rowLayout.anchors.margins * 2

    onTargetPathChanged: root.checkFile()
    Component.onCompleted: root.checkFile()

    Process {
        id: checkProcess

        command: ["sh", "-c", "test -f \"$1\"", "sh", root.targetPath]
        onExited: code => { // qmllint disable signal-handler-parameters
            root.filePresent = code === 0;
        }
    }

    Process {
        id: copyProcess

        property string source
        property string copyTarget
        property string previous

        onExited: code => { // qmllint disable signal-handler-parameters
            if (code !== 0) {
                Toaster.toast(Tr.tr("Failed to set asset"), Paths.shortenHome(copyProcess.source), "error", Toast.Error);
                return;
            }

            if (copyProcess.previous)
                CUtils.deleteFile(Qt.resolvedUrl(copyProcess.previous));

            if (root.fileManaged) {
                root.filePresent = true;
                root.revision++;
            } else {
                root.write(copyProcess.copyTarget);
            }

            Toaster.toast(Tr.tr("Asset updated"), Paths.shortenHome(copyProcess.copyTarget), "image", Toast.Success);
        }
    }

    FileDialog {
        id: dialog

        title: Tr.tr("Choose an image")
        filterLabel: Tr.tr("Image files")
        filters: root.filters
        onAccepted: path => root.choose(path)
    }

    RowLayout {
        id: rowLayout

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        anchors.leftMargin: Tokens.padding.largeIncreased
        anchors.rightMargin: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.medium

        StyledClippingRect {
            implicitWidth: Tokens.padding.extraExtraLarge
            implicitHeight: Tokens.padding.extraExtraLarge
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerHigh

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }

            TapHandler {
                onTapped: dialog.open()
            }

            Image {
                id: staticPreview

                anchors.fill: parent
                visible: !root.previewAnimated
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                sourceSize: Qt.size(Tokens.padding.extraExtraLarge * 2, Tokens.padding.extraExtraLarge * 2)
                source: root.previewAnimated ? "" : root.preview
            }

            AnimatedImage {
                id: animatedPreview

                anchors.fill: parent
                visible: root.previewAnimated
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                source: root.previewAnimated ? root.preview : ""
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: root.previewFailed
                text: root.fallbackIcon
                color: Colours.palette.m3outline
                fontStyle: Tokens.font.icon.medium
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                text: root.label
                font: Tokens.font.body.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.subtext
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.sourceLabel
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }
        }

        IconButton {
            icon: "folder_open"
            type: IconButton.Tonal
            onClicked: dialog.open()
        }

        IconButton {
            visible: root.customized
            icon: "restart_alt"
            type: IconButton.Tonal
            onClicked: root.resetAsset()
        }
    }
}
