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
import qs.modules.nexus.pages.assets
import qs.modules.nexus.pages.audio
import qs.modules.nexus.pages.battery
import qs.modules.nexus.pages.bluetooth
import qs.modules.nexus.pages.monitors
import qs.modules.nexus.pages.network
import qs.modules.nexus.pages.panels
import qs.modules.nexus.pages.plugins
import qs.modules.nexus.pages.services
import qs.modules.nexus.pages.wallandstyle
import qs.modules.nexus.pages.panels.taskbar

QtObject {
    id: root

    readonly property list<Component> pageComps: [
        // Look & feel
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
                Component {
                    ColourSelect {}
                }
            }
        },
        Component {
            // NOTE(fork): Shell assets
            StackPage {
                Component {
                    AssetsPage {}
                }
                Component {
                    BottomTextsPage {}
                }
            }
        },

        // The shell itself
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

                // Notch settings sub-page
                Component {
                    NotchPanel {}
                }

                // Overview settings sub-page
                Component {
                    OverviewPanel {}
                }

                // Desktop shortcuts and widgets sub-page
                Component {
                    DesktopPanel {}
                }

                // Lock screen settings sub-page
                Component {
                    LockPanel {}
                }

                // Taskbar layout/entries sub-page
                Component {
                    BarLayout {}
                }

                // Session menu actions sub-page
                Component {
                    SessionPanel {}
                }

                // NOTE(fork): was the lock screen widgets sub-page, retired now that which widgets
                // a widget column shows is an option of the element itself (modules/lockeditor).
                // Kept as an empty slot so the sub-pages after it keep their numbers
                Component {
                    Item {}
                }

                // Desktop widget cards sub-page
                Component {
                    WidgetsPanel {}
                }

                // Pick a widget and a variant to add sub-page
                Component {
                    AddWidgetPanel {}
                }

                // Dashboard home page widgets sub-page
                Component {
                    DashWidgetsPanel {}
                }

                // Stock tickers, holdings and card value settings sub-page
                Component {
                    StocksPanel {}
                }

                // Progress milestone settings sub-page
                Component {
                    ProgressPanel {}
                }

                // System resources card readings sub-page
                Component {
                    SystemPanel {}
                }

                // Desktop visualizer settings sub-page
                Component {
                    EqualizerPanel {}
                }

                // Desktop lyrics settings sub-page
                Component {
                    LyricsPanel {}
                }

                // NOTE(fork): desktop right-click menu entries sub-page
                Component {
                    DeskMenuPanel {}
                }

                // NOTE(fork): the OSD page. It goes last in this stack so that adding it did not
                // shift the sub-page numbers of every page above it (see PanelsPage's rows)
                Component {
                    OsdPanel {}
                }

                // NOTE(fork): the dock's page, after the OSD's for the same reason
                Component {
                    DockPanel {}
                }
            }
        },
        Component {
            // Layout editor
            StackPage {
                Component {
                    LayoutPage {}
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
            // Services
            StackPage {
                Component {
                    ServicesPage {}
                }
                Component {
                    NotificationsPage {}
                }
                Component {
                    DiscordPage {}
                }
                Component {
                    NotificationSourcesPage {}
                }
            }
        },

        // Connections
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
                    NearbyMapPage {}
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
                Component {
                    BtNearbyMapPage {}
                }
            }
        },

        // Hardware
        Component {
            //Display / Monitors
            StackPage {
                Component {
                    MonitorsPane {}
                }
                Component {
                    MonitorDetail {}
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
        Component {
            // NOTE(fork): mouse and touchpad input configuration
            StackPage {
                Component {
                    InputPage {}
                }
            }
        },
        Component {
            // NOTE(fork): Hyprland keybinds
            StackPage {
                Component {
                    KeybindsPage {}
                }
            }
        },
        Component {
            // NOTE(fork): Power & battery
            StackPage {
                Component {
                    BatteryPage {}
                }
            }
        },
        Component {
            // NOTE(fork): Screen time
            StackPage {
                Component {
                    ScreenTimePage {}
                }
                Component {
                    UsageDetailPage {}
                }
                Component {
                    UsageHourPage {}
                }
            }
        },

        // System
        Component {
            // Language & region
            StackPage {
                Component {
                    LanguageAndRegion {}
                }
                Component {
                    WeatherLocation {}
                }
            }
        },
        Component {
            StackPage {
                Component {
                    UpdatesPage {}
                }
            }
        },
        Component {
            // Config export and import
            StackPage {
                Component {
                    ConfigsPage {}
                }
            }
        },
        Component {
            StackPage {
                Component {
                    PluginsPage {}
                }
                Component {
                    PluginDetailPage {}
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
