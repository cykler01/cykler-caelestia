pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// NOTE(fork): the Alt+Tab window switcher (see Switcher.qml for the cycling itself). A layer of
// its own per screen, drawn only on the focused monitor, so the pictures can sit over everything
// and take the keyboard for Escape and Enter.
StyledWindow {
    id: root

    readonly property bool open: Switcher.open && (Hypr.monitorFor(root.screen)?.name ?? "") === Switcher.monitorName
    // 0 while closed, 1 while up; fades the scrim and the cards in and out
    property real reveal: root.open ? 1 : 0

    name: "switcher"
    visible: root.reveal > 0.01
    implicitWidth: screen.width
    implicitHeight: screen.height
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    // The cards are made over, and the keyboard handed to them, as it opens. A moment later, so
    // the window is on screen and has its focus
    onOpenChanged: {
        if (!root.open)
            return;
        Qt.callLater(() => grid.forceActiveFocus());
    }

    Behavior on reveal {
        Anim {
            type: Anim.FastEffects
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colours.palette.m3scrim, 0.55 * root.reveal)
    }

    HyprlandFocusGrab {
        active: root.open
        windows: [root]
        onCleared: Switcher.cancel()
    }

    Flow {
        id: grid

        // As many cards across as there are windows, up to five, each as wide as the row allows
        readonly property int windowCount: Switcher.windows.length
        readonly property int perRow: Math.max(1, Math.min(grid.windowCount, 5))
        readonly property real cardWidth: Math.max(120, Math.floor(Math.min(300, (root.width * 0.86 - Tokens.spacing.medium * (grid.perRow - 1)) / grid.perRow)))

        anchors.centerIn: parent
        width: root.perRow * root.cardWidth + (root.perRow - 1) * Tokens.spacing.medium
        height: childrenRect.height
        spacing: Tokens.spacing.medium
        focus: true

        Keys.onEscapePressed: Switcher.cancel()
        Keys.onReturnPressed: Switcher.commit()
        Keys.onEnterPressed: Switcher.commit()

        Repeater {
            model: Switcher.windows

            Card {
                required property var modelData
                required property int index

                client: modelData
                selected: index === Switcher.index
                cardWidth: Math.round(grid.cardWidth)
                cardHeight: Math.round(grid.cardWidth * 0.62)
                capturing: root.open
                onPicked: Switcher.pick(index)
                onHovered: Switcher.index = index
            }
        }
    }
}
