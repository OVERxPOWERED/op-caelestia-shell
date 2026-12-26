import QtQuick
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.launcher.services

/** A window, setting, file or clipboard entry in the launcher (see Everything). */
Item {
    id: root

    required property var modelData
    required property ScreenState screenState

    implicitHeight: Tokens.sizes.launcher.itemHeight

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: {
            root.screenState.launcher = false;
            Everything.activate(root.modelData);
        }
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        Item {
            id: icon

            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: parent.height * 0.8
            implicitHeight: implicitWidth

            MaterialIcon {
                anchors.centerIn: parent
                visible: picture.status !== Image.Ready && !appIcon.visible
                text: root.modelData?.icon ?? "draft"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.builders.large.scale(1.15).build()
            }

            IconImage {
                id: appIcon

                anchors.fill: parent
                asynchronous: true
                visible: root.modelData?.kind === "window"
                source: visible ? root.modelData.image : ""
            }

            StyledClippingRect {
                anchors.fill: parent
                radius: 7
                color: "transparent"

                Image {
                    id: picture

                    anchors.fill: parent
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(96, 96)
                    source: root.modelData?.kind === "file" ? root.modelData.image : ""
                }
            }
        }

        Column {
            anchors.left: icon.right
            anchors.right: tag.left
            anchors.leftMargin: Tokens.spacing.medium
            anchors.rightMargin: Tokens.spacing.medium
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                width: parent.width
                text: root.modelData?.title ?? ""
                textFormat: Text.PlainText
                font: Tokens.font.body.medium
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            StyledText {
                width: parent.width
                text: root.modelData?.subtitle ?? ""
                textFormat: Text.PlainText
                font: Tokens.font.body.small
                color: Colours.palette.m3outline
                elide: Text.ElideMiddle
            }
        }

        StyledText {
            id: tag

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.modelData?.tag ?? ""
            font: Tokens.font.label.small
            color: Colours.palette.m3outline
        }
    }
}
