import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components.controls
import qs.modules.nexus.common

// Sub-page numbers (openSubPage) refer to the order of the components in PageCompRegistry's Panels stack, so the
// rows below can be arranged freely without renumbering anything.
PageBase {
    id: root

    // What a hot corner can be set to do, ordered to match config::HotCornerAction (None, Overview,
    // Sidebar, Screenshot, Ocr, Lens, ColourPicker). A corner does one thing at most, so this is a
    // choice rather than a set of toggles
    readonly property list<MenuItem> cornerItems: [
        MenuItem {
            text: Tr.trCtx("Nothing", "hot corner action")
            icon: "block"
        },
        MenuItem {
            text: Tr.trCtx("Overview", "hot corner action")
            icon: "grid_view"
        },
        MenuItem {
            text: Tr.trCtx("Sidebar", "hot corner action")
            icon: "dock_to_right"
        },
        MenuItem {
            text: Tr.trCtx("Screenshot", "hot corner action")
            icon: "screenshot_monitor"
        },
        MenuItem {
            text: Tr.trCtx("OCR", "hot corner action")
            icon: "text_fields"
        },
        MenuItem {
            text: Tr.trCtx("Google Lens", "hot corner action")
            icon: "image_search"
        },
        MenuItem {
            text: Tr.trCtx("Colour picker", "hot corner action")
            icon: "colorize"
        }
    ]

    // NOTE(fork): the floor equalizer's placement and look (modules/background/FloorEqualizer.qml),
    // in the order of the config values they map to
    readonly property list<string> eqPositions: ["floor", "ceiling"]
    readonly property list<MenuItem> eqPositionItems: [
        MenuItem {
            text: Tr.trCtx("Floor", "equalizer position")
            icon: "vertical_align_bottom"
        },
        MenuItem {
            text: Tr.trCtx("Ceiling", "equalizer position")
            icon: "vertical_align_top"
        }
    ]
    readonly property list<string> eqStyles: ["bars", "wave", "line"]
    readonly property list<MenuItem> eqStyleItems: [
        MenuItem {
            text: Tr.trCtx("Bars", "equalizer style")
            icon: "equalizer"
        },
        MenuItem {
            text: Tr.trCtx("Wave", "equalizer style")
            icon: "waves"
        },
        MenuItem {
            text: Tr.trCtx("Line", "equalizer style")
            icon: "show_chart"
        }
    ]

    readonly property list<string> eqShapes: ["rounded", "square"]
    readonly property list<MenuItem> eqShapeItems: [
        MenuItem {
            text: Tr.trCtx("Rounded", "equalizer bar shape")
            icon: "rounded_corner"
        },
        MenuItem {
            text: Tr.trCtx("Square", "equalizer bar shape")
            icon: "crop_square"
        }
    ]

    readonly property list<string> eqColours: ["theme", "gradient", "chroma"]
    readonly property list<MenuItem> eqColourItems: [
        MenuItem {
            text: Tr.trCtx("Theme", "equalizer colours")
            icon: "palette"
        },
        MenuItem {
            text: Tr.trCtx("Gradient", "equalizer colours")
            icon: "gradient"
        },
        MenuItem {
            text: Tr.trCtx("Chroma", "equalizer colours")
            icon: "looks"
        }
    ]

    readonly property list<string> eqResponses: ["linear", "log", "sqrt", "exp"]
    readonly property list<MenuItem> eqResponseItems: [
        MenuItem {
            text: Tr.trCtx("Linear", "equalizer response")
            icon: "trending_flat"
        },
        MenuItem {
            text: Tr.trCtx("Logarithmic", "equalizer response")
            icon: "query_stats"
        },
        MenuItem {
            text: Tr.trCtx("Square root", "equalizer response")
            icon: "show_chart"
        },
        MenuItem {
            text: Tr.trCtx("Exponential", "equalizer response")
            icon: "trending_up"
        }
    ]

    title: Tr.tr("Panels")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // The bar and the panels that open from the screen edges
        SectionHeader {
            first: true
            text: Tr.tr("Bar & panels")
        }

        NavRow {
            first: true
            icon: "dock_to_bottom"
            text: Tr.tr("Taskbar")
            subtext: Config.bar.persistent ? Tr.tr("Always visible") : Config.bar.showOnHover ? Tr.tr("Reveal on hover") : Tr.tr("Reveal on drag")
            onClicked: root.nState.openSubPage(2)
        }

        NavRow {
            icon: "dashboard"
            text: Tr.tr("Dashboard")
            subtext: Config.dashboard.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(1)
        }

        NavRow {
            icon: "apps"
            text: Tr.tr("Launcher")
            subtext: Config.launcher.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(3)
        }

        NavRow {
            icon: "queue_music"
            text: Tr.tr("Notch")
            subtext: Config.notch.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(11)
        }

        NavRow {
            icon: "dock_to_right"
            text: Tr.tr("Sidebar")
            subtext: Config.sidebar.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(4)
        }

        NavRow {
            icon: "construction"
            text: Tr.tr("Utilities")
            subtext: Config.utilities.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(5)
        }

        NavRow {
            icon: "grid_view"
            text: Tr.tr("Overview")
            subtext: Config.overview.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(12)
        }

        NavRow {
            icon: "logout"
            text: Tr.tr("Session menu")
            subtext: Config.session.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.nState.openSubPage(16)
        }

        NavRow {
            last: true
            icon: "lock"
            text: Tr.tr("Lock screen")
            onClicked: root.nState.openSubPage(14)
        }

        // Screen corners
        SectionHeader {
            text: Tr.tr("Hot corners")
        }

        // The section sits well down a long page, and with the menus preferring the side with no room
        // they flip back and forth chasing their own height, so above is pinned as the preference here
        // the way the last row of the services page does
        SelectRow {
            first: true
            label: Tr.tr("Top left")
            subtext: Tr.tr("Hold the pointer in the top-left corner of the screen")
            menuOnTop: true
            fallbackIcon: "north_west"
            menuItems: root.cornerItems
            active: root.cornerItems[Config.hotCorners.topLeft]
            onSelected: item => GlobalConfig.hotCorners.topLeft = root.cornerItems.indexOf(item)
        }

        SelectRow {
            label: Tr.tr("Top right")
            subtext: Tr.tr("Hold the pointer in the top-right corner of the screen")
            menuOnTop: true
            fallbackIcon: "north_east"
            menuItems: root.cornerItems
            active: root.cornerItems[Config.hotCorners.topRight]
            onSelected: item => GlobalConfig.hotCorners.topRight = root.cornerItems.indexOf(item)
        }

        SelectRow {
            label: Tr.tr("Bottom left")
            subtext: Tr.tr("Hold the pointer in the bottom-left corner of the screen")
            menuOnTop: true
            fallbackIcon: "south_west"
            menuItems: root.cornerItems
            active: root.cornerItems[Config.hotCorners.bottomLeft]
            onSelected: item => GlobalConfig.hotCorners.bottomLeft = root.cornerItems.indexOf(item)
        }

        SelectRow {
            label: Tr.tr("Bottom right")
            subtext: Tr.tr("Hold the pointer in the bottom-right corner of the screen")
            menuOnTop: true
            fallbackIcon: "south_east"
            menuItems: root.cornerItems
            active: root.cornerItems[Config.hotCorners.bottomRight]
            onSelected: item => GlobalConfig.hotCorners.bottomRight = root.cornerItems.indexOf(item)
        }

        StepperRow {
            last: true
            label: Tr.tr("Corner size")
            subtext: Tr.tr("How far into the corner the pointer has to be, in pixels")
            value: GlobalConfig.hotCorners.size
            from: 2
            to: 40
            stepSize: 2
            onMoved: v => GlobalConfig.hotCorners.size = v
        }

        // NOTE(fork): what the frame around the screen shows
        SectionHeader {
            text: Tr.tr("Frame")
        }

        ToggleRow {
            first: true
            last: true
            // SEARCH: unread notification dot badge corner frame border
            text: Tr.tr("Unread dot")
            subtext: Tr.tr("A dot in the frame's top-right corner while there are notifications you haven't seen")
            checked: GlobalConfig.border.notifBadge
            onToggled: GlobalConfig.border.notifBadge = checked
        }

        // What sits on the wallpaper
        SectionHeader {
            text: Tr.tr("Wallpaper")
        }

        NavRow {
            first: true
            icon: "apps"
            text: Tr.tr("Desktop")
            subtext: Tr.tr("App shortcuts on the wallpaper")
            onClicked: root.nState.openSubPage(13)
        }

        NavRow {
            icon: "widgets"
            text: Tr.tr("Widgets")
            subtext: Tr.tr("The widget cards shown on the wallpaper")
            onClicked: root.nState.openSubPage(18)
        }

        ToggleRow {
            last: !GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: visualiser visualizer audio spectrum analyser wallpaper eq equaliser
            text: Tr.tr("Floor equalizer")
            subtext: Tr.tr("A large audio spectrum along the bottom or top of the screen")
            checked: GlobalConfig.background.floorEqualizer.enabled
            onToggled: GlobalConfig.background.floorEqualizer.enabled = checked
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: ceiling top bottom floor equalizer equaliser position
            label: Tr.tr("Equalizer position")
            subtext: Tr.tr("Along the bottom of the screen, or hanging from the top")
            menuOnTop: true
            fallbackIcon: "vertical_align_bottom"
            menuItems: root.eqPositionItems
            active: root.eqPositionItems[Math.max(0, root.eqPositions.indexOf(Config.background.floorEqualizer.position ?? "floor"))]
            onSelected: item => GlobalConfig.background.floorEqualizer.position = root.eqPositions[root.eqPositionItems.indexOf(item)]
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: wave line bars equalizer equaliser style mode
            label: Tr.tr("Equalizer style")
            subtext: Tr.tr("Bars, a filled wave, or just the wave's outline")
            menuOnTop: true
            fallbackIcon: "equalizer"
            menuItems: root.eqStyleItems
            active: root.eqStyleItems[Math.max(0, root.eqStyles.indexOf(Config.background.floorEqualizer.style ?? "bars"))]
            onSelected: item => GlobalConfig.background.floorEqualizer.style = root.eqStyles[root.eqStyleItems.indexOf(item)]
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled && (Config.background.floorEqualizer.style ?? "bars") === "bars"
            // SEARCH: square rounded round corners bar shape equalizer equaliser
            label: Tr.tr("Bar shape")
            subtext: Tr.tr("Rounded pills or square blocks")
            menuOnTop: true
            fallbackIcon: "crop_square"
            menuItems: root.eqShapeItems
            active: root.eqShapeItems[Math.max(0, root.eqShapes.indexOf(Config.background.floorEqualizer.barShape ?? "rounded"))]
            onSelected: item => GlobalConfig.background.floorEqualizer.barShape = root.eqShapes[root.eqShapeItems.indexOf(item)]
        }

        StepperRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // TRANSLATORS: bars of a spectrum analyser, not the taskbar
            // SEARCH: density resolution bars count detail equalizer equaliser
            label: Tr.tr("Equalizer density")
            subtext: Tr.tr("How many bars it is drawn with. Only this equalizer, not the other visualisers")
            value: (Config.background.floorEqualizer.bars ?? 0) > 0 ? Config.background.floorEqualizer.bars : GlobalConfig.services.visualiserBars
            from: 16
            to: 240
            stepSize: 8
            onMoved: v => GlobalConfig.background.floorEqualizer.bars = v
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: colour color chroma rainbow gradient hue rgb equalizer equaliser
            label: Tr.tr("Equalizer colours")
            subtext: Tr.tr("The theme colour, a gradient across the screen, or a slowly turning rainbow")
            menuOnTop: true
            fallbackIcon: "palette"
            menuItems: root.eqColourItems
            active: root.eqColourItems[Math.max(0, root.eqColours.indexOf(Config.background.floorEqualizer.colour ?? "theme"))]
            onSelected: item => GlobalConfig.background.floorEqualizer.colour = root.eqColours[root.eqColourItems.indexOf(item)]
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: algorithm logarithmic log linear exponential response curve decibel equalizer equaliser
            label: Tr.tr("Equalizer response")
            subtext: Tr.tr("How loudness maps to height. Logarithmic lifts quiet detail, exponential keeps only strong hits")
            menuOnTop: true
            fallbackIcon: "query_stats"
            menuItems: root.eqResponseItems
            active: root.eqResponseItems[Math.max(0, root.eqResponses.indexOf(Config.background.floorEqualizer.response ?? "linear"))]
            onSelected: item => GlobalConfig.background.floorEqualizer.response = root.eqResponses[root.eqResponseItems.indexOf(item)]
        }

        SliderRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            icon: "height"
            // SEARCH: amplitude height size tall equalizer equaliser
            label: Tr.tr("Equalizer amplitude")
            valueLabel: `${Math.round((Config.background.floorEqualizer.amplitude ?? 1) * 100)}%`
            value: Config.background.floorEqualizer.amplitude ?? 1
            from: 0.5
            to: 3
            stepSize: 0.1
            onMoved: v => GlobalConfig.background.floorEqualizer.amplitude = Math.round(v * 10) / 10
        }

        SliderRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            icon: "airwave"
            // SEARCH: smoothness smooth smoothing responsive snappy speed equalizer equaliser
            label: Tr.tr("Equalizer smoothness")
            valueLabel: `${Math.round((Config.background.floorEqualizer.smoothness ?? 1) * 100)}%`
            value: Config.background.floorEqualizer.smoothness ?? 1
            from: 0
            to: 2
            stepSize: 0.1
            onMoved: v => GlobalConfig.background.floorEqualizer.smoothness = Math.round(v * 10) / 10
        }

        ToggleRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            last: true
            // SEARCH: hide silent silence quiet idle equalizer equaliser auto
            text: Tr.tr("Hide when silent")
            subtext: Tr.tr("Fade the equalizer out while no audio is playing")
            checked: Config.background.floorEqualizer.autoHide ?? true
            onToggled: GlobalConfig.background.floorEqualizer.autoHide = checked
        }
    }
}
