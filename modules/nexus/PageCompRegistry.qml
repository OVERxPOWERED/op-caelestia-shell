pragma Singleton

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus.common
import qs.modules.nexus.pages
import qs.modules.nexus.pages.apps
import qs.modules.nexus.pages.audio
import qs.modules.nexus.pages.bluetooth
import qs.modules.nexus.pages.network
import qs.modules.nexus.pages.panels
import qs.modules.nexus.pages.services
import qs.modules.nexus.pages.tokens
import qs.modules.nexus.pages.wallandstyle
import qs.modules.nexus.pages.lock
import qs.modules.nexus.pages.panels.taskbar

QtObject {
    id: root

    readonly property list<Component> pageComps: [
        // Appearance
        Component {
            // Wallpaper & style
            StackPage {
                Component {
                    WallpaperAndStyle {}
                }
                Component {
                    WallpaperSelect {}
                }
                Component {
                    WallpaperCategory {}
                }
                // Still empty, so nothing links to it. It keeps the numbers of the pages below
                Component {
                    ColourSelect {}
                }
                Component {
                    ThemeSelect {}
                }
                Component {
                    DesktopBackground {}
                }
            }
        },

        Component {
            // Look & feel
            StackPage {
                Component {
                    LookAndFeelPage {}
                }
            }
        },
        Component {
            // Shell assets
            StackPage {
                Component {
                    AssetsPage {}
                }
            }
        },
        Component {
            // Shell tokens
            StackPage {
                Component {
                    TokensPage {}
                }
                Component {
                    RoundingSpacingPage {}
                }
                Component {
                    FontSizesPage {}
                }
                Component {
                    BarDashboardPage {}
                }
                Component {
                    WindowLockPage {}
                }
                Component {
                    ShellElementsPage {}
                }
            }
        },

        // Connectivity
        Component {
            // Display
            StackPage {
                Component {
                    DisplayPage {}
                }
            }
        },
        Component {
            // Network
            StackPage {
                Component {
                    NetworkPage {}
                }
                Component {
                    EthernetDetailPage {}
                }
                Component {
                    AddNetworkPage {}
                }
                Component {
                    NetworkDetailPage {}
                }
                Component {
                    AddVpnPage {}
                }
                Component {
                    AllNetworksPage {}
                }
                Component {
                    SavedNetworksPage {}
                }
                Component {
                    HotspotPage {}
                }
            }
        },
        Component {
            // Bluetooth
            StackPage {
                Component {
                    BluetoothPage {}
                }
                Component {
                    BtDeviceInfo {}
                }
                Component {
                    BluetoothPairing {}
                }
            }
        },
        Component {
            // Audio
            StackPage {
                Component {
                    AudioPage {}
                }
                Component {
                    AppVolumes {}
                }
            }
        },

        // System
        Component {
            PlaceholderComp {}
        },
        Component {
            PlaceholderComp {}
        },
        Component {
            // Power & idle
            StackPage {
                Component {
                    PowerIdlePage {}
                }
            }
        },
        Component {
            // Doctor
            StackPage {
                Component {
                    DoctorPage {}
                }
            }
        },

        // Shell
        Component {
            // Panels
            StackPage {
                Component {
                    PanelsPage {}
                }
                Component {
                    DashboardPanel {}
                }
                Component {
                    TaskbarPanel {}
                }
                Component {
                    LauncherPanel {}
                }
                Component {
                    SidebarPanel {}
                }
                Component {
                    UtilitiesPanel {}
                }

                // Taskbar component sub-pages
                Component {
                    BarWorkspaces {}
                }
                Component {
                    BarActiveWindow {}
                }
                Component {
                    BarTray {}
                }
                Component {
                    BarStatusIcons {}
                }
                Component {
                    BarClock {}
                }

                // Custom panels sub-pages
                Component {
                    DockPanel {}
                }
                Component {
                    OsdPanel {}
                }
                Component {
                    OverviewPanel {}
                }
                Component {
                    ScratchpadPanel {}
                }
                Component {
                    FocusPanel {}
                }
            }
        },
        Component {
            // Apps
            StackPage {
                Component {
                    AppsPage {}
                }
                Component {
                    AllApps {}
                }
                Component {
                    AppInfo {}
                }
            }
        },
        Component {
            // Notifications
            StackPage {
                Component {
                    NotificationsPage {}
                }
            }
        },
        Component {
            // Clipboard
            StackPage {
                Component {
                    ClipboardPage {}
                }
            }
        },
        Component {
            // Voice typing
            StackPage {
                Component {
                    VoiceTypingPage {}
                }
            }
        },
        Component {
            // Lock screen
            StackPage {
                Component {
                    LockScreenPage {}
                }
            }
        },
        Component {
            // Services
            StackPage {
                Component {
                    ServicesPage {}
                }
                Component {
                    CalendarPage {}
                }
            }
        },
        Component {
            // Language & region
            StackPage {
                Component {
                    LanguageAndRegion {}
                }
            }
        },
        Component {
            // AI & automation
            StackPage {
                Component {
                    AiPage {}
                }
            }
        },

        // About
        Component {
            StackPage {
                Component {
                    AboutPage {}
                }
            }
        }
    ]

    readonly property Component placeholderComp: Component {
        PlaceholderComp {}
    }

    component PlaceholderComp: Item {
        property NexusState nState // To avoid the warning from non-existent property

        ColumnLayout {
            anchors.centerIn: parent
            spacing: Tokens.padding.extraSmall

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "handyman"
                color: Colours.palette.m3outlineVariant
                fontStyle: Tokens.font.icon.extraLarge
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("Page under construction")
                color: Colours.palette.m3outlineVariant
                font: Tokens.font.title.large
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("This page will be available in a future update.")
                color: Colours.palette.m3outlineVariant
                font: Tokens.font.body.large
            }
        }
    }
}
