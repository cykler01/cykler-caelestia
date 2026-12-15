pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the dock's settings (modules/dock, services/DockPrefs.qml)
PageBase {
    id: root

    // Ordered to match DockPrefs.styles
    readonly property list<MenuItem> styleItems: [
        MenuItem {
            text: Tr.trCtx("Attached", "dock style")
            icon: "dock_to_bottom"
        },
        MenuItem {
            text: Tr.trCtx("Floating", "dock style")
            icon: "picture_in_picture_alt"
        }
    ]

    // Ordered to match DockPrefs.windowModes
    readonly property list<MenuItem> windowItems: [
        MenuItem {
            text: Tr.trCtx("Hide behind windows", "dock window mode")
            icon: "visibility_off"
        },
        MenuItem {
            text: Tr.trCtx("Keep windows above it", "dock window mode")
            icon: "vertical_align_top"
        }
    ]

    title: Tr.tr("Dock")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            last: true
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Your favourite apps and open windows along the bottom of the screen. Favourites are the ones starred in the launcher")
            checked: DockPrefs.enabled
            onToggled: DockPrefs.setEnabled(checked)
        }

        SectionHeader {
            text: Tr.tr("Appearance")
        }

        SelectRow {
            first: true
            last: true
            label: Tr.tr("Style")
            subtext: Tr.tr("Attached grows out of the bottom of the frame; floating sits a little above it")
            menuItems: root.styleItems
            active: root.styleItems[Math.max(0, DockPrefs.styles.indexOf(DockPrefs.style))] ?? root.styleItems[0]
            onSelected: item => DockPrefs.setStyle(DockPrefs.styles[root.styleItems.indexOf(item)] ?? DockPrefs.styles[0])
        }

        SectionHeader {
            text: Tr.tr("Windows")
        }

        SelectRow {
            first: true
            last: true
            label: Tr.tr("With windows open")
            subtext: Tr.tr("Hide it while a window is over it, or keep its space free so windows sit above it. A floating window over it always hides it; point at the bottom edge to bring it back")
            menuItems: root.windowItems
            active: root.windowItems[Math.max(0, DockPrefs.windowModes.indexOf(DockPrefs.windows))] ?? root.windowItems[0]
            onSelected: item => DockPrefs.setWindows(DockPrefs.windowModes[root.windowItems.indexOf(item)] ?? DockPrefs.windowModes[0])
        }
    }
}
