pragma ComponentBehavior: Bound

import "../../utils/widgetgrid.js" as WidgetGrid
import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services
import qs.modules.lockeditor

// NOTE(fork): the desktop editor. The whole desktop - wallpaper, clock, shortcuts, widget cards - is
// pulled back into a rounded card, with a toolbar above it and a drawer beside it, and everything in
// the card can still be dragged about. Opened from the desktop's right-click menu (DeskMenu.qml).
//
// This item only draws the chrome and works out where the card goes; the shrinking itself is a
// transform Background.qml puts on the layer the desktop is drawn in, read from cardScale/cardX/cardY
// here, so the cards' own hit-testing and their drag maths (mapToItem) follow the card for free.
// Rearranging inside the card is the ordinary widget move mode (ScreenState.widgetEdit); this just
// switches it on with the editor, hides its floating pills, and gives its picker the drawer to live in.
// The drawer also holds the settings of the utilities, taskbar, dashboard and sidebar panels, which
// are Nexus's own pages for them (DeskPanel.qml), and the desktop's own text and floor equalizer
// settings (DeskSettingsPage.qml).
//
// The desktop sits under every window, so an editor opened over a covered desktop first moves this
// monitor onto an empty workspace, and moves it back on the way out if nothing was opened meanwhile.
Item {
    id: root

    required property ShellScreen screen
    required property var screenState
    // The widget layer (DesktopWidgets.qml), once it is loaded
    property Item widgets: null
    // Whether any window is open over this monitor's desktop. Floating ones count too: the desktop is
    // drawn under every window, so the editor would come up behind them
    property bool occupied
    // Space the bar and the border take on each edge
    property real insetLeft
    property real insetRight
    property real insetTop
    property real insetBottom
    property real notchOffset
    readonly property bool open: root.screenState?.deskEdit ?? false

    // The shell's panels the drawer can show the settings of, as their sub-page numbers in Nexus's
    // Panels stack (PageCompRegistry), and how the toolbar labels them. Wallpaper isn't one of the
    // pages: the right-click menu hands that to the launcher's wallpaper switcher as before
    readonly property var panels: ({
            utilities: {
                subPage: 5,
                icon: "construction",
                text: Tr.tr("Utilities")
            },
            taskbar: {
                subPage: 2,
                icon: "dock_to_bottom",
                text: Tr.tr("Taskbar")
            },
            dashboard: {
                subPage: 1,
                icon: "dashboard",
                text: Tr.tr("Dashboard")
            },
            sidebar: {
                subPage: 4,
                icon: "dock_to_right",
                text: Tr.tr("Sidebar")
            }
        })

    readonly property list<string> panelOrder: ["utilities", "taskbar", "dashboard", "sidebar"]
    // Pages the drawer can show that are not one of the shell's panels: the desktop's own text and
    // floor equalizer settings, which are single Nexus pages rather than panels
    readonly property list<string> extraPages: ["text", "floorEq"]
    // What the drawer is showing: the widget picker (owned by the widget layer, so its own buttons and
    // the brush on a card open it too), one of the panels' settings, or nothing, which closes the drawer
    property string panelPage

    readonly property string page: {
        if (root.widgets && (root.widgets.addingWidget || root.widgets.stylingIndex >= 0))
            return "widgets";
        return root.panelPage;
    }

    readonly property bool drawerOpen: root.open && root.page !== ""
    // The page the drawer last showed, so it keeps showing it while it slides away
    property string shownPage
    // ── Escape undoes the page it's pressed on ─────────────────────────────────────────────────
    // NOTE(fork): every change in the editor is written straight to the config, so Done has nothing
    // to save and Escape used to keep it all too. Now the settings a page changes are copied as the
    // page opens, and Escape puts them back before closing. Moving to another page keeps the one
    // left, as Done keeps everything
    property var pageSnapshot: null
    // ── The panels themselves ───────────────────────────────────────────────────────────────────
    // A panel's page also opens the panel, so what is changed can be seen as it changes: the
    // dashboard and the utilities are opened as their shortcuts open them (so the pointer leaving
    // them doesn't close them), the sidebar as its keybind does, and the taskbar is revealed. They
    // are held open while their page is up, and put away when it goes
    property string heldPanel
    // Where the widget picker is put while the editor is up
    readonly property Item pickerHost: pickerSlot
    // Kept on an item of their own: a Behavior on a property of a component's root is what crashes
    // this shell under Qt 6.12 (see DesktopWidgets.qml)
    readonly property real progress: motion.progress
    readonly property real drawerProgress: motion.drawer
    // 1 with the drawer on the left: the utilities and the sidebar open on the right of the screen,
    // where the drawer would sit over them
    readonly property bool drawerLeft: root.shownPage === "utilities" || root.shownPage === "sidebar"
    readonly property real drawerSide: motion.side
    // The dashboard drops from the top over where the toolbar is, so the toolbar goes to the bottom
    // while the dashboard is up
    readonly property bool toolbarLow: root.open && root.page === "dashboard"
    readonly property real toolbarLowness: motion.low
    // How far the desktop is back at full size for a panel's page
    readonly property real panelFull: motion.full
    // ── Geometry ────────────────────────────────────────────────────────────────────────────────
    readonly property real margin: Tokens.padding.extraLarge
    // The panels' settings pages are laid out for Nexus, so they get a wider drawer than the picker
    // The dashboard's page gets a narrower one: the dashboard sits in the middle of the screen and
    // is wider than the card, so the drawer has to fit in the space beside it
    readonly property real drawerWidth: root.shownPage === "dashboard" ? Math.min(460, root.width * 0.2) : root.panels[root.shownPage] ? Math.min(600, root.width * 0.4) : Math.min(440, root.width * 0.3)
    // Low enough to clear the notch hanging from the top bar, the same line the move mode's pills
    // sit on (DesktopWidgets.qml)
    readonly property real toolbarTop: Math.max(root.insetTop + Tokens.padding.large, WidgetGrid.margin * WidgetGrid.unit)
    readonly property real contentTop: root.toolbarTop + toolbar.implicitHeight + Tokens.spacing.large
    readonly property var fitClosed: fit(0, false)
    readonly property var fitRight: fit(root.drawerWidth + root.margin, false)
    readonly property var fitLeft: fit(root.drawerWidth + root.margin, true)

    // Between the two, as the drawer crosses over
    readonly property var fitOpen: ({
            s: root.fitRight.s,
            x: root.fitRight.x + (root.fitLeft.x - root.fitRight.x) * root.drawerSide,
            y: root.fitRight.y
        })

    // Interpolated twice: towards the drawer as it opens, and out of the full screen as the editor
    // does. At progress 0 the card is the screen itself, so the editor standing down is a matter of
    // the arithmetic rather than of anything remembering to hide.
    //
    // NOTE(fork): a panel's page doesn't zoom out at all (panelFull): the panel is the shell's real
    // one at its real size, and only over the desktop at its real size is it where it really sits.
    // Over a shrunken desktop the dashboard hid most of it and the sidebar hung off its edge. The
    // drawer comes in over the side the panel isn't on instead of making room
    readonly property real cardScale: {
        const d = root.drawerProgress;
        const usual = root.fitClosed.s + (root.fitOpen.s - root.fitClosed.s) * d;
        const target = usual + (1 - usual) * root.panelFull;
        return 1 + (target - 1) * root.progress;
    }

    readonly property real cardX: {
        const d = root.drawerProgress;
        const usual = root.fitClosed.x + (root.fitOpen.x - root.fitClosed.x) * d;
        return usual * (1 - root.panelFull) * root.progress;
    }

    readonly property real cardY: {
        const d = root.drawerProgress;
        const usual = root.fitClosed.y + (root.fitOpen.y - root.fitClosed.y) * d;
        return usual * (1 - root.panelFull) * root.progress;
    }

    // The corner the card is cut to, on screen
    readonly property real cardRadius: Tokens.rounding.extraLarge * root.progress
    // ── Lifecycle ───────────────────────────────────────────────────────────────────────────────
    // Whether the move mode has been switched on for this editing session, so the move mode being
    // switched off (Escape, a window opening) can be told apart from it not having started yet
    property bool armed
    property string pendingPage
    property int savedWorkspace: -1
    property int tempWorkspace: -1
    // The empty workspace the editor is shown on. A swipe or a keybind away from it while editing
    // would bring the windows back over the desktop, so the editor puts the monitor straight back
    property int editorWorkspace: -1
    readonly property int activeWorkspaceId: Hypr.monitorFor(root.screen)?.activeWorkspace?.id ?? -1
    // NOTE(fork): the snap back above still lets a swipe slide the windows in first, so while the
    // editor is up Hyprland's workspace swipe is made to go nowhere: the longest swipe distance it
    // allows (2000), a cancel ratio it can never pass, so every swipe springs back, and no flick to
    // force one through. Put back as it was on the way out
    property var savedSwipe: null
    // Holding, or asked to and still waiting for Hyprland's own values to be read first
    property bool swipeHeld
    property bool swipeWanted
    readonly property list<string> swipeKeys: ["workspace_swipe_distance", "workspace_swipe_cancel_ratio", "workspace_swipe_min_speed_to_force"]

    function sectionsFor(page: string): list<string> {
        switch (page) {
        case "dashboard":
            return ["dashboard"];
        case "taskbar":
            return ["bar"];
        case "sidebar":
            return ["sidebar"];
        case "utilities":
            return ["utilities"];
        case "text":
            // The splash text's settings live under utilities in the config
            return ["utilities"];
        }
        // The desktop and the widget picker: the widgets, the clock and the rest of the background
        return ["background"];
    }

    // A plain copy of a config section: its values, its nested groups and its lists
    function copyNode(node: var): var {
        const out = {};
        for (const k in node) {
            if (k === "objectName")
                continue;
            const v = node[k];
            if (typeof v === "function")
                continue;
            if (v && typeof v === "object" && typeof v.insert === "function" && v.values !== undefined)
                out[k] = {
                    __list: v.values.map(e => root.copyNode(e))
                };
            else if (v && typeof v === "object" && typeof v.resetOption === "function")
                out[k] = root.copyNode(v);
            else
                out[k] = v;
        }
        return out;
    }

    // Writes a copy back, touching only what differs, so a page left alone changes nothing
    function restoreNode(node: var, copy: var): void {
        for (const k in copy) {
            const want = copy[k];
            const v = node[k];
            if (want && want.__list !== undefined) {
                const now = v.values.map(e => root.copyNode(e));
                if (JSON.stringify(now) === JSON.stringify(want.__list))
                    continue;
                v.clear();
                for (const e of want.__list) {
                    const flat = {};
                    for (const f in e)
                        if (!(e[f] && typeof e[f] === "object" && !Array.isArray(e[f])))
                            flat[f] = e[f];
                    const added = v.insert(flat);
                    if (added)
                        root.restoreNode(added, e);
                }
            } else if (v && typeof v === "object" && typeof v.resetOption === "function") {
                root.restoreNode(v, want);
            } else if (JSON.stringify(v) !== JSON.stringify(want)) {
                node[k] = want;
            }
        }
    }

    function takePageSnapshot(): void {
        const sections = {};
        for (const name of root.sectionsFor(root.page))
            sections[name] = root.copyNode(GlobalConfig[name]);
        root.pageSnapshot = {
            sections: sections,
            wallpaper: root.panels[root.page] ? "" : Wallpapers.actualCurrent
        };
    }

    // Escape: the page goes back to how it was when it opened, and the editor closes
    function cancelPage(): void {
        const snap = root.pageSnapshot;
        root.pageSnapshot = null;
        if (snap) {
            for (const name in snap.sections)
                root.restoreNode(GlobalConfig[name], snap.sections[name]);
            if (snap.wallpaper && snap.wallpaper !== Wallpapers.actualCurrent)
                Wallpapers.setWallpaper(snap.wallpaper);
        }
        root.close();
    }

    function holdPanel(): void {
        const s = root.screenState;
        if (!s)
            return;
        const want = root.open && root.panels[root.page] ? root.page : "";
        if (root.heldPanel !== "" && root.heldPanel !== want)
            root.releasePanel(root.heldPanel);
        root.heldPanel = want;
        s.deskEditPanel = want;
        // The dashboard's tiles are edited on its first tab
        if (want === "dashboard")
            s.dashboardTab = 0;

        const iw = ShellState.componentsFor(root.screen)?.interactionWrapper ?? null;
        switch (want) {
        case "dashboard":
            if (iw)
                iw.dashboardShortcutActive = true;
            s.dashboard = true;
            break;
        case "utilities":
            if (iw)
                iw.utilitiesShortcutActive = true;
            s.utilities = true;
            break;
        case "sidebar":
            s.sidebar = true;
            break;
        case "taskbar":
            s.bar = true;
            break;
        }
    }

    function releasePanel(panel: string): void {
        const s = root.screenState;
        const iw = ShellState.componentsFor(root.screen)?.interactionWrapper ?? null;
        switch (panel) {
        case "dashboard":
            if (iw)
                iw.dashboardShortcutActive = false;
            s.dashboard = false;
            break;
        case "utilities":
            if (iw)
                iw.utilitiesShortcutActive = false;
            s.utilities = false;
            break;
        case "sidebar":
            s.sidebar = false;
            break;
        case "taskbar":
            s.bar = false;
            break;
        }
    }

    // The biggest the screen fits at, its own shape kept, in what is left round the chrome
    function fit(drawerSpace: real, onLeft: bool): var {
        const w = root.width;
        const h = root.height;
        if (w <= 0 || h <= 0)
            return {
                s: 1,
                x: 0,
                y: 0
            };
        const ax = root.insetLeft + root.margin + (onLeft ? drawerSpace : 0);
        const ay = root.contentTop;
        const aw = Math.max(1, w - root.insetLeft - root.insetRight - root.margin * 2 - drawerSpace);
        const ah = Math.max(1, h - ay - root.insetBottom - root.margin);
        const s = Math.min(aw / w, ah / h);
        return {
            s: s,
            x: ax + (aw - w * s) / 2,
            y: ay + (ah - h * s) / 2
        };
    }

    // NOTE(fork): the values the editor sets, which are never anybody's own; seeing them anywhere
    // else means they were left behind
    function isEditorSwipe(o: var): bool {
        return o["gestures:workspace_swipe_distance"] === 2000 && o["gestures:workspace_swipe_cancel_ratio"] === 1 && o["gestures:workspace_swipe_min_speed_to_force"] === 0;
    }

    // NOTE(fork): the user's own values used to be taken from the shell's copy of Hyprland's options,
    // which isn't read again after the editor changes them. Once it had been read with the editor's
    // values in, the next session saved those as the user's and put them back on the way out, and
    // every swipe sprang back from then on. So the options are read fresh first, the editor's own
    // values are never saved as the user's, and without anything trustworthy to put back Hyprland's
    // config is reloaded instead, which always has the user's
    function holdSwipe(hold: bool): void {
        root.swipeWanted = hold;
        if (hold) {
            if (!root.swipeHeld) {
                swipeRead.restart();
                Hypr.extras.refreshOptions();
            }
        } else {
            swipeRead.stop();
            if (root.swipeHeld)
                root.releaseSwipe();
        }
    }

    function takeSwipe(): void {
        swipeRead.stop();
        if (!root.swipeWanted || root.swipeHeld)
            return;
        const o = Hypr.options;
        const saved = {};
        let ok = !root.isEditorSwipe(o);
        for (const k of root.swipeKeys) {
            const v = o[`gestures:${k}`];
            if (v === undefined)
                ok = false;
            saved[k] = v;
        }
        root.savedSwipe = ok ? saved : null;
        root.swipeHeld = true;
        Hypr.extras.batchMessage(["eval hl.config({ gestures = { workspace_swipe_distance = 2000, workspace_swipe_cancel_ratio = 1, workspace_swipe_min_speed_to_force = 0 } })"]);
    }

    function releaseSwipe(): void {
        const v = root.savedSwipe;
        root.savedSwipe = null;
        root.swipeHeld = false;
        if (v)
            Hypr.extras.batchMessage([`eval hl.config({ gestures = { workspace_swipe_distance = ${v.workspace_swipe_distance}, workspace_swipe_cancel_ratio = ${v.workspace_swipe_cancel_ratio}, workspace_swipe_min_speed_to_force = ${v.workspace_swipe_min_speed_to_force} } })`]);
        else
            Hypr.extras.message("reload");
        // And looked at again once that has gone through, in case it didn't
        swipeCheck.restart();
    }

    function anyEditorOpen(): bool {
        for (const s of Quickshell.screens)
            if (ShellState.forScreen(s)?.deskEdit)
                return true;
        return root.open;
    }

    function close(): void {
        if (root.screenState)
            root.screenState.deskEdit = false;
    }

    function arm(): void {
        if (!root.screenState || root.armed)
            return;
        root.armed = true;
        root.takePageSnapshot();
        root.editorWorkspace = root.activeWorkspaceId;
        root.holdSwipe(true);
        root.screenState.widgetEdit = true;
        if (root.pendingPage === "widgets" && root.widgets)
            root.widgets.addingWidget = true;
        else if (root.panels[root.pendingPage] || root.extraPages.includes(root.pendingPage))
            root.panelPage = root.pendingPage;
        root.pendingPage = "";
        history.reset();
    }

    function park(): void {
        const mon = Hypr.monitorFor(root.screen);
        if (!mon)
            return;

        const special = Hypr.specialWorkspaceFor(mon);
        if (special)
            Hypr.toggleSpecial(special.name);

        const ws = mon.activeWorkspace;
        if (!root.occupied || !ws)
            return;

        const used = new Set(Hypr.workspaces.values.map(w => w.id));
        let free = 1;
        while (used.has(free))
            free++;
        root.savedWorkspace = ws.id;
        root.tempWorkspace = free;
        Hypr.focusWorkspaceOnMonitor(free, mon.name);
    }

    function unpark(): void {
        const saved = root.savedWorkspace;
        const temp = root.tempWorkspace;
        root.savedWorkspace = -1;
        root.tempWorkspace = -1;
        if (saved < 0)
            return;

        // Only put back a monitor still parked where the editor left it, with nothing opened there:
        // anyone who moved on or started something meanwhile meant to
        const mon = Hypr.monitorFor(root.screen);
        const ws = mon?.activeWorkspace;
        if (!mon || ws?.id !== temp || (ws?.toplevels?.values.length ?? 0) > 0)
            return;
        Hypr.focusWorkspaceOnMonitor(saved, mon.name);
    }

    function showPage(page: string): void {
        if (root.widgets) {
            root.widgets.stylingIndex = -1;
            root.widgets.addingWidget = page === "widgets";
        }
        root.panelPage = (root.panels[page] || root.extraPages.includes(page)) ? page : "";
    }

    onPageChanged: {
        if (root.page !== "")
            root.shownPage = root.page;
        root.holdPanel();
        // Leaving a page keeps what was changed on it; the new page is what Escape would undo
        if (root.armed)
            root.takePageSnapshot();
    }

    visible: root.progress > 0
    Component.onDestruction: root.holdSwipe(false)

    onActiveWorkspaceIdChanged: {
        if (!root.open || !root.armed || root.editorWorkspace < 0 || root.activeWorkspaceId === root.editorWorkspace || root.activeWorkspaceId < 0)
            return;
        const mon = Hypr.monitorFor(root.screen);
        if (mon)
            Hypr.focusWorkspaceOnMonitor(root.editorWorkspace, mon.name);
    }

    onOpenChanged: {
        if (root.open) {
            root.pendingPage = root.screenState?.deskEditPage ?? "";
            if (root.screenState)
                root.screenState.deskEditPage = "";
            root.armed = false;
            if (root.occupied) {
                root.park();
                parkTimeout.restart();
            } else {
                root.arm();
            }
        } else {
            parkTimeout.stop();
            root.armed = false;
            root.editorWorkspace = -1;
            root.holdSwipe(false);
            root.panelPage = "";
            root.pendingPage = "";
            if (root.screenState?.widgetEdit)
                root.screenState.widgetEdit = false;
            history.clear();
            root.unpark();
        }
    }

    onOccupiedChanged: {
        if (root.open && !root.occupied && !root.armed)
            root.arm();
    }

    // Hovering in and out of a panel hands it back to the hover rules, which close it again; while
    // its page is up it goes straight back
    Connections {
        function onDashboardChanged(): void {
            if (root.heldPanel === "dashboard" && !root.screenState.dashboard)
                Qt.callLater(root.holdPanel);
        }

        function onUtilitiesChanged(): void {
            if (root.heldPanel === "utilities" && !root.screenState.utilities)
                Qt.callLater(root.holdPanel);
        }

        function onSidebarChanged(): void {
            if (root.heldPanel === "sidebar" && !root.screenState.sidebar)
                Qt.callLater(root.holdPanel);
        }

        function onBarChanged(): void {
            if (root.heldPanel === "taskbar" && !root.screenState.bar)
                Qt.callLater(root.holdPanel);
        }

        target: root.screenState
        ignoreUnknownSignals: true
    }

    Item {
        id: motion

        property real progress: root.open ? 1 : 0
        property real drawer: root.drawerOpen ? 1 : 0
        property real side: root.drawerLeft ? 1 : 0
        property real low: root.toolbarLow ? 1 : 0
        property real full: root.open && root.panels[root.page] !== undefined ? 1 : 0

        Behavior on full {
            Anim {
                type: Anim.Emphasized
            }
        }

        Behavior on side {
            Anim {
                type: Anim.Emphasized
            }
        }

        Behavior on low {
            Anim {
                type: Anim.Emphasized
            }
        }

        Behavior on progress {
            Anim {
                type: Anim.Emphasized
            }
        }

        Behavior on drawer {
            Anim {
                type: Anim.Emphasized
            }
        }
    }

    // Takes the swipe once the fresh read is in, or after a moment if it never comes
    Timer {
        id: swipeRead

        interval: 600
        onTriggered: root.takeSwipe()
    }

    Connections {
        function onOptionsChanged(): void {
            if (swipeRead.running)
                root.takeSwipe();
            else if (swipeCheck.checking) {
                swipeCheck.checking = false;
                if (!root.swipeHeld && !root.anyEditorOpen() && root.isEditorSwipe(Hypr.options))
                    Hypr.extras.message("reload");
            }
        }

        target: Hypr.extras
    }

    // Shortly after letting go, and shortly after the shell starts (a crash or restart mid-edit
    // never lets go): if the editor's values are still set and no editor is up, reload
    Timer {
        id: swipeCheck

        property bool checking

        running: true
        interval: 1500

        onTriggered: {
            checking = true;
            Hypr.extras.refreshOptions();
        }
    }

    // The desktop's widgets are only for editing on the Desktop and Widgets pages
    Binding {
        target: root.widgets
        property: "editPaused"
        value: root.open && root.panels[root.page] !== undefined
        when: root.widgets !== null
    }

    // NOTE(fork): Escape leaves the whole editor from wherever it is: the widget picker, a panel's
    // settings, the dashboard being edited, undoing the page it's on (cancelPage). Only the item that
    // held focus used to hear it, and a click on a setting in the drawer took focus off it, so Escape
    // did nothing from there
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: root.open
        onActivated: root.cancelPage()
    }

    // The workspace never cleared (a rule, a window that followed): stand down rather than sit in a
    // mode with the desktop still out of sight
    Timer {
        id: parkTimeout

        interval: 2000

        onTriggered: {
            if (!root.open || root.armed)
                return;
            root.close();
            Toaster.toast(Tr.tr("Desktop is covered"), Tr.tr("Couldn't clear the windows off this workspace to edit the desktop"), "edit", Toast.Info);
        }
    }

    // Escape on the desktop, or a window opening over it, ends the move mode; the editor goes with it
    Connections {
        function onWidgetEditChanged(): void {
            if (root.open && root.armed && !root.screenState.widgetEdit)
                root.close();
        }

        target: root.screenState
        ignoreUnknownSignals: true
    }

    // ── History ─────────────────────────────────────────────────────────────────────────────────
    // The widget layout and the wallpaper, as they stood before each change made in the editor.
    // Everything in the editor writes straight to the config (a drop pins every card at once), so
    // changes are watched rather than reported, and settled over a moment so one drop is one step
    QtObject {
        id: history

        property var undoStack: []
        property var redoStack: []
        property string current
        property bool applying
        readonly property var entries: GlobalConfig.background.desktopWidgets.entries

        // Reads every field of every entry, so this is worked out again when any of them changes
        readonly property string signature: {
            if (!root.open)
                return "";
            const layout = history.entries.values.map(e => ({
                        id: e.id,
                        type: e.type,
                        enabled: e.enabled,
                        col: e.col,
                        row: e.row,
                        right: e.right,
                        w: e.w,
                        h: e.h
                    }));
            return JSON.stringify({
                layout: layout,
                wallpaper: Wallpapers.actualCurrent
            });
        }

        function reset(): void {
            undoStack = [];
            redoStack = [];
            current = signature;
            applying = false;
        }

        function clear(): void {
            undoStack = [];
            redoStack = [];
            current = "";
            settle.stop();
        }

        function commit(): void {
            const now = signature;
            if (!root.armed || now === "" || now === current)
                return;
            if (!applying && current !== "") {
                undoStack = [...undoStack, current];
                redoStack = [];
            }
            current = now;
            applying = false;
        }

        function apply(snapshot: string): void {
            const state = JSON.parse(snapshot);
            applying = true;

            const list = entries;
            while (list.count > state.layout.length)
                list.remove(list.count - 1);
            state.layout.forEach((e, i) => {
                if (i >= list.count) {
                    list.insert(e);
                    return;
                }
                const node = list.at(i);
                for (const key of ["id", "type", "enabled", "col", "row", "right", "w", "h"])
                    if (e[key] !== undefined && node[key] !== e[key])
                        node[key] = e[key];
            });

            if (state.wallpaper && state.wallpaper !== Wallpapers.actualCurrent)
                Wallpapers.setWallpaper(state.wallpaper);
            settle.restart();
        }

        function undo(): void {
            if (undoStack.length === 0)
                return;
            const previous = undoStack[undoStack.length - 1];
            undoStack = undoStack.slice(0, -1);
            redoStack = [...redoStack, current];
            apply(previous);
        }

        function redo(): void {
            if (redoStack.length === 0)
                return;
            const next = redoStack[redoStack.length - 1];
            redoStack = redoStack.slice(0, -1);
            undoStack = [...undoStack, current];
            apply(next);
        }

        onSignatureChanged: settle.restart()
    }

    Timer {
        id: settle

        interval: 120
        onTriggered: history.commit()
    }

    // ── Toolbar ─────────────────────────────────────────────────────────────────────────────────
    StyledRect {
        id: toolbar

        // Comes down from above the screen with the card pulling back
        x: (root.width - width) / 2 + root.notchOffset

        // Down at the bottom of the screen while the dashboard is up (toolbarLow)
        y: {
            const top = root.toolbarTop - (1 - root.progress) * (root.toolbarTop + implicitHeight);
            const bottom = root.height - root.insetBottom - root.margin - implicitHeight;
            return top + (bottom - top) * root.toolbarLowness;
        }

        opacity: root.progress
        enabled: root.open
        implicitWidth: toolbarRow.implicitWidth + Tokens.padding.small * 2
        implicitHeight: toolbarRow.implicitHeight + Tokens.padding.small * 2
        width: implicitWidth
        height: implicitHeight
        radius: Tokens.rounding.full
        color: Colours.palette.m3surfaceContainer

        Elevation {
            anchors.fill: parent
            z: -1
            radius: parent.radius
            level: 2
        }

        // NOTE(fork): the highlight behind the page that is open, which slides to the next one like a
        // drop of goo: the edge going first races ahead and the other catches up, stretching the
        // pill out between the two and pulling it back in as it lands
        StyledRect {
            id: goo

            readonly property Item target: {
                root.page;
                toolbarRow.implicitWidth;
                const kids = toolbarRow.children;
                for (let i = 0; i < kids.length; i++)
                    if (kids[i].visible && kids[i].pageKey === root.page)
                        return kids[i];
                return null;
            }

            readonly property real targetL: target ? toolbarRow.x + target.x : 0
            readonly property real targetR: target ? targetL + target.width : 0
            property real l
            property real r
            property bool rightward
            property bool ready

            function move(): void {
                if (!goo.target)
                    return;
                goo.rightward = goo.targetL > goo.l;
                goo.l = goo.targetL;
                goo.r = goo.targetR;
                if (!goo.ready)
                    Qt.callLater(() => goo.ready = true);
            }

            onTargetLChanged: move()
            onTargetRChanged: move()
            Component.onCompleted: move()
            x: goo.l
            width: Math.max(0, goo.r - goo.l)
            y: toolbarRow.y + (goo.target?.y ?? 0)
            height: goo.target?.height ?? 0
            radius: Tokens.rounding.full
            color: Colours.palette.m3secondaryContainer
            opacity: goo.target ? 1 : 0

            // Leading edge fast, trailing edge slow
            Behavior on l {
                enabled: goo.ready && root.progress >= 1

                NumberAnimation {
                    duration: goo.rightward ? 420 : 220
                    easing.type: goo.rightward ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: 1.2
                }
            }

            Behavior on r {
                enabled: goo.ready && root.progress >= 1

                NumberAnimation {
                    duration: goo.rightward ? 220 : 420
                    easing.type: goo.rightward ? Easing.OutCubic : Easing.OutBack
                    easing.overshoot: 1.2
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        RowLayout {
            id: toolbarRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            EditorButton {
                property string pageKey: ""

                icon: "desktop_windows"
                text: Tr.tr("Desktop")
                tone: "plain"
                fillChecked: false
                checked: root.page === ""
                onActivated: root.showPage("")
            }

            EditorButton {
                property string pageKey: "widgets"

                icon: "widgets"
                text: Tr.tr("Widgets")
                tone: "plain"
                fillChecked: false
                visible: root.widgets !== null
                checked: root.page === "widgets"
                onActivated: root.showPage(root.page === "widgets" ? "" : "widgets")
            }

            EditorButton {
                property string pageKey: "text"

                icon: "subtitles"
                text: Tr.tr("Splash text")
                tone: "plain"
                fillChecked: false
                checked: root.page === "text"
                onActivated: root.showPage(root.page === "text" ? "" : "text")
            }

            EditorButton {
                property string pageKey: "floorEq"

                icon: "equalizer"
                text: Tr.tr("Desktop visualizer")
                tone: "plain"
                fillChecked: false
                checked: root.page === "floorEq"
                onActivated: root.showPage(root.page === "floorEq" ? "" : "floorEq")
            }

            Repeater {
                model: root.panelOrder

                EditorButton {
                    required property string modelData
                    readonly property string pageKey: modelData

                    icon: root.panels[modelData].icon
                    text: root.panels[modelData].text
                    tone: "plain"
                    fillChecked: false
                    checked: root.page === modelData
                    onActivated: root.showPage(root.page === modelData ? "" : modelData)
                }
            }

            Separator {}

            EditorButton {
                icon: "undo"
                tone: "plain"
                disabled: history.undoStack.length === 0
                onActivated: history.undo()
            }

            EditorButton {
                icon: "redo"
                tone: "plain"
                disabled: history.redoStack.length === 0
                onActivated: history.redo()
            }

            Separator {}

            EditorButton {
                icon: "check"
                text: Tr.tr("Done")
                tone: "primary"
                onActivated: root.close()
            }
        }
    }

    // ── Drawer ──────────────────────────────────────────────────────────────────────────────────
    StyledRect {
        id: drawer

        readonly property real rightX: root.width - root.insetRight - root.margin - width
        readonly property real leftX: root.insetLeft + root.margin
        readonly property real restX: rightX + (leftX - rightX) * root.drawerSide
        // Off whichever edge it sits against
        readonly property real hiddenOffset: (width + root.margin) * (root.drawerSide > 0.5 ? -1 : 1) + (root.drawerSide > 0.5 ? -root.insetLeft : root.insetRight)

        // Slides in from the screen's edge as the card makes room for it
        x: restX + (1 - root.drawerProgress) * hiddenOffset
        y: root.contentTop
        width: root.drawerWidth
        height: Math.max(0, root.height - root.contentTop - root.insetBottom - root.margin)
        visible: root.drawerProgress > 0
        opacity: Math.min(1, root.drawerProgress * 1.5) * root.progress
        enabled: root.drawerOpen
        radius: Tokens.rounding.extraLarge
        color: Colours.palette.m3surfaceContainer

        Elevation {
            anchors.fill: parent
            z: -1
            radius: parent.radius
            level: 3
        }

        // Swallows presses on the drawer's own surface
        MouseArea {
            anchors.fill: parent
        }

        // NOTE(fork): switching to another kind of page while the drawer is open fades the new one
        // up into place, rather than swapping it in on the spot. The two desktop pages (text and
        // floor equalizer) slide between themselves instead (DeskSettingsPage.qml)
        property string lastPage
        readonly property string pageGroup: root.extraPages.includes(root.shownPage) ? "desk" : root.shownPage

        onPageGroupChanged: {
            if (lastPage !== "" && pageGroup !== "" && root.drawerProgress > 0.99)
                pageSwap.restart();
            lastPage = pageGroup;
        }

        Behavior on width {
            enabled: root.drawerProgress > 0.99

            Anim {
                type: Anim.DefaultSpatial
            }
        }

        ParallelAnimation {
            id: pageSwap

            Anim {
                target: pages
                property: "opacity"
                from: 0
                to: 1
                type: Anim.DefaultEffects
            }

            Anim {
                target: pages
                property: "y"
                from: Tokens.padding.extraLarge
                to: 0
                type: Anim.DefaultSpatial
            }
        }

        Item {
            id: pages

            width: parent.width
            height: parent.height

        // The widget layer parents its picker here (DesktopWidgets.qml) while the editor is up
        Item {
            id: pickerSlot

            anchors.fill: parent
            visible: root.shownPage === "widgets"
        }

        // The panel's settings, as Nexus has them
        Loader {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            active: !!root.panels[root.shownPage] && root.drawerProgress > 0
            visible: active

            sourceComponent: DeskPanel {
                screen: root.screen
                subPage: root.panels[root.shownPage]?.subPage ?? 0
                panel: root.shownPage
                screenState: root.screenState
            }
        }

        // The desktop's own settings - the bottom line and the floor equalizer, as Nexus has them
        Loader {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            active: root.extraPages.includes(root.shownPage) && root.drawerProgress > 0
            visible: active

            sourceComponent: DeskSettingsPage {
                screen: root.screen
                kind: root.shownPage
            }
        }
        }
    }

    component Separator: Rectangle {
        Layout.fillHeight: true
        Layout.topMargin: Tokens.padding.small
        Layout.bottomMargin: Tokens.padding.small
        implicitWidth: 1
        color: Colours.palette.m3outlineVariant
    }
}
