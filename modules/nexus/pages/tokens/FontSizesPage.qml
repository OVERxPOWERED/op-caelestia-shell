pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Font Sizes")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: TokenConfig.appearance.spacing.extraSmall / 2

        FontGroup {
            first: true
            title: Tr.tr("Body: most of the text")
            style: GlobalConfig.appearance.font.body
        }

        FontGroup {
            title: Tr.tr("Label: captions and small print")
            style: GlobalConfig.appearance.font.label
        }

        FontGroup {
            title: Tr.tr("Title: names of cards and sections")
            style: GlobalConfig.appearance.font.title
        }

        FontGroup {
            title: Tr.tr("Headline: large headings")
            style: GlobalConfig.appearance.font.headline
        }

        FontGroup {
            title: Tr.tr("Mono: code and figures")
            style: GlobalConfig.appearance.font.mono
        }
    }
}
