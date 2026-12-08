pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.dashboard
import qs.modules.nexus.common

// NOTE(fork): the settings the desktop editor's drawer opens on for a panel: the handful that
// change how it looks and behaves, all on one page, as plain switches and steppers. Nexus's own
// page for the panel is a long list that leads off into sub-pages (the dashboard's grid size was
// three levels down), which is a lot to dig through while looking at the panel itself. Everything
// else is still there, a tap away under "All settings" at the bottom.
StyledFlickable {
    id: root

    // Which panel: "dashboard", "taskbar", "sidebar" or "utilities"
    required property string panel
    required property var screenState

    signal allSettings

    flickableDirection: Flickable.VerticalFlick
    contentHeight: column.implicitHeight
    clip: true

    ColumnLayout {
        id: column

        width: root.width
        spacing: Tokens.spacing.extraSmall / 2

        // ── Dashboard ──────────────────────────────────────────────────────────────────────────

        SectionHeader {
            visible: root.panel === "dashboard"
            first: true
            text: Tr.tr("Add to the dashboard")
        }

        Loader {
            Layout.fillWidth: true
            active: root.panel === "dashboard"
            visible: active

            sourceComponent: DeskDashTray {
                screenState: root.screenState
            }
        }

        SectionHeader {
            visible: root.panel === "dashboard"
            text: Tr.tr("Home grid")
        }

        StepperRow {
            visible: root.panel === "dashboard"
            first: true
            label: Tr.tr("Columns")
            value: Config.dashboard.gridColumns
            from: Math.max(4, ...Config.dashboard.grid.values.map(e => e.x + e.w))
            to: 16
            onMoved: v => GlobalConfig.dashboard.gridColumns = Math.round(v)
        }

        StepperRow {
            visible: root.panel === "dashboard"
            last: true
            label: Tr.tr("Rows")
            value: Config.dashboard.gridRows
            from: Math.max(2, ...Config.dashboard.grid.values.map(e => e.y + e.h))
            to: 12
            onMoved: v => GlobalConfig.dashboard.gridRows = Math.round(v)
        }

        RowLayout {
            visible: root.panel === "dashboard"
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Hold a card to move or resize it")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }

            TextButton {
                text: Tr.tr("Reset layout")
                type: TextButton.Tonal
                onClicked: DashTiles.resetLayout()
            }
        }

        SectionHeader {
            visible: root.panel === "dashboard"
            text: Tr.tr("Tabs")
        }

        ToggleRow {
            visible: root.panel === "dashboard"
            first: true
            text: Tr.tr("Media")
            checked: Config.dashboard.showMedia
            onToggled: GlobalConfig.dashboard.showMedia = checked
        }

        ToggleRow {
            visible: root.panel === "dashboard"
            text: Tr.tr("Performance")
            checked: Config.dashboard.showPerformance
            onToggled: GlobalConfig.dashboard.showPerformance = checked
        }

        ToggleRow {
            visible: root.panel === "dashboard"
            last: true
            text: Tr.tr("Weather")
            checked: Config.dashboard.showWeather
            onToggled: GlobalConfig.dashboard.showWeather = checked
        }

        SectionHeader {
            visible: root.panel === "dashboard"
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            visible: root.panel === "dashboard"
            first: true
            text: Tr.tr("Open on hover")
            checked: Config.dashboard.showOnHover
            onToggled: GlobalConfig.dashboard.showOnHover = checked
        }

        ToggleRow {
            visible: root.panel === "dashboard"
            text: Tr.tr("Analogue clock")
            checked: Config.dashboard.analogueClock
            onToggled: GlobalConfig.dashboard.analogueClock = checked
        }

        ToggleRow {
            visible: root.panel === "dashboard"
            last: true
            text: Tr.tr("Clock seconds")
            checked: Config.dashboard.showClockSeconds
            onToggled: GlobalConfig.dashboard.showClockSeconds = checked
        }

        // ── Taskbar ────────────────────────────────────────────────────────────────────────────

        SectionHeader {
            visible: root.panel === "taskbar"
            first: true
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            visible: root.panel === "taskbar"
            first: true
            text: Tr.tr("Always visible")
            checked: Config.bar.persistent
            onToggled: GlobalConfig.bar.persistent = checked
        }

        ToggleRow {
            visible: root.panel === "taskbar"
            text: Tr.tr("Show on hover")
            checked: Config.bar.showOnHover
            onToggled: GlobalConfig.bar.showOnHover = checked
        }

        ToggleRow {
            visible: root.panel === "taskbar"
            last: true
            text: Tr.tr("Hide the middle on an empty desktop")
            checked: Config.bar.hideMiddleOnDesktop
            onToggled: GlobalConfig.bar.hideMiddleOnDesktop = checked
        }

        SectionHeader {
            visible: root.panel === "taskbar"
            text: Tr.tr("Scroll on the bar to change")
        }

        ToggleRow {
            visible: root.panel === "taskbar"
            first: true
            text: Tr.tr("Workspaces")
            checked: Config.bar.scrollActions.workspaces
            onToggled: GlobalConfig.bar.scrollActions.workspaces = checked
        }

        ToggleRow {
            visible: root.panel === "taskbar"
            text: Tr.tr("Volume")
            checked: Config.bar.scrollActions.volume
            onToggled: GlobalConfig.bar.scrollActions.volume = checked
        }

        ToggleRow {
            visible: root.panel === "taskbar"
            last: true
            text: Tr.tr("Brightness")
            checked: Config.bar.scrollActions.brightness
            onToggled: GlobalConfig.bar.scrollActions.brightness = checked
        }

        // ── Sidebar ────────────────────────────────────────────────────────────────────────────

        SectionHeader {
            visible: root.panel === "sidebar"
            first: true
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            visible: root.panel === "sidebar"
            first: true
            text: Tr.tr("Open on hover")
            checked: Config.sidebar.showOnHover
            onToggled: GlobalConfig.sidebar.showOnHover = checked
        }

        ToggleRow {
            visible: root.panel === "sidebar"
            last: true
            text: Tr.tr("Full height")
            checked: Config.sidebar.fullHeight
            onToggled: GlobalConfig.sidebar.fullHeight = checked
        }

        SectionHeader {
            visible: root.panel === "sidebar"
            text: Tr.tr("Tabs")
        }

        ToggleRow {
            visible: root.panel === "sidebar"
            first: true
            text: Tr.tr("Checklist")
            checked: Config.sidebar.todo ?? true
            onToggled: GlobalConfig.sidebar.todo = checked
        }

        ToggleRow {
            visible: root.panel === "sidebar"
            text: Tr.tr("Notes")
            checked: Config.sidebar.notes ?? true
            onToggled: GlobalConfig.sidebar.notes = checked
        }

        ToggleRow {
            visible: root.panel === "sidebar"
            last: true
            text: Tr.tr("Dino game")
            checked: Config.sidebar.dinoGame
            onToggled: GlobalConfig.sidebar.dinoGame = checked
        }

        // ── Utilities ──────────────────────────────────────────────────────────────────────────

        SectionHeader {
            visible: root.panel === "utilities"
            first: true
            text: Tr.tr("Quick toggles")
        }

        StepperRow {
            visible: root.panel === "utilities"
            first: true
            last: true
            label: Tr.tr("Toggles per row")
            value: Config.utilities.cards.toggleColumns
            from: 1
            to: 6
            onMoved: v => GlobalConfig.utilities.cards.toggleColumns = Math.round(v)
        }

        StyledText {
            visible: root.panel === "utilities"
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            text: Tr.tr("Drag a card's edge in the panel to resize it. Which cards show, their order and which toggles they hold are under All settings.")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
        }

        // ── Every panel ────────────────────────────────────────────────────────────────────────

        SectionHeader {
            text: Tr.tr("More")
        }

        NavRow {
            Layout.fillWidth: true
            first: true
            last: true
            icon: "tune"
            text: Tr.tr("All settings")
            subtext: Tr.tr("Everything else for this panel")
            onClicked: root.allSettings()
        }
    }
}
