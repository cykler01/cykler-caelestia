pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.components.misc
import qs.services
import qs.utils

// NOTE(fork): floating mode for a workspace. Windows opened on a workspace in floating mode come up
// floating, at half the screen's width and a little over half its height, in the middle, instead of
// being tiled. Windows already there are left as they are.
//
// Each workspace gets a named Hyprland window rule matched on the workspace. Declaring a rule with a
// name already in use replaces the old one, so turning a workspace off is declaring its rule again,
// disabled, and nothing has to keep hold of the rules Hyprland hands back. A config reload drops
// every rule the shell added, so they are declared again after one.
//
// Floating mode can also be on everywhere, which is one more rule matching every window; the
// workspaces keep their own setting underneath it for when it goes off again.
//
// Which workspaces are floating is kept in the state dir, so it survives the shell restarting
Singleton {
    id: root

    // Workspace ids, as strings
    property list<string> workspaces: []
    // Floating mode on every workspace at once
    property bool all
    // Every id a rule has been declared for this session, so one turned off is declared off again
    property var declared: ({})

    readonly property int focusedId: Hypr.focusedWorkspace?.id ?? 0
    readonly property bool focusedFloating: root.workspaces.includes(String(root.focusedId))
    // Whether new windows on the focused workspace open floating, for whichever reason
    readonly property bool floatingHere: root.all || root.focusedFloating

    function isFloating(id: int): bool {
        return root.workspaces.includes(String(id));
    }

    function toggle(id: int): void {
        // Special workspaces come and go with their own toggles; floating them isn't offered
        if (id <= 0)
            return;

        const key = String(id);
        const on = !root.workspaces.includes(key);
        root.workspaces = on ? [...root.workspaces, key] : root.workspaces.filter(w => w !== key);
        root.apply();
        root.save();

        const body = on ? Tr.tr("New windows on workspace %1 open floating").arg(id) : root.all ? Tr.tr("Workspace %1 still floats while floating mode is on everywhere").arg(id) : Tr.tr("New windows on workspace %1 tile again").arg(id);
        Toaster.toast(on ? Tr.tr("Floating mode on") : Tr.tr("Floating mode off"), body, "select_window");
    }

    function toggleAll(): void {
        root.all = !root.all;
        root.apply();
        root.save();

        Toaster.toast(root.all ? Tr.tr("Floating mode on everywhere") : Tr.tr("Floating mode off everywhere"), root.all ? Tr.tr("New windows on every workspace open floating") : root.workspaces.length > 0 ? Tr.tr("Workspaces with their own floating mode keep it") : Tr.tr("New windows tile again"), "filter_none");
    }

    function save(): void {
        store.setText(JSON.stringify({
            all: root.all,
            workspaces: root.workspaces
        }));
    }

    function toggleFocused(): void {
        root.toggle(root.focusedId);
    }

    function apply(): void {
        const ids = new Set([...Object.keys(root.declared), ...root.workspaces]);
        const msgs = [];
        for (const id of ids) {
            const on = root.workspaces.includes(id);
            msgs.push(`eval hl.window_rule({ name = "caelestia-float-ws-${id}", match = { workspace = "${id}" }, float = true, size = "(monitor_w*0.5) (monitor_h*0.55)", center = true, enabled = ${on} })`);
            root.declared[id] = true;
        }
        msgs.push(`eval hl.window_rule({ name = "caelestia-float-all", match = { class = ".*" }, float = true, size = "(monitor_w*0.5) (monitor_h*0.55)", center = true, enabled = ${root.all} })`);
        Hypr.extras.batchMessage(msgs);
    }

    function load(): void {
        const text = store.text();
        try {
            // A plain list is what the first version saved
            const saved = text ? JSON.parse(text) : [];
            const ids = Array.isArray(saved) ? saved : saved?.workspaces;
            root.workspaces = Array.isArray(ids) ? ids.map(String) : [];
            root.all = !Array.isArray(saved) && saved?.all === true;
        } catch (e) {
            root.workspaces = [];
            root.all = false;
        }
        root.apply();
    }

    // The file is read as the service is made (blockLoading), but `loaded` is only reported a
    // moment later; read it here as well, so a toggle in that moment can't save over the list
    Component.onCompleted: root.load()

    FileView {
        id: store

        path: `${Paths.state}/floating-workspaces.json`
        printErrors: false
        // Read before anything can be toggled, so a toggle can never save over a list not yet read
        blockLoading: true
        onLoaded: root.load()
    }

    Connections {
        function onConfigReloaded(): void {
            root.declared = {};
            root.apply();
        }

        target: Hypr
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "floatingWorkspace"
        description: "Toggle floating mode for the focused workspace"
        onPressed: root.toggleFocused()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "floatingAll"
        description: "Toggle floating mode on every workspace"
        onPressed: root.toggleAll()
    }

    IpcHandler {
        function toggle(): void {
            root.toggleFocused();
        }

        function toggleAll(): void {
            root.toggleAll();
        }

        function list(): string {
            return root.all ? `all,${root.workspaces.join(",")}` : root.workspaces.join(",");
        }

        target: "floatingWorkspace"
    }
}
