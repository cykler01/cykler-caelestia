pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.containers
import qs.services
import qs.modules.bar as Bar

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar
    property var dock

    // The bar's zone replaces the plain border zone on whichever edge it is attached to
    ExclusionZone {
        anchors.left: true
        exclusiveZone: root.bar.onLeft ? root.bar.exclusiveZone : contentItem.Config.border.thickness
    }

    ExclusionZone {
        anchors.top: true
        exclusiveZone: root.bar.onTop ? root.bar.exclusiveZone : contentItem.Config.border.thickness
    }

    ExclusionZone {
        anchors.right: true
        exclusiveZone: root.bar.onRight ? root.bar.exclusiveZone : contentItem.Config.border.thickness
    }

    // NOTE(fork): with the dock set to keep windows off it, the space it takes is kept free as well
    ExclusionZone {
        anchors.bottom: true
        exclusiveZone: (root.bar.onBottom ? root.bar.exclusiveZone : contentItem.Config.border.thickness) + (DockPrefs.enabled && DockPrefs.windows === "reserve" ? root.dock?.shownHeight ?? 0 : 0)
    }

    component ExclusionZone: StyledWindow {
        screen: root.screen
        name: "border-exclusion"
        exclusiveZone: contentItem.Config.border.thickness
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1
    }
}
