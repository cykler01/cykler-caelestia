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

    signal configReloaded

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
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

        const previous = root.focusedWorkspace?.name ?? "1";
        root.focusWorkspace(ws);
        if (besideAddress)
            root.focusWindow(besideAddress);
        dispatch(`hl.dsp.layout("preselect ${dir}")`);
        root.moveWindowToWorkspace(address, ws);
        root.focusWorkspace(previous);
    }

    // Trades the places of two windows in a workspace's layout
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

    // A reload drops the gestures, and reloadDynamicConfs can run more than once around
    // one (Hyprland then complains the repeat is shadowed), so register them once per load
    property bool gesturesRegistered

    function reloadDynamicConfs(): void {
        // hl.bind adds rather than replaces, and this runs on every reload, so unbind first
        // or each run stacks another copy of the same bind.
        // NOTE(fork): the two statements are separated by a space, not a ";": batchMessage joins its
        // requests with ";" and Hyprland splits the batch on every one, so a ";" in here cut the
        // request in two and the bind half arrived as a bare (invalid) command. The lock-key binds
        // were never made, so the shell never heard Caps Lock or Num Lock change
        const confs = ["Caps_Lock", "Num_Lock", "code:66"].map(key => `eval pcall(hl.unbind, "${key}") hl.bind("${key}", hl.dsp.global("caelestia:refreshDevices"), { locked = true, non_consuming = true, ignore_mods = true, release = true })`);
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
