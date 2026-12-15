pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.utils
import qs.modules.launcher.services

// NOTE(fork): the dock (issue #66): the launcher's favourite apps, then whatever else has a window
// open, along the bottom edge. Off until turned on in Nexus (see services/DockPrefs.qml).
//
// It steps aside for the launcher, which opens from the same edge, and for a fullscreen window.
// Otherwise it gets out of the way of any window over the space it takes - every window when
// windows are not kept off it, only floating ones when they are - and comes back up while the
// pointer is at the bottom edge below it, or on it.
//
// The window list is the notch's (modules/notch/Wrapper.qml): live geometry read straight off
// Hyprland's socket, which Quickshell's own toplevels can't give on Hyprland 0.57. The notch keeps
// polling it while the dock is on, whether or not the notch itself is
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property var bar
    required property var notch

    readonly property bool enabled: DockPrefs.enabled
    readonly property bool floating: DockPrefs.style === "floating"
    // Pointer at the edge below the dock, from modules/drawers/Interactions.qml
    property bool edgeHovered
    readonly property bool hovered: root.edgeHovered || hover.hovered

    readonly property real iconSize: 40
    readonly property real gap: root.floating ? Tokens.padding.large : 0
    // The height it has when it is up, which is what windows are checked against and what is kept
    // free in "reserve"
    readonly property real shownHeight: content.implicitHeight + root.gap

    readonly property var hyprMon: root.notch?.hyprMon ?? null
    readonly property int wsId: root.hyprMon?.activeWorkspace?.id ?? -1
    readonly property var clients: root.notch?.clientsKnown ? root.notch.clients : []
    readonly property var wsClients: root.clients.filter(c => c.workspace?.id === root.wsId && c.mapped && !c.hidden)
    readonly property bool fullscreen: root.wsClients.some(c => (c.fullscreen ?? 0) > 0)

    // Where the dock is when it is up, in the monitor's own coordinates
    readonly property real coverLeft: (root.bar?.insetLeft ?? 0) + (root.parent ? (root.parent.width - root.width) / 2 : 0)
    // The panel area's bottom edge: the frame's window covers the whole monitor
    readonly property real coverBottom: (root.bar?.insetTop ?? 0) + (root.parent?.height ?? 0)
    readonly property bool covered: {
        const mon = root.hyprMon;
        if (!mon || root.width <= 0)
            return false;
        const left = root.coverLeft;
        const right = left + root.width;
        const top = root.coverBottom - root.shownHeight;
        return root.wsClients.some(o => {
            if (!o.at || !o.size)
                return false;
            const x = o.at[0] - mon.x;
            const y = o.at[1] - mon.y;
            return x < right && x + o.size[0] > left && y < root.coverBottom && y + o.size[1] > top;
        });
    }

    readonly property bool shouldBeActive: root.enabled && root.items.length > 0 && !root.screenState.launcher && !root.fullscreen && (!root.covered || root.hovered)

    // The launcher's favourites, in the order of the patterns that pick them out
    readonly property var pinnedApps: {
        const favourites = GlobalConfig.launcher.favouriteApps;
        if (!root.enabled || favourites.length === 0)
            return [];
        return DesktopEntries.applications.values.filter(a => !a.noDisplay && Strings.testRegexList(favourites, a.id)).map(a => ({
                    app: a,
                    rank: favourites.findIndex(f => Strings.testRegexList([f], a.id))
                })).sort((a, b) => a.rank - b.rank || a.app.name.localeCompare(b.app.name)).map(p => p.app);
    }

    // { key, entry, className, pinned, windows }, the pinned apps first and then everything else that
    // has a window open. Windows on special workspaces (scratchpads) are left out
    readonly property var items: {
        if (!root.enabled)
            return [];

        const result = [];
        const byKey = {};
        for (const app of root.pinnedApps) {
            const item = {
                key: app.id,
                entry: app,
                className: "",
                pinned: true,
                windows: []
            };
            result.push(item);
            byKey[item.key] = item;
        }

        const windows = root.clients.filter(c => c.mapped && !c.hidden && c.class && (c.workspace?.id ?? -1) > 0).sort((a, b) => (a.focusHistoryID ?? 0) - (b.focusHistoryID ?? 0));
        for (const w of windows) {
            const entry = DesktopEntries.heuristicLookup(w.class) ?? null;
            const key = entry?.id ?? w.class;
            let item = byKey[key];
            if (!item) {
                item = {
                    key,
                    entry,
                    className: w.class,
                    pinned: false,
                    windows: []
                };
                result.push(item);
                byKey[key] = item;
            }
            item.windows.push(w);
        }
        return result;
    }
    readonly property var itemsByKey: {
        const map = {};
        for (const item of root.items)
            map[item.key] = item;
        return map;
    }

    property real offsetScale: shouldBeActive ? 0 : 1

    function activate(key: string): void {
        const item = root.itemsByKey[key];
        if (!item)
            return;

        if (item.windows.length === 0) {
            if (item.entry)
                Apps.launch(item.entry);
            return;
        }

        // Already on this app: on to its next window, so pressing again goes round them all
        const focused = item.windows.findIndex(w => (w.focusHistoryID ?? -1) === 0);
        const next = focused < 0 ? item.windows[0] : item.windows[(focused + 1) % item.windows.length];
        Hypr.focusWindow(String(next.address).replace(/^0x/, ""));
    }

    function launchNew(key: string): void {
        const item = root.itemsByKey[key];
        if (item?.entry)
            Apps.launch(item.entry);
    }

    visible: offsetScale < 1
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? parent.height - height + (height + 5) * offsetScale : 0
    implicitWidth: content.implicitWidth
    implicitHeight: root.shownHeight
    opacity: root.floating ? 1 - offsetScale : 1

    Behavior on offsetScale {
        Anim {
            type: root.covered ? Anim.FastSpatial : Anim.DefaultSpatial
        }
    }

    HoverHandler {
        id: hover

        enabled: root.visible
    }

    // The pill's own background when it floats; attached, the frame draws it (see
    // modules/drawers/ContentWindow.qml)
    StyledRect {
        anchors.fill: content
        visible: root.floating
        radius: Tokens.rounding.extraLarge
        color: Colours.tPalette.m3surface
    }

    Item {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top

        implicitWidth: row.implicitWidth + Tokens.padding.large * 2
        implicitHeight: root.iconSize + Tokens.padding.large * 2

        Row {
            id: row

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            Repeater {
                model: ScriptModel {
                    values: root.items
                    objectProp: "key"
                }

                DockItem {
                    required property var modelData

                    dock: root
                    item: root.itemsByKey[modelData.key] ?? modelData
                    size: root.iconSize
                }
            }
        }
    }
}
