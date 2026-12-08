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

    readonly property list<string> backdropOptions: ["none", "outline", "pill"]
    readonly property list<MenuItem> backdropItems: [
        MenuItem {
            text: Tr.tr("None")
            icon: "visibility_off"
        },
        MenuItem {
            text: Tr.tr("Outline")
            icon: "border_color"
        },
        MenuItem {
            text: Tr.tr("Pill")
            icon: "rounded_corner"
        }
    ]

    readonly property list<string> positionOptions: ["top", "center", "bottom"]
    readonly property list<MenuItem> positionItems: [
        MenuItem {
            text: Tr.tr("Top")
            icon: "vertical_align_top"
        },
        MenuItem {
            text: Tr.tr("Center")
            icon: "vertical_align_center"
        },
        MenuItem {
            text: Tr.tr("Bottom")
            icon: "vertical_align_bottom"
        }
    ]

    readonly property list<string> colourOptions: ["theme", "light", "dark"]
    readonly property list<MenuItem> colourItems: [
        MenuItem {
            text: Tr.tr("Theme")
            icon: "palette"
        },
        MenuItem {
            text: Tr.tr("Light")
            icon: "light_mode"
        },
        MenuItem {
            text: Tr.tr("Dark")
            icon: "dark_mode"
        }
    ]

    title: Tr.tr("Lyrics")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Lyrics")
        }

        ToggleRow {
            first: true
            last: !GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics desktop lyrics song text music wallpaper
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Show synced lyrics on the wallpaper")
            checked: GlobalConfig.background.desktopLyrics.enabled
            onToggled: GlobalConfig.background.desktopLyrics.enabled = checked
        }

        ToggleRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics hide windows open tile auto wallpaper
            text: Tr.tr("Hide when windows are open")
            subtext: Tr.tr("Fade the lyrics out while the workspace has windows on it")
            checked: Config.background.desktopLyrics.hideWithWindows ?? true
            onToggled: GlobalConfig.background.desktopLyrics.hideWithWindows = checked
        }

        ToggleRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            last: true
            // SEARCH: lyrics hide silent silence paused quiet auto
            text: Tr.tr("Hide when silent")
            subtext: Tr.tr("Fade the lyrics out while no audio is playing")
            checked: Config.background.desktopLyrics.autoHide ?? true
            onToggled: GlobalConfig.background.desktopLyrics.autoHide = checked
        }

        SectionHeader {
            visible: GlobalConfig.background.desktopLyrics.enabled
            text: Tr.tr("Appearance")
        }

        SelectRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            first: true
            // SEARCH: lyrics backdrop background pill shadow none contrast readable
            label: Tr.tr("Backdrop")
            subtext: Tr.tr("Add a backing behind the lines so they stay readable over busy wallpapers")
            menuOnTop: true
            fallbackIcon: "rounded_corner"
            menuItems: root.backdropItems
            active: root.backdropItems[Math.max(0, root.backdropOptions.indexOf(Config.background.desktopLyrics.backdrop ?? "none"))]
            onSelected: item => GlobalConfig.background.desktopLyrics.backdrop = root.backdropOptions[root.backdropItems.indexOf(item)]
        }

        SliderRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            enabled: (Config.background.desktopLyrics.backdrop ?? "none") !== "none"
            // SEARCH: lyrics pill outline backdrop stroke opacity transparency alpha glass
            icon: "blur_on"
            label: Tr.tr("Backdrop opacity")
            valueLabel: `${Math.round((Config.background.desktopLyrics.backdropOpacity ?? 0.85) * 100)}%`
            value: Config.background.desktopLyrics.backdropOpacity ?? 0.85
            from: 0.1
            to: 1
            stepSize: 0.05
            onMoved: v => GlobalConfig.background.desktopLyrics.backdropOpacity = Math.round(v * 100) / 100
        }

        SliderRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            enabled: (Config.background.desktopLyrics.backdrop ?? "none") !== "none"
            // SEARCH: lyrics pill outline backdrop size thickness padding width
            icon: "line_weight"
            label: Tr.tr("Backdrop size")
            valueLabel: `${Math.round((Config.background.desktopLyrics.backdropSize ?? 1) * 100)}%`
            value: Config.background.desktopLyrics.backdropSize ?? 1
            from: 0.5
            to: 2
            stepSize: 0.1
            onMoved: v => GlobalConfig.background.desktopLyrics.backdropSize = Math.round(v * 10) / 10
        }

        SelectRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics position bottom center top placement wallpaper
            label: Tr.tr("Position")
            subtext: Tr.tr("Where on the wallpaper the lyrics sit")
            menuOnTop: true
            fallbackIcon: "vertical_align_top"
            menuItems: root.positionItems
            active: root.positionItems[Math.max(0, root.positionOptions.indexOf(Config.background.desktopLyrics.position ?? "bottom"))]
            onSelected: item => GlobalConfig.background.desktopLyrics.position = root.positionOptions[root.positionItems.indexOf(item)]
        }

        SelectRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics colour color theme light dark white contrast
            label: Tr.tr("Lyrics colour")
            subtext: Tr.tr("Use the theme accent, bright white, or dark text")
            menuOnTop: true
            fallbackIcon: "palette"
            menuItems: root.colourItems
            active: root.colourItems[Math.max(0, root.colourOptions.indexOf(Config.background.desktopLyrics.colour ?? "theme"))]
            onSelected: item => GlobalConfig.background.desktopLyrics.colour = root.colourOptions[root.colourItems.indexOf(item)]
        }

        SliderRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics size scale font text larger smaller
            icon: "format_size"
            label: Tr.tr("Text size")
            valueLabel: `${Math.round((Config.background.desktopLyrics.scale ?? 1) * 100)}%`
            value: Config.background.desktopLyrics.scale ?? 1
            from: 0.8
            to: 1.8
            stepSize: 0.1
            onMoved: v => GlobalConfig.background.desktopLyrics.scale = Math.round(v * 10) / 10
        }

        SliderRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            last: true
            // SEARCH: lyrics opacity transparency alpha fade
            icon: "opacity"
            label: Tr.tr("Lyrics opacity")
            valueLabel: `${Math.round((Config.background.desktopLyrics.opacity ?? 1) * 100)}%`
            value: Config.background.desktopLyrics.opacity ?? 1
            from: 0.2
            to: 1
            stepSize: 0.05
            onMoved: v => GlobalConfig.background.desktopLyrics.opacity = Math.round(v * 100) / 100
        }
    }
}
