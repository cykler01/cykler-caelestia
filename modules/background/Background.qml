pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.services
import qs.modules.festive

Variants {
    model: Screens.screens.filter(s => GlobalConfig.forScreen(s.name).background.enabled)

    StyledWindow {
        id: win

        required property ShellScreen modelData

        screen: modelData
        name: "background"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: contentItem.Config.background.wallpaperEnabled ? WlrLayer.Background : WlrLayer.Bottom
        // The sticky note needs keys to be typed into, and move mode needs them for Escape. Anywhere
        // else a click on the desktop should leave the focused window alone
        WlrLayershell.keyboardFocus: (widgetsLoader.item?.wantsKeyboard ?? false) || (widgetsLoader.rearranging ?? false) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: contentItem.Config.background.wallpaperEnabled ? "black" : "transparent"
        surfaceFormat.opaque: false

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        // NOTE(fork): where the pointer is over the desktop, for the snow to be brushed off with it.
        // On the window's root so it sees the pointer over the cards and the clock as well as the
        // wallpaper; it only watches, so every click still goes where it went before
        HoverHandler {
            id: deskHover

            blocking: false
        }

        // NOTE(fork): on an empty workspace the drawers window takes the pointer for its drag-to-open
        // strip below the border, which is right where the top row of cards keeps its snow. Its
        // Interactions area tracks the pointer over the whole screen in the same coordinates as this
        // window, so the snow borrows that while the desktop itself can't see the pointer - unless
        // a panel is open on top, where sweeping it shouldn't touch snow hidden behind
        readonly property var drawersPointer: ShellState.componentsFor(modelData)?.interactionWrapper ?? null
        readonly property bool snowPointerFromDrawers: !deskHover.hovered && (drawersPointer?.containsMouse ?? false) && !(widgetsLoader.screenState?.dashboard ?? false) && !(widgetsLoader.screenState?.launcher ?? false)
        readonly property bool snowPointerActive: deskHover.hovered || snowPointerFromDrawers
        readonly property point snowPointer: snowPointerFromDrawers ? Qt.point(drawersPointer.mouseX, drawersPointer.mouseY) : deskHover.point.position

        // NOTE(fork): what the snow needs to know about the widgets, here so the festive layer can
        // read it as well when the snow falls in front of windows (see modules/festive)
        readonly property var snowLedges: widgetsLoader.item?.snowLedges ?? null
        readonly property bool snowLedgesHidden: !widgetsLoader.item || (widgetsLoader.item.snowPaused ?? false) || !widgetsLoader.visible
        readonly property real snowLedgeOpacity: widgetsLoader.opacity
        readonly property real snowFloorInset: insets.barBottom

        // Move mode is a mode, not a saved preference: it shouldn't survive the shell restarting
        Component.onCompleted: {
            if (widgetsLoader.screenState)
                widgetsLoader.screenState.widgetEdit = false;
        }

        ShellState.ComponentRef {
            screen: win.screen
            slot: "background"
            component: win
        }

        Item {
            id: insets

            // Space the bar takes on each edge (border thickness on edges without the bar)
            readonly property var barRef: ShellState.componentsFor(win.screen)?.bar
            readonly property real barLeft: (barRef?.onLeft ? barRef.contentThickness : Config.border.thickness)
            readonly property real barRight: (barRef?.onRight ? barRef.contentThickness : Config.border.thickness)
            readonly property real barTop: (barRef?.onTop ? barRef.contentThickness : Config.border.thickness)
            readonly property real barBottom: (barRef?.onBottom ? barRef.contentThickness : Config.border.thickness)

            // Whether tiled (non-floating) windows are covering this monitor's desktop; floating ones leave it visible
            readonly property var monitor: Hypr.monitorFor(win.screen)
            readonly property bool occupied: !(monitor?.activeWorkspace?.toplevels?.values.every(t => t.lastIpcObject?.floating) ?? true)

            // Smoothed 0..1 visibility, shared so icons and widgets animate in sync
            property real occupiedProg: occupied ? 1 : 0
            // How far into rearranging the widgets the desktop is, so the soft blur behind the grid
            // comes and goes with the grid instead of popping in on one frame
            property real editProg: (widgetsLoader.screenState?.widgetEdit ?? false) ? 1 : 0

            function revealFor(hideWithWindows: bool): real {
                return hideWithWindows ? 1 - occupiedProg : 1;
            }

            // Rearranging only makes sense on a desktop that can be seen. The surface sits under
            // every window, so a window opening over it would otherwise leave the mode running
            // unseen behind it, still holding the keyboard for its Escape
            onOccupiedChanged: {
                const state = widgetsLoader.screenState;
                if (occupied && state?.widgetEdit)
                    state.widgetEdit = false;
            }

            Behavior on occupiedProg {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Behavior on editProg {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        // The same from the other side: asked for (from the launcher) while windows cover the
        // desktop, the mode is turned straight back down rather than opened where nobody can see it
        Connections {
            function onWidgetEditChanged(): void {
                const state = widgetsLoader.screenState;
                if (!state?.widgetEdit || !insets.occupied)
                    return;

                state.widgetEdit = false;
                Toaster.toast(Tr.tr("Desktop is covered"), Tr.tr("Clear the windows off this workspace to rearrange widgets"), "widgets", Toast.Info);
            }

            target: widgetsLoader.screenState
            ignoreUnknownSignals: true
        }

        Item {
            id: behindClock

            anchors.fill: parent

            // Press and hold the bare wallpaper to change it, so the switcher is reachable from the
            // desktop itself rather than only through the launcher's command. Lowest of the window's
            // children, so a hold on the clock, an icon or a widget belongs to that instead, and only
            // while the desktop is uncovered: with windows over it there is no wallpaper to press on
            MouseArea {
                anchors.fill: parent
                enabled: !insets.occupied
                onPressAndHold: {
                    const state = ShellState.forScreen(win.modelData);
                    if (!state)
                        return;

                    state.launcherSearchRequest = `${GlobalConfig.launcher.actionPrefix}wallpaper `;
                    state.launcher = true;
                }
            }

            Loader {
                id: wallpaper

                asynchronous: true

                anchors.fill: parent
                active: Config.background.wallpaperEnabled

                sourceComponent: Wallpaper {}
            }

            Visualiser {
                anchors.fill: parent
                screen: win.modelData
                wallpaper: wallpaper
            }
        }

        // NOTE(fork): the desktop softens while the widget layout is being rearranged, so the snapping
        // grid and the cards have something quiet behind them. The whole wallpaper layer is captured
        // rather than just the image, so the visualiser goes soft with it instead of staying sharp
        // over it; it only exists for as long as the mode does, and is skipped where blur is off
        Loader {
            id: editBlur

            anchors.fill: parent
            active: insets.editProg > 0 && PowerSaving.blur
            opacity: insets.editProg

            sourceComponent: MultiEffect {
                source: ShaderEffectSource {
                    sourceItem: behindClock
                    live: true
                }

                blurEnabled: true
                blur: 0.6
                blurMax: 64
                autoPaddingEnabled: false
            }
        }

        // NOTE(fork): the floor equalizer sits above the wallpaper but under the clock, the
        // shortcuts and the widget cards, so they still read over it
        Loader {
            id: floorEqualizer

            // Only as tall as the strip itself: a full-screen loader would resize the item to the
            // whole screen and stretch the bars to the top edge
            readonly property bool ceiling: (Config.background.floorEqualizer.position ?? "floor") === "ceiling"

            anchors.left: parent.left
            anchors.right: parent.right
            // On the ceiling it hangs from just under the top bar, which would otherwise cover it
            anchors.bottom: ceiling ? undefined : parent.bottom
            anchors.top: ceiling ? parent.top : undefined
            anchors.topMargin: ceiling ? insets.barTop : 0
            height: item?.implicitHeight ?? 0
            asynchronous: true
            active: Config.background.floorEqualizer.enabled

            sourceComponent: FloorEqualizer {
                screen: win.modelData
            }
        }

        // NOTE(fork): the snow plugin. The flakes fall here, under the clock, the cards and every
        // window; the snow that settles on the cards is drawn into snowCaps above them, and the snow
        // on windows into the festive layer above those. With the snow set to fall in front of
        // windows, the festive layer runs it instead. See modules/festive/Snow.qml
        Loader {
            id: snowLoader

            readonly property var snowCfg: GlobalConfig.plugins.snow

            anchors.fill: parent
            asynchronous: true
            active: snowCfg.enabled && !snowCfg.inFront

            sourceComponent: Snow {
                screen: win.modelData
                capLayer: snowCaps
                // NOTE(fork): snow on windows is switched off for now - it wasn't good enough yet.
                // Passing the festive layer's capLayer here (and in Festive.qml) brings it back
                windowCapLayer: null
                ledgeSource: win.snowLedges
                ledgesHidden: win.snowLedgesHidden
                ledgeOpacity: win.snowLedgeOpacity
                ledgeRadius: Tokens.rounding.extraLarge
                floorInset: win.snowFloorInset
                pointerActive: win.snowPointerActive
                pointer: win.snowPointer
                // Nobody sees the desktop under tiled windows, so the fall waits for it to be
                // uncovered - unless it is settling on the windows themselves
                running: !insets.occupied && PowerSaving.animations
            }
        }

        Loader {
            id: clockLoader

            asynchronous: true
            active: Config.background.desktopClock.enabled

            anchors.leftMargin: Tokens.padding.extraLargeIncreased + insets.barLeft
            anchors.rightMargin: Tokens.padding.extraLargeIncreased + insets.barRight
            anchors.topMargin: Tokens.padding.extraLargeIncreased + insets.barTop
            anchors.bottomMargin: Tokens.padding.extraLargeIncreased + insets.barBottom

            state: Config.background.desktopClock.position
            states: [
                State {
                    name: "top-left"

                    AnchorChanges {
                        target: clockLoader
                        anchors.top: parent.top
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "top-center"

                    AnchorChanges {
                        target: clockLoader
                        anchors.top: parent.top
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "top-right"

                    AnchorChanges {
                        target: clockLoader
                        anchors.top: parent.top
                        anchors.right: parent.right
                    }
                },
                State {
                    name: "middle-left"

                    AnchorChanges {
                        target: clockLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "middle-center"

                    AnchorChanges {
                        target: clockLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "middle-right"

                    AnchorChanges {
                        target: clockLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                    }
                },
                State {
                    name: "bottom-left"

                    AnchorChanges {
                        target: clockLoader
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "bottom-center"

                    AnchorChanges {
                        target: clockLoader
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "bottom-right"

                    AnchorChanges {
                        target: clockLoader
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                    }
                }
            ]

            transitions: Transition {
                AnchorAnim {}
            }

            sourceComponent: DesktopClock {
                wallpaper: behindClock
                absX: clockLoader.x
                absY: clockLoader.y
            }
        }

        // Desktop app shortcuts
        Loader {
            id: iconsLoader

            readonly property string pos: Config.background.desktopIcons.position
            readonly property real reveal: insets.revealFor(Config.background.desktopIcons.hideWithWindows)

            // Unloaded outright while hidden behind windows, so it costs nothing (no timers, no services, no redraws)
            active: Config.background.desktopIcons.enabled && reveal > 0
            visible: reveal > 0
            opacity: reveal
            scale: 0.94 + 0.06 * reveal
            transformOrigin: pos.endsWith("right") ? Item.Right : Item.Left
            transform: Translate {
                x: (iconsLoader.pos.endsWith("right") ? 1 : -1) * 32 * (1 - iconsLoader.reveal)
            }
            height: parent.height - marginTop - marginBottom

            // Plain x/y bindings rather than anchors, so changing the position live can't leave stale anchors
            readonly property real marginLeft: Tokens.padding.extraLargeIncreased + insets.barLeft

            readonly property real marginRight: Tokens.padding.extraLargeIncreased + insets.barRight

            readonly property real marginTop: Tokens.padding.extraLargeIncreased + insets.barTop

            readonly property real marginBottom: Tokens.padding.extraLargeIncreased + insets.barBottom
            x: pos.endsWith("right") ? parent.width - width - marginRight : marginLeft
            y: pos.startsWith("bottom") ? parent.height - height - marginBottom : marginTop

            sourceComponent: DesktopIcons {
                height: iconsLoader.height
            }
        }

        // Desktop widget stack
        Loader {
            id: widgetsLoader

            readonly property real reveal: insets.revealFor(GlobalConfig.background.desktopWidgets.hideWithWindows)
            readonly property var screenState: ShellState.forScreen(win.modelData)
            // Move mode holds the cards on screen, whether or not they would normally be faded out
            readonly property bool rearranging: screenState?.widgetEdit ?? false

            // Unloaded outright while hidden behind windows: the cards keep timers and system readings running,
            // and with windows open (most of the time) nobody can see them
            active: GlobalConfig.background.desktopWidgets.enabled && (rearranging || reveal > 0)
            visible: rearranging || reveal > 0
            opacity: rearranging ? 1 : reveal
            scale: 0.97 + 0.03 * reveal

            // The widgets' snapping grid spans the whole screen, so their cells mean the same thing everywhere
            x: 0
            y: 0
            width: parent.width
            height: parent.height

            // Brings the widgets' shared data cache up as the shell starts rather than when the first card
            // mounts, so its readings and GitHub calendar are already gathered the first time the desktop is
            // uncovered (see services/WidgetData.qml)
            Component.onCompleted: WidgetData.prime()

            sourceComponent: DesktopWidgets {
                wallpaper: behindClock
                screenState: widgetsLoader.screenState
                deskClear: !insets.occupied
                // The notch centres on the screen minus the bar insets (see modules/drawers/Panels.qml), while the
                // widget grid covers the whole screen, so the editor's button needs the same shift to sit under it
                notchOffset: (insets.barLeft - insets.barRight) / 2
            }
        }

        // The snow plugin's piles on top of the widget cards (filled in by Snow.qml)
        Item {
            id: snowCaps

            anchors.fill: parent
        }
    }
}
