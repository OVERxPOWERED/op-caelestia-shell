pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.utils
import qs.modules.nexus.common
import qs.modules.nexus.pages.assets

PageBase {
    id: root

    title: Tr.tr("Shell assets")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Profile picture
        SectionHeader {
            first: true
            text: Tr.tr("Profile")
        }

        AssetRow {
            first: true
            last: true
            label: Tr.tr("Profile picture")
            subtext: Tr.tr("Shown on the dashboard and the lock screen")
            targetPath: `${Paths.home}/.face`
            onRevisionChanged: Paths.profilePicked()
            fallbackIcon: "person"
        }

        // Logo
        SectionHeader {
            text: Tr.tr("Logo")
        }

        AssetRow {
            first: true
            label: Tr.tr("System logo")
            subtext: Tr.tr("Shown in the bar, dashboard and on the lock screen")
            option: "logo"
            value: GlobalConfig.general.logo
            defaultValue: GlobalConfig.general.descriptorFor("logo").defaultValue
            defaultLabel: GlobalConfig.general.logo === "" ? Tr.tr("Distro icon") : Tr.tr("Shell default")
            previewSource: SysInfo.osLogo
            write: v => GlobalConfig.general.logo = v
            reset: () => GlobalConfig.general.resetOption("logo")
        }

        ToggleRow {
            last: true
            text: Tr.tr("Use Caelestia logo")
            subtext: Tr.tr("Show the bundled Caelestia emblem instead of your OS distro logo")
            checked: GlobalConfig.general.logo === "caelestia"
            onToggled: GlobalConfig.general.logo = checked ? "caelestia" : ""
        }

        // Animated images (override active theme)
        SectionHeader {
            text: Tr.tr("Animated images")
        }

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Optional overrides for the active theme's GIFs")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        AssetRow {
            first: true
            previewAnimated: true
            filters: ["png", "jpg", "jpeg", "webp", "svg", "gif"]
            label: Tr.tr("Session screen gif")
            subtext: Tr.tr("Played on the power menu")
            option: "sessionGif"
            value: Config.paths.customSessionGif
            defaultValue: ""
            defaultLabel: Tr.tr("Theme default (%1)").arg(Config.paths.themeName)
            previewSource: Paths.absolutePath(Config.paths.sessionGif)
            write: v => GlobalConfig.paths.customSessionGif = v
            reset: () => GlobalConfig.paths.resetOption("customSessionGif")
        }

        AssetRow {
            previewAnimated: true
            filters: ["png", "jpg", "jpeg", "webp", "svg", "gif"]
            label: Tr.tr("Media gif")
            subtext: Tr.tr("Played on the dashboard's media panel")
            option: "mediaGif"
            value: Config.paths.customMediaGif
            defaultValue: ""
            defaultLabel: Tr.tr("Theme default (%1)").arg(Config.paths.themeName)
            previewSource: Paths.absolutePath(Config.paths.mediaGif)
            write: v => GlobalConfig.paths.customMediaGif = v
            reset: () => GlobalConfig.paths.resetOption("customMediaGif")
        }

        AssetRow {
            last: true
            previewAnimated: true
            filters: ["png", "jpg", "jpeg", "webp", "svg", "gif"]
            label: Tr.tr("Lock screen gif")
            subtext: Tr.tr("Played on the lock screen card")
            option: "lockGif"
            value: Config.paths.customLockGif
            defaultValue: ""
            defaultLabel: Tr.tr("Theme default (%1)").arg(Config.paths.themeName)
            previewSource: Paths.absolutePath(Config.paths.lockGif)
            write: v => GlobalConfig.paths.customLockGif = v
            reset: () => GlobalConfig.paths.resetOption("customLockGif")
        }

        // Placeholder and backdrop images
        SectionHeader {
            text: Tr.tr("Empty notification lists")
        }

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Images shown where there are no notifications")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        AssetRow {
            first: true
            label: Tr.tr("Notification image")
            subtext: Tr.tr("Used by the sidebar and the lock screen, unless they have their own")
            option: "notifBg"
            value: Config.paths.customNotifBg
            defaultValue: ""
            defaultLabel: Tr.tr("Theme default (%1)").arg(Config.paths.themeName)
            previewSource: Paths.absolutePath(Config.paths.notifBg)
            write: v => GlobalConfig.paths.customNotifBg = v
            reset: () => GlobalConfig.paths.resetOption("customNotifBg")
        }

        AssetRow {
            label: Tr.tr("Sidebar image")
            subtext: Tr.tr("Only for the sidebar")
            option: "noNotifsPic"
            value: Config.paths.noNotifsPic
            defaultValue: GlobalConfig.paths.descriptorFor("noNotifsPic").defaultValue
            defaultLabel: Tr.tr("Same as the notification image")
            previewSource: Paths.emptyNotifsPic(Config.paths.noNotifsPic, Config.paths.notifBg)
            write: v => GlobalConfig.paths.noNotifsPic = v
            reset: () => GlobalConfig.paths.resetOption("noNotifsPic")
        }

        AssetRow {
            last: true
            label: Tr.tr("Lock screen image")
            subtext: Tr.tr("Only for the lock screen")
            option: "lockNoNotifsPic"
            value: Config.paths.lockNoNotifsPic
            defaultValue: GlobalConfig.paths.descriptorFor("lockNoNotifsPic").defaultValue
            defaultLabel: Tr.tr("Same as the notification image")
            previewSource: Paths.emptyNotifsPic(Config.paths.lockNoNotifsPic, Config.paths.notifBg)
            write: v => GlobalConfig.paths.lockNoNotifsPic = v
            reset: () => GlobalConfig.paths.resetOption("lockNoNotifsPic")
        }

        Item {
            Layout.fillHeight: true
            Layout.fillWidth: true
        }
    }
}
