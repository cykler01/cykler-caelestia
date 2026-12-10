pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.modules.nexus.common

PageBase {
    id: root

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

    title: Tr.tr("Desktop visualizer")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Desktop visualizer")
        }

        ToggleRow {
            first: true
            last: !GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: visualiser visualizer audio spectrum analyser wallpaper eq equaliser
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("A large audio spectrum along the bottom or top of the screen")
            checked: GlobalConfig.background.floorEqualizer.enabled
            onToggled: GlobalConfig.background.floorEqualizer.enabled = checked
        }

        ToggleRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: hide windows open tile equalizer equaliser visualiser visualizer auto
            text: Tr.tr("Hide when windows are open")
            subtext: Tr.tr("Fade the visualizer out while the workspace has windows on it")
            checked: Config.background.floorEqualizer.hideWithWindows ?? false
            onToggled: GlobalConfig.background.floorEqualizer.hideWithWindows = checked
        }

        ToggleRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            last: true
            // SEARCH: hide silent silence quiet idle equalizer equaliser auto
            text: Tr.tr("Hide when silent")
            subtext: Tr.tr("Fade the visualizer out while no audio is playing")
            checked: Config.background.floorEqualizer.autoHide ?? true
            onToggled: GlobalConfig.background.floorEqualizer.autoHide = checked
        }

        SectionHeader {
            visible: GlobalConfig.background.floorEqualizer.enabled
            text: Tr.tr("Appearance")
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            first: true
            // SEARCH: ceiling top bottom floor equalizer equaliser position
            label: Tr.tr("Visualizer position")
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
            label: Tr.tr("Visualizer style")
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
            fallbackIcon: "rounded_corner"
            menuItems: root.eqShapeItems
            active: root.eqShapeItems[Math.max(0, root.eqShapes.indexOf(Config.background.floorEqualizer.barShape ?? "rounded"))]
            onSelected: item => GlobalConfig.background.floorEqualizer.barShape = root.eqShapes[root.eqShapeItems.indexOf(item)]
        }

        StepperRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // TRANSLATORS: bars of a spectrum analyser, not the taskbar
            // SEARCH: density resolution bars count detail equalizer equaliser
            label: Tr.tr("Visualizer density")
            subtext: Tr.tr("How many bars it is drawn with. Only this visualizer, not the others")
            value: (Config.background.floorEqualizer.bars ?? 0) > 0 ? Config.background.floorEqualizer.bars : GlobalConfig.services.visualiserBars
            from: 16
            to: 240
            stepSize: 8
            onMoved: v => GlobalConfig.background.floorEqualizer.bars = v
        }

        SelectRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            // SEARCH: colour color chroma rainbow gradient hue rgb equalizer equaliser
            label: Tr.tr("Visualizer colours")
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
            label: Tr.tr("Visualizer response")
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
            label: Tr.tr("Visualizer amplitude")
            valueLabel: `${Math.round((Config.background.floorEqualizer.amplitude ?? 1) * 100)}%`
            value: Config.background.floorEqualizer.amplitude ?? 1
            from: 0.5
            to: 3
            stepSize: 0.1
            onMoved: v => GlobalConfig.background.floorEqualizer.amplitude = Math.round(v * 10) / 10
        }

        SliderRow {
            visible: GlobalConfig.background.floorEqualizer.enabled
            last: true
            icon: "airwave"
            // SEARCH: smoothness smooth smoothing responsive snappy speed equalizer equaliser
            label: Tr.tr("Visualizer smoothness")
            valueLabel: `${Math.round((Config.background.floorEqualizer.smoothness ?? 1) * 100)}%`
            value: Config.background.floorEqualizer.smoothness ?? 1
            from: 0
            to: 2
            stepSize: 0.1
            onMoved: v => GlobalConfig.background.floorEqualizer.smoothness = Math.round(v * 10) / 10
        }
    }
}
