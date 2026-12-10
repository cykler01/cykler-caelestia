pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Caelestia
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.services

ClipRect {
    id: root

    required property ShellScreen screen
    required property bool fullscreen

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    // NOTE(fork): switching special workspaces off makes the bar behave as if there were none - no
    // strip, no dimming, no toggle on click - so the setting is honoured in one place
    readonly property bool specialEnabled: Config.bar.workspaces.specialWorkspaces
    readonly property bool onSpecial: root.specialEnabled && !!Hypr.specialWorkspaceFor(monitor)
    readonly property string activeWsAddress: monitor?.activeWorkspace?.address ?? ""
    readonly property int activeWsIdx: activeWsAddress ? workspaceIndex(activeWsAddress) : -1
    readonly property int shown: Math.max(1, Config.bar.workspaces.shown)
    // NOTE(fork): the pointer over the strip trades the marks for the workspace numbers, and the
    // pill follows it, so the workspace it is over reads before it is clicked
    property bool stripHovered: false
    property string hoveredWs: ""
    readonly property bool numbersShown: root.stripHovered && Config.bar.workspaces.displayType === BarWorkspaceDisplay.Shapes
    readonly property int litWsIdx: {
        if (!root.hoveredWs)
            return root.activeWsIdx;

        const idx = root.workspaceIndex(root.hoveredWs);
        return idx >= 0 ? idx : root.activeWsIdx;
    }

    readonly property var wsAddresses: {
        if (Config.bar.workspaces.showUnoccupied)
            return Array.from({
                length: shown
            }, (_, i) => String(i + 1));

        const allMonitors = !Config.bar.workspaces.perMonitor;
        const ignoredTags = GlobalConfig.bar.workspaces.ignoredTags;
        const workspaces = Hypr.workspaces.values.filter(w => Number.isInteger(Number(w.address)) && (allMonitors || w.monitor === root.monitor) && (w.address === activeWsAddress || w.toplevels.values.some(t => !Hypr.isToplevelIgnored(t, ignoredTags))));
        const currentIdx = workspaces.findIndex(w => w.address === activeWsAddress);
        if (currentIdx < 0)
            return [];

        const end = CUtils.clamp(currentIdx + 1, Math.min(shown, workspaces.length), workspaces.length);
        const start = Math.max(0, end - shown);

        return workspaces.slice(start, end).map(w => w.address);
    }

    readonly property var workspaces: {
        CUtils.dependency(workspaces.itemsDirty);
        return wsAddresses.map(ws => workspaces.itemAtIndex(workspaceIndex(ws)));
    }

    // Only relevant for when showUnoccupied is true
    readonly property int groupOffset: {
        if (!Config.bar.workspaces.showUnoccupied)
            return 0;
        return Math.floor((Math.max(1, Number(activeWsAddress) || 0) - 1) / shown) * shown;
    }

    property real blur: onSpecial ? 1 : 0

    function workspaceIndex(ws: string): int {
        if (!Config.bar.workspaces.showUnoccupied)
            return wsAddresses.indexOf(ws);

        const number = Number(ws);
        if (!Number.isInteger(number))
            return -1;

        let index = number - 1;
        while (index < 0)
            index += shown;
        return index % shown;
    }

    implicitWidth: Tokens.sizes.bar.innerWidth
    implicitHeight: workspaces.layoutHeight + workspaces.anchors.margins * 2

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.full

    Item {
        id: strip

        anchors.fill: parent
        scale: root.onSpecial ? 0.8 : 1
        opacity: root.onSpecial ? 0.5 : 1
        visible: !root.fullscreen

        layer.enabled: root.blur > 0 && PowerSaving.blur
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: root.blur
            blurMax: 32
        }

        Loader {
            asynchronous: true
            opacity: Config.bar.workspaces.occupiedBg ? 1 : 0
            active: opacity > 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: OccupiedBg {
                workspaces: root.workspaces
                wsSpacing: workspaces.spacing
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        LazyListView {
            id: workspaces

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.extraSmall
            implicitHeight: contentHeight

            spacing: Tokens.spacing.extraSmall
            removeDuration: Tokens.anim.durations.expressiveDefaultEffects

            model: ScriptModel {
                values: root.wsAddresses
            }

            delegate: Workspace {
                activeWsAddress: root.activeWsAddress
                ws: String(Config.bar.workspaces.showUnoccupied ? root.groupOffset + index + 1 : modelData)
                revealNumber: root.numbersShown
                monitor: root.monitor
                screen: root.screen

                displayType: Config.bar.workspaces.displayType
                showWindows: Config.bar.workspaces.showWindows
                iconRules: GlobalConfig.bar.workspaces.workspaceIcons
                activeLabel: Config.bar.workspaces.activeLabel
                occupiedLabel: Config.bar.workspaces.occupiedLabel
                label: Config.bar.workspaces.label
            }
        }

        Loader {
            asynchronous: true
            opacity: Config.bar.workspaces.showUnoccupied ? 0 : 1
            active: opacity > 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: GapMarkers {
                workspaces: root.workspaces
                wsSpacing: workspaces.spacing
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        Loader {
            asynchronous: true
            anchors.left: workspaces.left
            anchors.right: workspaces.right
            active: Config.bar.workspaces.activeIndicator

            sourceComponent: ActiveIndicator {
                activeWs: {
                    CUtils.dependency(workspaces.itemsDirty);
                    return workspaces.itemAtIndex(root.litWsIdx) as Workspace;
                }
                mask: workspaces
            }
        }

        MouseArea {
            anchors.fill: workspaces
            // A press that lands on a window icon belongs to the icon, so the composed click is let
            // through to it rather than switching to the workspace that icon sits in
            propagateComposedEvents: true

            onClicked: event => {
                const item = workspaces.itemAt(event.x, event.y) as Workspace;
                if (Config.bar.workspaces.windowActions && item?.windowIconHovered) {
                    mouse.accepted = false;
                    return;
                }

                const ws = item?.ws;
                if (!ws)
                    return;

                // The workspace belongs to this bar's screen, not to whichever one has the focus: switching on the focused
                // monitor from a bar on the other one went to the wrong place, or nowhere when it was already showing
                const name = root.monitor?.name;
                const focusedHere = !name || Hypr.focusedMonitor?.name === name;
                if (root.activeWsAddress !== ws) {
                    if (name && Config.bar.workspaces.perMonitor)
                        Hypr.focusWorkspaceOnMonitor(ws, name);
                    else
                        Hypr.focusWorkspace(ws);
                } else if (!focusedHere)
                    Hypr.focusMonitor(name);
                else if (root.specialEnabled)
                    Hypr.toggleSpecial("special");
            }
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        // A handler rather than the click area's own hover: a MouseArea with hover enabled sits
        // over the window icons and would take their hover with it, so the preview popouts would
        // never open. A HoverHandler is passive - it watches without holding the pointer
        HoverHandler {
            onHoveredChanged: {
                root.stripHovered = hovered;
                if (!hovered)
                    root.hoveredWs = "";
            }

            onPointChanged: {
                // The handler reads in the strip's coordinates, the list itself is inset from them
                const local = workspaces.mapFromItem(strip, point.position.x, point.position.y);
                let item = workspaces.itemAt(local.x, local.y) as Workspace;
                // NOTE(fork): in the gap between two workspaces there is no item under the pointer,
                // and an empty hover put the pill back on the workspace already open, so moving
                // between two others flashed it home. The gap goes to the nearer of its neighbours
                // instead, looking a little further out each way until one is found
                for (let d = 1; !item && d <= 24; d++)
                    item = (workspaces.itemAt(local.x, local.y - d) ?? workspaces.itemAt(local.x - d, local.y) ?? workspaces.itemAt(local.x, local.y + d) ?? workspaces.itemAt(local.x + d, local.y)) as Workspace;
                if (item)
                    root.hoveredWs = item.ws;
            }
        }
    }

    Loader {
        id: specialWs

        anchors.fill: parent

        asynchronous: true
        active: opacity > 0
        opacity: root.onSpecial ? 1 : 0

        sourceComponent: Item {
            StyledRect {
                anchors.fill: parent
                radius: Tokens.rounding.full
                color: Qt.alpha(Colours.palette.m3scrim, Colours.light ? 0 : 0.2)
            }

            SpecialWorkspaces {
                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall
                monitor: root.monitor
                screen: root.screen

                scale: 0.5
                Component.onCompleted: scale = Qt.binding(() => root.onSpecial ? 1 : 0.5)

                Behavior on scale {
                    Anim {}
                }
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Behavior on blur {
        Anim {
            type: Anim.StandardSmall
        }
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
