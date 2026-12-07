pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// NOTE(fork): a click-through layer above windows, under the shell's own panels, that the festive
// plugins draw into: the snow resting on windows, the lights along the top of the screen, and the
// whole snowfall when it is set to fall in front of windows. Only mapped while one of those is on.
//
// It sits on the top layer and is created before the drawers (see shell.qml), so the bar, the
// border and every panel stay over it. Nothing in it takes input.
Variants {
    model: Screens.screens

    StyledWindow {
        id: win

        required property ShellScreen modelData

        readonly property var snowCfg: GlobalConfig.plugins.snow
        readonly property var lightsCfg: GlobalConfig.plugins.lights
        readonly property bool snowInFront: snowCfg.enabled && snowCfg.inFront
        readonly property bool lightsOnScreen: lightsCfg.enabled && lightsCfg.screen

        // Where the snow on windows is drawn; Background.qml's snow finds it through ShellState
        readonly property Item capLayer: caps
        readonly property var bgWin: ShellState.componentsFor(modelData)?.background ?? null

        screen: modelData
        name: "festive"
        visible: snowInFront || lightsOnScreen
        mask: Region {}
        surfaceFormat.opaque: false

        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        ShellState.ComponentRef {
            screen: win.modelData
            slot: "festive"
            component: win
        }

        // The whole snowfall, when it falls in front of windows. Otherwise it lives in the
        // background and only draws the snow on windows in here
        Loader {
            anchors.fill: parent
            asynchronous: true
            active: win.snowInFront

            sourceComponent: Snow {
                screen: win.modelData
                capLayer: caps
                // Snow on windows is switched off for now; see Background.qml
                windowCapLayer: null
                ledgeSource: win.bgWin?.snowLedges ?? null
                ledgesHidden: win.bgWin?.snowLedgesHidden ?? true
                ledgeOpacity: win.bgWin?.snowLedgeOpacity ?? 0
                ledgeRadius: Tokens.rounding.extraLarge
                floorInset: win.bgWin?.snowFloorInset ?? 0
                running: PowerSaving.animations
            }
        }

        Item {
            id: caps

            anchors.fill: parent
        }

        Item {
            id: insets

            // Space the bar takes on each edge (border thickness on edges without the bar)
            readonly property var barRef: ShellState.componentsFor(win.modelData)?.bar
            readonly property real barLeft: (barRef?.onLeft ? barRef.contentThickness : Config.border.thickness)
            readonly property real barRight: (barRef?.onRight ? barRef.contentThickness : Config.border.thickness)
            readonly property real barTop: (barRef?.onTop ? barRef.contentThickness : Config.border.thickness)
        }

        // Lights strung along the top edge, hanging off the border
        Loader {
            x: insets.barLeft
            y: insets.barTop - 2
            width: parent.width - insets.barLeft - insets.barRight
            active: win.lightsOnScreen

            sourceComponent: LightString {
                sag: 12
                animate: PowerSaving.animations
            }
        }
    }
}
