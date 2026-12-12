pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

// NOTE(fork): one window in the Alt+Tab switcher. A live picture of it, the app's own icon in the
// middle and the window's title along the foot, outlined in the primary colour while it is the
// window a release would go to.
ClippingRectangle {
    id: root

    required property var client
    required property bool selected
    required property int cardWidth
    required property int cardHeight
    // Only ask for live pictures while the switcher is up, rather than all the time
    required property bool capturing

    readonly property var ipc: root.client?.lastIpcObject
    // Looked up here rather than through Icons.getAppIcon, which hands the theme a fallback name
    // and always ends up rendering that instead of the app's own icon
    readonly property string appIconName: DesktopEntries.heuristicLookup(root.ipc?.class ?? "")?.icon ?? ""
    readonly property string appIcon: root.appIconName !== "" && Quickshell.hasThemeIcon(root.appIconName) ? Quickshell.iconPath(root.appIconName) : ""
    readonly property real iconSize: Math.round(Math.min(48, Math.min(root.width, root.height) * 0.3))

    signal picked
    signal hovered

    implicitWidth: root.cardWidth
    implicitHeight: root.cardHeight
    radius: Tokens.rounding.medium
    color: Colours.tPalette.m3surfaceContainerHighest
    border.width: root.selected ? 3 : 2
    border.color: root.selected ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.8)
    scale: root.selected ? 1.04 : 1

    Behavior on scale {
        Anim {
            type: Anim.FastSpatial
        }
    }

    ScreencopyView {
        anchors.fill: parent
        captureSource: root.client?.wayland ?? null
        live: root.capturing
        constraintSize: Qt.size(root.width, root.height)
    }

    IconImage {
        anchors.centerIn: parent
        asynchronous: true
        implicitSize: root.iconSize
        source: root.appIcon
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: title.implicitHeight + Tokens.padding.small * 2
        color: Qt.alpha(Colours.palette.m3surfaceContainerHighest, 0.9)

        StyledText {
            id: title

            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            text: root.ipc?.title ?? ""
            font: Tokens.font.label.small
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
    }

    StateLayer {
        hoverEnabled: true
        onEntered: root.hovered()
        onClicked: root.picked()
    }
}
