pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// Full-screen overlay (namespace caelestia-overview) showing every workspace as a
// column of window previews. Its own layer window so it can sit above everything and
// take keyboard focus, unlike the shared drawers window.
StyledWindow {
    id: root

    readonly property ScreenState screenState: ShellState.forScreen(screen)
    // Attached config lives on the content item, the same as every other window here
    readonly property bool open: (screenState?.overview ?? false) && (contentItem?.Config.overview.enabled ?? false)
    readonly property bool wanted: open || reveal > 0 || lift > 0

    // 0 when closed, 1 when fully open; drives the enter/leave animation. reveal fades the
    // scrim in, lift is how far the panel has morphed out of the left edge (see Content.qml)
    property real reveal: open ? 1 : 0
    property real lift: 0

    name: "overview"
    visible: wanted
    implicitWidth: screen.width
    implicitHeight: screen.height
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on reveal {
        Anim {
            // The scrim goes with the panel on the way out, rather than well ahead of it
            type: root.open ? Anim.FastEffects : Anim.DefaultEffects
        }
    }

    // NOTE(fork): opening springs out (overshooting a little and settling); closing eases back into
    // the edge with no overshoot. The spring on the way out covered most of the distance in its first
    // frames and then went past nothing, below zero - where the panel stops being drawn and the
    // window is put away - so it slammed into the edge and blinked out halfway through
    Anim {
        id: liftOpen

        target: root
        property: "lift"
        to: 1
        type: Anim.SlowSpatial
    }

    NumberAnimation {
        id: liftClose

        target: root
        property: "lift"
        to: 0
        // Gentle out of the middle, quickest halfway, gentle into the edge
        duration: PowerSaving.animations ? Tokens.anim.durations.large * 0.8 : 0
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
    }

    // The overview owns the screen while it is up, so nothing else stays open (or
    // competing for the keyboard) underneath it
    onOpenChanged: {
        if (open) {
            liftClose.stop();
            liftOpen.restart();
        } else {
            liftOpen.stop();
            liftClose.restart();
        }
        if (open && screenState) {
            screenState.launcher = false;
            screenState.dashboard = false;
            screenState.session = false;
            screenState.sidebar = false;
            screenState.utilities = false;
        }
    }

    HyprlandFocusGrab {
        active: root.open
        windows: [root]
        onCleared: {
            if (root.screenState)
                root.screenState.overview = false;
        }
    }

    Content {
        id: content

        anchors.fill: parent
        screen: root.screen
        screenState: root.screenState
        reveal: root.reveal
        lift: root.lift
    }
}
