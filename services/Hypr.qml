pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components.misc

Singleton {
    id: root

    readonly property var toplevels: Hyprland.toplevels
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors

    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    // NOTE(fork): the name of the workspace really in view, straight from Hyprland's own events.
    // Quickshell's focusedWorkspace can lag behind (on Hyprland 0.57 it misses some switches), and
    // putting the view back on a stale one after a drop recreated a workspace already left
    property string activeWsName: ""
    readonly property string currentWsName: activeWsName || (focusedWorkspace?.name ?? "1")
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property int activeWsNumber: Math.max(0, Number(focusedWorkspace?.address) || 0)
    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        return isSpecialWorkspace(t?.workspace ?? null) || focusedWorkspace?.toplevels.values.length > 0 ? t : null;
    }

    readonly property HyprKeyboard keyboard: extras.devices.keyboards.find(kb => kb.main) ?? null
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout.split(",")[0] ?? "??"
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? Tr.trCtx("Unknown", "keyboard layout")
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? "??"
    readonly property var kbMap: new Map()

    readonly property alias extras: extras
    readonly property alias options: extras.options
    readonly property alias devices: extras.devices

    readonly property HyprlandWorkspace focusedSpecialWorkspace: specialWorkspaceFor(focusedMonitor)
    property HyprlandWorkspace lastSpecialWorkspace

    // Whether a screen of the shell has no monitor of Hyprland's tracked for it. That happens when a display is plugged in
    // while the shell is running and its add is missed: nothing then knows which workspace the screen is on, so the notch
    // takes the screen for an empty desktop and the bar's workspaces have nothing to click. Reads the monitor list itself
    // (not monitorFor) so it is re-worked out when the list changes
    readonly property bool untrackedScreen: Quickshell.screens.some(s => !Hyprland.monitors.values.some(m => m.name === s.name))
    property int resyncAttempts

    // NOTE(fork): the size each window was last seen at on the workspace in view, by address, as
    // "w,h". A window can only draw itself at a new size while it is on screen: one resized on a
    // workspace out of sight still has the frame it drew at its old size, and Hyprland squashes that
    // into the new one when it is captured. The overview leaves such a window as its icon until it
    // has been in view at that size (see modules/overview/WindowCard.qml)
    property var drawnSizes: ({})

    // NOTE(fork): the last good picture of each window, by address, as an ItemGrabResult. A window on
    // a workspace out of sight that is waiting to draw itself (just moved or resized, or busy) gets
    // no chance to while it is hidden, and Hyprland holds a capture of it until it does - so a card
    // made for it then would have nothing to show. It shows this instead (see WindowCard)
    property var snapshots: ({})

    // A reload drops the gestures, and reloadDynamicConfs can run more than once around
    // one (Hyprland then complains the repeat is shadowed), so register them once per load
    property bool gesturesRegistered

    signal configReloaded

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    function hasFullscreenWindowOnWs(ws: HyprlandWorkspace): bool {
        return ws?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false;
    }

    function hasFullscreenWindow(mon: HyprlandMonitor): bool {
        const special = specialWorkspaceFor(mon);
        return special ? hasFullscreenWindowOnWs(special) : hasFullscreenWindowOnWs(mon?.activeWorkspace);
    }

    function workspaceByAddress(ws: string): HyprlandWorkspace {
        return ws ? workspaces.values.find(w => w.address === ws) ?? null : null;
    }

    function isSpecialWorkspace(ws: HyprlandWorkspace): bool {
        return ws?.lastIpcObject.type === "special";
    }

    function specialWorkspaceFor(mon: HyprlandMonitor): HyprlandWorkspace {
        return workspaceByAddress(mon?.lastIpcObject.specialWorkspace?.address ?? "");
    }

    // Defensive escaping since Hyprland doesn't perform sanitization
    function luaString(value: string): string {
        return '"' + value.replace(/[\x00-\x1f\\"]/g, c => "\\" + c.charCodeAt(0).toString().padStart(3, "0")) + '"';
    }

    function focusWorkspace(ws: var): void {
        dispatch(`hl.dsp.focus({ workspace = ${luaString(String(ws))} })`);
    }

    // Shows a workspace on a given monitor rather than wherever it already is: with one bar per monitor, a click on a
    // workspace in a bar belongs to that bar's screen. Plain focusWorkspace would send the focus off to whichever monitor
    // holds the workspace, so on the second screen a click on another monitor's workspace seemed to do nothing
    function focusWorkspaceOnMonitor(ws: var, monitorName: string): void {
        dispatch(`hl.dsp.focus({ monitor = ${luaString(monitorName)} })`);
        dispatch(`hl.dsp.focus({ workspace = ${luaString(String(ws))}, on_current_monitor = true })`);
    }

    function focusMonitor(monitorName: string): void {
        dispatch(`hl.dsp.focus({ monitor = ${luaString(monitorName)} })`);
    }

    function toggleSpecial(name: string): void {
        dispatch(`hl.dsp.workspace.toggle_special(${luaString(trimWsName(name))})`);
    }

    // The address as exposed by HyprlandToplevel.address (hex, without the 0x prefix)
    function focusWindow(address: string): void {
        if (!address)
            return;

        dispatch(`hl.dsp.focus({ window = "address:0x${address}" })`);
    }

    // Moves a window to a workspace without following it there
    function moveWindowToWorkspace(address: string, ws: int): void {
        if (!address)
            return;

        dispatch(`hl.dsp.window.move({ workspace = ${ws}, follow = false, window = "address:0x${address}" })`);
    }

    // Moves a window to a workspace, splitting it in on the given side (l/r/u/d) of whatever it
    // lands next to there, instead of wherever the target workspace's layout heuristic would put
    // it. The "preselect" layoutmsg that does this splits relative to whatever window is
    // currently *focused* on the active workspace - not whichever one the pointer happened to be
    // over, and not even necessarily on the target workspace at all. So this briefly focuses the
    // target workspace, then the specific target window within it (besideAddress, if one was
    // dropped near), issues the preselect and the move, then restores whatever was focused
    // before - all of it invisible as long as something else (the overview, in practice) is
    // covering the screen while this runs
    function moveWindowToWorkspaceSplit(address: string, ws: int, dir: string, besideAddress: string): void {
        if (!address || !dir)
            return;

        const previous = root.currentWsName;
        root.focusWorkspace(ws);
        if (besideAddress)
            root.focusWindow(besideAddress);
        dispatch(`hl.dsp.layout("preselect ${dir}")`);
        root.moveWindowToWorkspace(address, ws);
        root.focusWorkspace(previous);
    }

    // Trades the places of two windows in a workspace's layout
    // NOTE(fork): puts a floating window's top-left corner at (x, y) in the layout's coordinates
    function moveWindowTo(address: string, x: int, y: int): void {
        if (!address)
            return;

        dispatch(`hl.dsp.window.move({ x = ${x}, y = ${y}, window = "address:0x${address}" })`);
    }

    function storeSnapshot(address: string, result: var): void {
        if (!address || !result)
            return;
        const live = new Set(root.toplevels.values.map(t => t.address));
        const next = {};
        for (const key in root.snapshots)
            if (live.has(key))
                next[key] = root.snapshots[key];
        next[address] = result;
        root.snapshots = next;
    }

    function noteDrawnSizes(): void {
        const ws = root.currentWsName;
        if (!ws)
            return;
        let changed = false;
        const next = Object.assign({}, root.drawnSizes);
        for (const t of root.toplevels.values) {
            const size = t.lastIpcObject?.size;
            if (t.workspace?.name !== ws || !size || !t.address)
                continue;
            const key = `${size[0]},${size[1]}`;
            if (next[t.address] !== key) {
                next[t.address] = key;
                changed = true;
            }
        }
        if (changed)
            root.drawnSizes = next;
    }

    // NOTE(fork): puts a window in between the two of a side-by-side (or stacked) pair and evens the
    // three out, the way dropping one into the gap between two reads. Dwindle on its own only halves
    // the window it splits, leaving a half and two quarters; the new window and the one it went in
    // beside already share their half evenly, so it is the pair's outer window that is brought down
    // to a third. Hyprland 0.57's splitratio only takes a change to the current split, not a value
    // to set it to, so the caller works out the change (`ratioDelta`) from how the pair is split now
    function moveWindowBetween(address: string, ws: int, dir: string, besideAddress: string, outerAddress: string, ratioDelta: real): void {
        if (!address || !dir || !besideAddress || !outerAddress)
            return;

        const previous = root.currentWsName;
        root.focusWorkspace(ws);
        root.focusWindow(besideAddress);
        dispatch(`hl.dsp.layout("preselect ${dir}")`);
        root.moveWindowToWorkspace(address, ws);
        if (Math.abs(ratioDelta) > 0.01) {
            root.focusWindow(outerAddress);
            dispatch(`hl.dsp.layout("splitratio ${ratioDelta.toFixed(4)}")`);
        }
        root.focusWorkspace(previous);
    }

    // NOTE(fork): puts a window down a whole side of a workspace - a full-height column on the left
    // or right, or a full-width row along the top or bottom - with everything already there kept as
    // it was beside it. Dwindle can only split one window, and its movetoroot reshuffles the windows
    // it moves past unless the one split hangs straight off the root, so instead the workspace's
    // layout is read back from where its windows are (`windows`: [{ address, x, y, w, h }], tiled
    // ones only), they are taken out, and put back one by one with the new window as the first
    // split. Each split is made with preselect (so, with dwindle:preserve_split, it keeps its
    // direction) and given back its share of the space with splitratio
    function moveWindowToEdge(address: string, ws: int, dir: string, windows: var): void {
        if (!address || !dir || !windows?.length)
            return;

        const across = dir === "l" || dir === "r";
        const first = dir === "l" || dir === "u";
        const rest = root.layoutTree(windows);
        const leaf = { address };
        const tree = {
            across,
            ratio: 1,
            a: first ? leaf : rest,
            b: first ? rest : leaf
        };

        const previous = root.currentWsName;
        for (const w of windows)
            root.stashWindow(w.address);
        root.stashWindow(address);
        root.focusWorkspace(ws);
        root.moveWindowToWorkspace(root.firstLeaf(tree), ws);
        root.placeTree(tree, ws);
        root.focusWorkspace(previous);
    }

    function firstLeaf(node: var): string {
        return node.address ?? root.firstLeaf(node.a);
    }

    // Splits the window already standing for the whole of `node` (its first leaf) into the node's
    // two sides, then each side in turn
    function placeTree(node: var, ws: int): void {
        if (node.address)
            return;
        const other = root.firstLeaf(node.b);
        root.focusWindow(root.firstLeaf(node.a));
        dispatch(`hl.dsp.layout("preselect ${node.across ? "r" : "d"}")`);
        root.moveWindowToWorkspace(other, ws);
        // The split just made is the new window's parent; it starts out even (1)
        if (Math.abs(node.ratio - 1) > 0.02) {
            root.focusWindow(other);
            dispatch(`hl.dsp.layout("splitratio ${(node.ratio - 1).toFixed(4)}")`);
        }
        root.placeTree(node.a, ws);
        root.placeTree(node.b, ws);
    }

    // The dwindle tree a set of tiled windows was laid out by, worked back from where they are: a
    // straight line right across them that no window crosses is a split. Where there is more than
    // one, the first is taken, and the ratio given to it keeps every window the size it was
    function layoutTree(windows: var): var {
        if (windows.length === 1)
            return { address: windows[0].address };

        const left = Math.min(...windows.map(w => w.x));
        const top = Math.min(...windows.map(w => w.y));
        const right = Math.max(...windows.map(w => w.x + w.w));
        const bottom = Math.max(...windows.map(w => w.y + w.h));
        const tolerance = 4;

        // The longer way first, the way dwindle itself would have split it
        const order = right - left >= bottom - top ? [true, false] : [false, true];
        for (const across of order) {
            const start = across ? left : top;
            const end = across ? right : bottom;
            const lo = w => across ? w.x : w.y;
            const hi = w => across ? w.x + w.w : w.y + w.h;
            const cuts = windows.map(hi).filter(c => c < end - tolerance).sort((p, q) => p - q);
            for (const cut of cuts) {
                const a = windows.filter(w => hi(w) <= cut + tolerance);
                const b = windows.filter(w => lo(w) >= cut - tolerance);
                if (a.length === 0 || b.length === 0 || a.length + b.length !== windows.length)
                    continue;
                const bStart = Math.min(...b.map(lo));
                // Its share of the space, the gap between counted half to each side
                const share = ((cut + bStart) / 2 - start) / Math.max(1, end - start);
                return {
                    across,
                    ratio: 2 * share,
                    a: root.layoutTree(a),
                    b: root.layoutTree(b)
                };
            }
        }

        // Not a layout dwindle could have made (it never is): side by side in order, evenly
        const sorted = windows.slice().sort((p, q) => p.x - q.x || p.y - q.y);
        return {
            across: true,
            ratio: 2 / sorted.length,
            a: { address: sorted[0].address },
            b: root.layoutTree(sorted.slice(1))
        };
    }

    // NOTE(fork): takes a window out of its workspace for a moment, so it can be put back into
    // the layout somewhere else (see moveWindowToWorkspaceSplit): moving a window to the workspace
    // it is already on does nothing at all. A named workspace rather than a special one: Hyprland
    // 0.57 takes the move to a special workspace and quietly does nothing
    function stashWindow(address: string): void {
        if (!address)
            return;

        dispatch(`hl.dsp.window.move({ workspace = ${luaString("name:caelestia-drag")}, follow = false, window = "address:0x${address}" })`);
    }

    function swapWindows(address: string, other: string): void {
        if (!address || !other)
            return;

        dispatch(`hl.dsp.window.swap({ window = "address:0x${address}", target = "address:0x${other}" })`);
    }

    function cycleSpecialWorkspace(direction: string): void {
        const openSpecials = workspaces.values.filter(w => isSpecialWorkspace(w) && w.lastIpcObject.windows > 0);

        if (openSpecials.length === 0)
            return;

        const activeSpecial = focusedSpecialWorkspace?.address;

        if (!activeSpecial) {
            if (lastSpecialWorkspace && lastSpecialWorkspace.lastIpcObject.windows > 0) {
                focusWorkspace(lastSpecialWorkspace.name);
                return;
            }

            focusWorkspace(openSpecials[0].name);
            return;
        }

        const currentIndex = openSpecials.findIndex(w => w.address === activeSpecial);
        let nextIndex = 0;

        if (currentIndex !== -1) {
            if (direction === "next")
                nextIndex = (currentIndex + 1) % openSpecials.length;
            else
                nextIndex = (currentIndex - 1 + openSpecials.length) % openSpecials.length;
        }

        focusWorkspace(openSpecials[nextIndex].name);
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function trimWsName(name: string): string {
        return name.startsWith("special:") ? name.slice("special:".length) : name;
    }

    function toplevelsForWs(ws: string, ignoredTags = []): list<HyprlandToplevel> {
        return ws ? toplevels.values.filter(t => t.workspace?.address === ws && !isToplevelIgnored(t, ignoredTags)) : [];
    }

    function isToplevelIgnored(toplevel: HyprlandToplevel, ignoredTags = []): bool {
        const ipc = toplevel?.lastIpcObject;
        if (!ipc?.class || !ipc.mapped)
            return true;

        return ipc.tags?.some(tag => ignoredTags.includes(tag.replace(/\*$/, ""))) ?? false;
    }

    // Trackpad gestures, registered here so they work without anyone editing their
    // Hyprland config. Lua only: the shell has no known-good keyword form for these
    function gestureConf(fingers: int, direction: string, shortcut: string): string {
        return `eval hl.gesture({ fingers = ${fingers}, direction = "${direction}", action = function() hl.dispatch(hl.dsp.global("caelestia:${shortcut}")) end })`;
    }

    function reloadDynamicConfs(): void {
        // hl.bind adds rather than replaces, and this runs on every reload, so unbind first
        // or each run stacks another copy of the same bind.
        // NOTE(fork): the two statements are separated by a space, not a ";": batchMessage joins its
        // requests with ";" and Hyprland splits the batch on every one, so a ";" in here cut the
        // request in two and the bind half arrived as a bare (invalid) command. The lock-key binds
        // were never made, so the shell never heard Caps Lock or Num Lock change. transparent and
        // submap_universal come from upstream (#2425): the release isn't taken for shadowing, and the
        // binds work in every submap
        const confs = ["Caps_Lock", "Num_Lock", "code:66"].map(key => `eval pcall(hl.unbind, "${key}") hl.bind("${key}", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true, transparent = true, submap_universal = true })`);
        // NOTE(fork): Alt+Tab opens the shell's own window switcher (modules/switcher), with a live
        // picture of each window, rather than Hyprland's bare cycle. Bound here instead of in
        // variables.lua so it works whatever the user's config says: the old bind is taken off
        // first, since hl.bind only ever adds another one
        confs.push(`eval pcall(hl.unbind, "ALT + Tab") hl.bind("ALT + Tab", hl.dsp.global("caelestia:windowSwitcher"))`);
        confs.push(`eval pcall(hl.unbind, "ALT + SHIFT + Tab") hl.bind("ALT + SHIFT + Tab", hl.dsp.global("caelestia:windowSwitcherPrev"))`);
        // NOTE(fork): Super+. opens the launcher's emoji picker (modules/launcher/services/Emoji.qml),
        // in place of the dotfiles' bind to the CLI's fuzzel one, so it is there without them
        confs.push(`eval pcall(hl.unbind, "SUPER + Period") hl.bind("SUPER + Period", hl.dsp.global("caelestia:emoji"))`);
        // NOTE(fork): the QR & barcode scanner plugin's keybind. Only made while the plugin is on,
        // and taken off again when it is switched off (see the Connections below), so the
        // combination is not held by a plugin nobody uses. The old bind goes first, as above
        if (GlobalConfig.plugins.qrScan.enabled)
            confs.push(`eval pcall(hl.unbind, "SUPER + SHIFT + Q") hl.bind("SUPER + SHIFT + Q", hl.dsp.global("caelestia:qrscan"))`);
        if (!gesturesRegistered) {
            gesturesRegistered = true;

            if (GlobalConfig.notifPopout.gestures) {
                const fingers = GlobalConfig.notifPopout.gestureFingers;
                // Left opens the popout, or moves it between its tabs once it is open;
                // right closes it whichever tab it is showing
                confs.push(gestureConf(fingers, "left", "notifPopoutOpenOrNextTab"), gestureConf(fingers, "right", "notifPopoutClose"));
            }

            if (GlobalConfig.overview.gestures) {
                const fingers = GlobalConfig.overview.gestureFingers;
                confs.push(gestureConf(fingers, "up", "overviewOpen"), gestureConf(fingers, "down", "overviewClose"));
            }
        }
        extras.batchMessage(confs);
    }

    onFocusedSpecialWorkspaceChanged: {
        if (focusedSpecialWorkspace)
            lastSpecialWorkspace = focusedSpecialWorkspace;
    }
    onUntrackedScreenChanged: resyncAttempts = 0
    Component.onCompleted: reloadDynamicConfs()

    // NOTE(fork): the scanner's keybind follows its plugin switch, so installing or removing the
    // plugin takes or gives the combination back without a Hyprland reload
    Connections {
        function onEnabledChanged(): void {
            if (GlobalConfig.plugins.qrScan.enabled)
                root.reloadDynamicConfs();
            else
                root.extras.batchMessage([`eval pcall(hl.unbind, "SUPER + SHIFT + Q")`]);
        }

        target: GlobalConfig.plugins.qrScan
    }

    Timer {
        interval: 800
        repeat: true
        running: root.untrackedScreen && root.resyncAttempts < 15
        onTriggered: {
            root.resyncAttempts++;
            Hyprland.refreshMonitors();
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            // workspace>>NAME, focusedmon>>MONITOR,NAME
            if (n === "workspace")
                root.activeWsName = event.data;
            else if (n === "focusedmon")
                root.activeWsName = event.data.slice(event.data.indexOf(",") + 1);
            if (n.endsWith("v2"))
                return;

            if (n === "configreloaded") {
                root.configReloaded();
                root.gesturesRegistered = false;
                root.reloadDynamicConfs();
            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
            } else if (["openwindow", "closewindow", "movewindow"].includes(n)) {
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n.includes("mon")) {
                // A screen coming or going moves workspaces and windows about as well as adding a monitor
                Hyprland.refreshMonitors();
                Hyprland.refreshWorkspaces();
                Hyprland.refreshToplevels();
            } else if (n.includes("workspace")) {
                Hyprland.refreshWorkspaces();
            } else if (n.includes("window") || n.includes("group") || ["pin", "fullscreen", "changefloatingmode", "minimize"].includes(n)) {
                Hyprland.refreshToplevels();
            }
        }

        target: Hyprland
    }

    Process {
        running: true
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (!root.activeWsName)
                        root.activeWsName = JSON.parse(text).name ?? "";
                } catch (e) {}
            }
        }
    }

    FileView {
        id: kbLayoutFile

        path: Quickshell.env("CAELESTIA_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: {
            const layoutMatch = text().match(/! layout\n([\s\S]*?)\n\n/);
            if (layoutMatch) {
                const lines = layoutMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-z]{2,})\s+([a-zA-Z() ]+)$/);
                    if (match)
                        root.kbMap.set(match[2], match[1]);
                }
            }

            const variantMatch = text().match(/! variant\n([\s\S]*?)\n\n/);
            if (variantMatch) {
                const lines = variantMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-zA-Z0-9_-]+)\s+([a-z]{2,}): (.+)$/);
                    if (match)
                        root.kbMap.set(match[3], match[2]);
                }
            }
        }
    }

    IpcHandler {
        function refreshDevices(): void {
            extras.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            root.cycleSpecialWorkspace(direction);
        }

        function listSpecialWorkspaces(): string {
            return root.workspaces.values.filter(w => root.isSpecialWorkspace(w) && w.lastIpcObject.windows > 0).map(w => w.name).join("\n");
        }

        target: "hypr"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "refreshDevices"
        description: "Reload devices"
        onPressed: extras.refreshDevices()
        onReleased: extras.refreshDevices()
    }

    HyprExtras {
        id: extras
    }
}
