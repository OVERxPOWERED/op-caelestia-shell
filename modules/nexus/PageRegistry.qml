pragma Singleton

import QtQuick
import Caelestia.I18n

QtObject {
    id: root

    readonly property list<var> pages: [
        // Appearance
        {
            label: Tr.tr("Wallpaper & style"),
            icon: "palette",
            description: Tr.tr("Wallpaper, fonts, colours"),
            category: "appearance"
        },

        {
            label: Tr.tr("Look & feel"),
            icon: "tune",
            description: Tr.tr("Density, spacing and other opt-in visual options"),
            category: "appearance"
        },
        {
            label: Tr.tr("Shell assets"),
            icon: "image",
            description: Tr.tr("Logo, gifs, placeholder images"),
            category: "appearance"
        },
        {
            label: Tr.tr("Shell tokens"),
            icon: "style",
            description: Tr.tr("Rounding, spacing, font sizes and panel dimensions"),
            category: "appearance"
        },

        // Connectivity
        {
            label: Tr.tr("Display"),
            icon: "monitor",
            description: Tr.tr("Resolution, scale, arrangement, mirroring"),
            category: "connectivity"
        },
        {
            label: Tr.tr("Network"),
            icon: "wifi",
            description: Tr.tr("Wi-Fi, hotspot, ethernet, VPN"),
            category: "connectivity"
        },
        {
            label: Tr.tr("Connected devices"),
            icon: "devices_other",
            description: Tr.tr("Bluetooth, pairing"),
            category: "connectivity",
            noFill: true
        },
        {
            label: Tr.tr("Audio"),
            icon: "volume_up",
            description: Tr.tr("App volumes, sound devices"),
            category: "connectivity"
        },

        // System
        {
            label: Tr.tr("Updates"),
            icon: "update",
            description: Tr.tr("System updates"),
            category: "system"
        },
        {
            label: Tr.tr("Plugins"),
            icon: "extension",
            description: Tr.tr("Manage plugins"),
            category: "system"
        },
        {
            label: Tr.tr("Power & idle"),
            icon: "battery_charging_full",
            description: Tr.tr("Battery alerts, sleep timeouts, idle inhibitors"),
            category: "system"
        },

        {
            label: Tr.tr("Doctor"),
            icon: "health_and_safety",
            description: Tr.tr("Check Wi-Fi, Bluetooth, audio, displays and services"),
            category: "system"
        },

        // Shell
        {
            label: Tr.tr("Panels"),
            icon: "dock_to_bottom",
            description: Tr.tr("Dashboard, taskbar, launcher, sidebar, dock"),
            category: "shell"
        },
        {
            label: Tr.tr("Apps"),
            icon: "apps",
            description: Tr.tr("Default apps, favourites, hidden apps"),
            category: "shell"
        },
        {
            label: Tr.tr("Notifications"),
            icon: "notifications",
            description: Tr.tr("Popups, toasts, timeouts"),
            category: "shell"
        },
        {
            label: Tr.tr("Clipboard"),
            icon: "content_paste",
            description: Tr.tr("History limits, card previews, shortcuts guide"),
            category: "shell"
        },
        {
            label: Tr.tr("Voice typing"),
            icon: "mic",
            description: Tr.tr("Speech recognition, microphone, smart formatting"),
            category: "shell"
        },
        {
            label: Tr.tr("Lock screen"),
            icon: "lock",
            description: Tr.tr("Pattern lock, fingerprint, face unlock"),
            category: "shell"
        },
        {
            label: Tr.tr("Services"),
            icon: "build",
            description: Tr.tr("Poll intervals, lyrics backend"),
            category: "shell"
        },
        {
            label: Tr.tr("Language & region"),
            icon: "globe",
            description: Tr.tr("UI language, weather location, display units"),
            category: "shell"
        },
        {
            label: Tr.tr("AI & automation"),
            icon: "auto_awesome",
            description: Tr.tr("Providers, custom NVIDIA models, API keys, system automation"),
            category: "shell"
        },

        // About
        {
            label: Tr.tr("About"),
            icon: "info",
            description: Tr.tr("System information, credits"),
            category: "about"
        },
    ]
}
