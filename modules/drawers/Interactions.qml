import QtQuick
import QtQuick.Controls
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.bar as Bar
import qs.modules.bar.popouts as BarPopouts

CustomMouseArea {
    id: root

    required property ShellScreen screen
    required property BarPopouts.Wrapper popouts
    required property ScreenState screenState
    required property Panels panels
    required property Bar.BarWrapper bar
    required property real borderThickness
    required property bool fullscreen

    property point dragStart
    // Where the pointer set off from heading for the open popout, when it was last seen getting
    // closer to it, how far off it was then, and where it was on the move before this one. See
    // inSafeTriangle
    property point popoutApex: Qt.point(-1, -1)
    property double popoutApexAt: 0
    property real popoutApexDist: 0
    property point popoutLast: Qt.point(-1, -1)
    // How long a pointer that has stopped counts as still on its way. Long enough to cross the gap
    // at a human speed, short enough that one left sitting in it gives up rather than holding the
    // popout open for as long as it stays there
    readonly property int safeTriangleGrace: 350
    property bool dashboardShortcutActive

    // NOTE(fork): the panel the desk editor is holding open to customise (DeskEditor.qml). The
    // hover and drag rules below would otherwise put it away the moment the pointer left it, the
    // editor would put it straight back, and the two would fight over it (and over the dashboard's
    // edit mode, which closing it ends)
    readonly property string deskHeld: screenState.deskEdit ? screenState.deskEditPanel : ""
    property bool osdShortcutActive
    property bool utilitiesShortcutActive

    // Hot corners: each corner of the screen can be given a panel to open or a capture action to
    // run when the pointer comes to rest in it (set in settings, under Panels)
    readonly property int hotCornerSize: GlobalConfig.hotCorners.size
    // What the corner the pointer is resting in is set to do, or None while it is in none of them
    property int armedAction: HotCornerAction.None
    // Set when a corner pulls the sidebar out, so it slides back in once the pointer leaves it, the
    // same way it does when Config.sidebar.showOnHover is on
    property bool sidebarCornerActive
    // Set when the edge-hover trigger is what opened the sidebar (as opposed to a keybind or
    // other shortcut), so leaving the pointer away from it closes it again only in that case -
    // otherwise a sidebar opened by keybind while the pointer is elsewhere would close itself on
    // the very next mouse move
    property bool sidebarHoverActive
    // NOTE(fork): a sidebar opened some other way (a touchpad swipe, a keybind) goes away like a
    // hovered one too, but only once the pointer has been over it: then leaving it closes it. Left
    // alone, never touched by the pointer, it stays open as before
    property bool sidebarLeaveArmed

    function setPanel(name: string, value: bool): void {
        if (!value && root.deskHeld === (name === "bar" ? "taskbar" : name))
            return;
        root.screenState[name] = value;
    }

    // The panel a point in a corner is set to open, or None if it is in no corner, the shell is
    // showing a fullscreen window, or the panel the corner names is switched off
    function cornerAction(x: real, y: real): int {
        if (fullscreen)
            return HotCornerAction.None;

        const size = root.hotCornerSize;
        const left = x <= size;
        const right = x >= width - size;
        const top = y <= size;
        if ((!left && !right) || (!top && y < height - size))
            return HotCornerAction.None;

        const action = top ? (left ? Config.hotCorners.topLeft : Config.hotCorners.topRight) : left ? Config.hotCorners.bottomLeft : Config.hotCorners.bottomRight;
        if (action === HotCornerAction.Overview && !Config.overview.enabled)
            return HotCornerAction.None;
        if (action === HotCornerAction.Sidebar && !Config.sidebar.enabled)
            return HotCornerAction.None;
        // NOTE(fork): the scanner is a plugin, so its corner only acts while the plugin is on
        if (action === HotCornerAction.Qr && !GlobalConfig.plugins.qrScan.enabled)
            return HotCornerAction.None;

        return action;
    }

    function updateHotCorner(x: real, y: real): void {
        const action = root.cornerAction(x, y);
        if (action === root.armedAction)
            return;

        root.armedAction = action;
        if (action === HotCornerAction.None)
            hotCornerTimer.stop();
        else
            hotCornerTimer.restart();
    }

    function withinPanelHeight(panel: Item, x: real, y: real): bool {
        const panelY = bar.insetTop + panel.y;
        return y >= panelY - Config.border.rounding && y <= panelY + panel.height + Config.border.rounding;
    }

    function withinPanelWidth(panel: Item, x: real, y: real): bool {
        const panelX = bar.insetLeft + panel.x;
        return x >= panelX - Config.border.rounding && x <= panelX + panel.width + Config.border.rounding;
    }

    function inLeftPanel(panel: Item, x: real, y: real): bool {
        return x < bar.insetLeft + panel.x + panel.width && withinPanelHeight(panel, x, y);
    }

    function inRightPanel(panel: Item, x: real, y: real): bool {
        // A bar on this edge takes priority over panels that would otherwise be triggered from it
        if (bar.onRight && x > width - bar.clampedThickness)
            return false;
        return x > Math.min(width - Config.border.minThickness, bar.insetLeft + panel.x) && withinPanelHeight(panel, x, y);
    }

    // Whether the pointer is over the bar popout's final area, or the gap between it and the bar. Uses the popout's
    // target geometry rather than its animated one, so it can be reached while it is still opening.
    function inPopout(x: real, y: real): bool {
        const w = panels.popoutsWrapper;
        const m = Config.border.rounding;
        let l = bar.insetLeft + w.targetX - m;
        let r = bar.insetLeft + w.targetX + w.targetW + m;
        let t = bar.insetTop + w.targetY - m;
        let b = bar.insetTop + w.targetY + w.targetH + m;
        if (bar.onLeft)
            l = 0;
        else if (bar.onRight)
            r = width;
        else if (bar.onTop)
            t = 0;
        else
            b = height;
        return x >= l && x <= r && y >= t && y <= b;
    }

    // The popout's near edge - the side facing the bar, which a pointer leaving the bar is aimed
    // at - as { x1, y1, x2, y2 }
    function popoutEdge(): var {
        const w = panels.popoutsWrapper;
        const l = bar.insetLeft + w.targetX;
        const r = l + w.targetW;
        const t = bar.insetTop + w.targetY;
        const b = t + w.targetH;

        if (bar.onLeft)
            return ({
                    x1: l,
                    y1: t,
                    x2: l,
                    y2: b
                });
        if (bar.onRight)
            return ({
                    x1: r,
                    y1: t,
                    x2: r,
                    y2: b
                });
        if (bar.onTop)
            return ({
                    x1: l,
                    y1: t,
                    x2: r,
                    y2: t
                });
        return ({
                x1: l,
                y1: b,
                x2: r,
                y2: b
            });
    }

    // How far the pointer still has to go to reach the popout
    function popoutDistance(x: real, y: real): real {
        const edge = root.popoutEdge();
        return edge.x1 === edge.x2 ? Math.abs(x - edge.x1) : Math.abs(y - edge.y1);
    }

    // Whether this move was a move at the popout rather than a move along the bar: more of it went
    // across, towards the popout, than went along. This is what tells going to the popout apart
    // from going to another icon, and it is read fresh on every move, so a pointer that turns and
    // runs along the bar - or simply arrives somewhere and stays - stops being on its way at once
    function headingForPopout(x: real, y: real): bool {
        if (popoutLast.x < 0)
            return false;

        const edge = root.popoutEdge();
        const sideways = edge.x1 === edge.x2;
        const towards = sideways ? (edge.x1 >= popoutLast.x ? 1 : -1) : (edge.y1 >= popoutLast.y ? 1 : -1);
        const across = towards * (sideways ? x - popoutLast.x : y - popoutLast.y);
        const along = Math.abs(sideways ? y - popoutLast.y : x - popoutLast.x);
        return across > 0 && across >= along;
    }

    // The triangle rule: a pointer heading from the item it opened a popout from towards the popout
    // itself is on its way there, so while it is inside the triangle drawn from where it set off to
    // the two ends of the popout's near edge, nothing takes the popout over and nothing closes it -
    // a diagonal run at the battery popout no longer turns into the network one on the way past.
    //
    // The triangle alone is a wide fan - the popout is tall and its edge is only a little way off,
    // so from one icon it covers most of the ones above and below, and resting on the bluetooth
    // icon left the network popout up. So the pointer has to be moving at the popout as well: the
    // triangle says where it is pointed, the move says whether it is going there. And it holds
    // only while the pointer keeps closing on the popout - stall on the way and the grace runs out.
    function inSafeTriangle(x: real, y: real): bool {
        if (!popouts.hasCurrent || popoutApex.x < 0)
            return false;
        if (Date.now() - popoutApexAt > root.safeTriangleGrace)
            return false;
        if (!root.headingForPopout(x, y))
            return false;

        const edge = root.popoutEdge();
        return root.inTriangle(x, y, popoutApex.x, popoutApex.y, edge.x1, edge.y1, edge.x2, edge.y2);
    }

    // Which side of the line ab a point sits on; three with the same sign mean the point is inside
    function side(px: real, py: real, ax: real, ay: real, bx: real, by: real): real {
        return (px - bx) * (ay - by) - (ax - bx) * (py - by);
    }

    function inTriangle(px: real, py: real, ax: real, ay: real, bx: real, by: real, cx: real, cy: real): bool {
        const d1 = root.side(px, py, ax, ay, bx, by);
        const d2 = root.side(px, py, bx, by, cx, cy);
        const d3 = root.side(px, py, cx, cy, ax, ay);
        return !((d1 < 0 || d2 < 0 || d3 < 0) && (d1 > 0 || d2 > 0 || d3 > 0));
    }

    // The empty stretch of the bar between its two ends: panels on the bar's own edge can still be reached from it
    function inBarMiddle(x: real): bool {
        return bar.hasMiddle && x >= bar.middleStart && x <= bar.middleEnd;
    }

    function inTopPanel(panel: Item, x: real, y: real): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        if (bar.onTop && y < bar.clampedThickness && !inBarMiddle(x))
            return false;
        return y < Math.max(Config.border.minThickness, bar.insetTop + panelHeight) && withinPanelWidth(panel, x, y);
    }

    function inBottomPanel(panel: Item, x: real, y: real, isCorner = false): bool {
        const panelHeight = panel.height * (1 - (panel.offsetScale ?? 0)); // qmllint disable missing-property
        if (bar.onBottom && y > height - bar.clampedThickness && !inBarMiddle(x))
            return false;
        return y > height - Math.max(Config.border.minThickness, bar.insetBottom + panelHeight) - (isCorner ? Config.border.rounding : 0) && withinPanelWidth(panel, x, y);
    }

    // Panels that open from a side edge (OSD, session menu, sidebar) can each be on the left or the right
    function inSidePanel(panel: Item, left: bool, x: real, y: real): bool {
        return left ? inLeftPanel(panel, x, y) : inRightPanel(panel, x, y);
    }

    // Whether the pointer is where this panel sits once fully open, rather than wherever it
    // currently is mid-slide. inLeftPanel/inRightPanel hit-test the panel's live, animating x,
    // which only covers as much width as it has slid into so far - a pointer moving in fast
    // enough to outrun that animation reads as having left the panel and closes it right back.
    // Same class of bug inPopout already works around with its own target geometry.
    function inRestingSidePanel(panel: Item, left: bool, x: real, y: real): bool {
        const edge = left ? bar.insetLeft + panel.width : width - panel.width;
        const within = left ? x < edge : x > edge;
        return within && withinPanelHeight(panel, x, y);
    }

    // Whether px is at the screen edge such a panel comes from (or over the panel itself)
    function atSideEdge(px: real, panel: Item, left: bool): bool {
        if (left)
            return px < Math.max(Config.border.minThickness, bar.insetLeft + panel.x + panel.width);
        return px > Math.min(width - Config.border.minThickness, bar.insetLeft + panel.x);
    }

    // Positive when a drag moves away from the edge such a panel comes from (into the screen)
    function inward(dx: real, left: bool): real {
        return left ? dx : -dx;
    }

    // Whether px is clear of the open sidebar, if the panel in question sits on the sidebar's side
    function outOfSidebar(px: real, left: bool): bool {
        if (left !== panels.stackLeft)
            return true;
        const w = panels.sidebar.width * (1 - panels.sidebar.offsetScale);
        return left ? px > w : px < width - w;
    }

    // Whether the pointer is in the trigger zone of a panel hanging from the top or bottom edge
    function inEdgePanel(panel: Item, atTop: bool, x: real, y: real, isCorner = false): bool {
        return atTop ? inTopPanel(panel, x, y) : inBottomPanel(panel, x, y, isCorner);
    }

    function onWheel(event: WheelEvent): void {
        if (fullscreen)
            return;
        if (bar.isOver(event.x, event.y, width, height)) {
            bar.handleWheel(bar.vertical ? event.y : event.x, event.angleDelta);
        }
    }

    anchors.fill: parent

    acceptedButtons: fullscreen ? Qt.NoButton : Qt.AllButtons

    hoverEnabled: true

    onPressed: event => dragStart = Qt.point(event.x, event.y)

    onContainsMouseChanged: {
        if (!containsMouse) {
            root.armedAction = HotCornerAction.None;
            hotCornerTimer.stop();
            root.panels.dock.edgeHovered = false;

            // Only hide if not activated by shortcut
            if (!osdShortcutActive) {
                screenState.osd = false;
                root.panels.osd.hovered = false;
            }

            if (!dashboardShortcutActive)
                root.setPanel("dashboard", false);

            if (!utilitiesShortcutActive)
                root.setPanel("utilities", false);

            if (!popouts.currentName.startsWith("traymenu") || ((popouts.current as StackView)?.depth ?? 0) <= 1) {
                popouts.hasCurrent = false;
                bar.closeTray();
            }

            if (Config.bar.showOnHover)
                bar.isHovered = false;

            // A corner or hover trigger that pulled the sidebar out lets it go again the same way,
            // as once the pointer is off the drawer window no further movement reaches this area.
            // One opened some other way (a keybind) stays open regardless of where the pointer is.
            if (root.sidebarHoverActive || root.sidebarCornerActive || root.sidebarLeaveArmed)
                root.setPanel("sidebar", false);
        }
    }

    onPositionChanged: event => {
        root.updateHotCorner(event.x, event.y);

        if (popouts.isDetached)
            return;

        const x = event.x;
        const y = event.y;
        const dragX = x - dragStart.x;
        const dragY = y - dragStart.y;

        if (fullscreen) {
            root.panels.osd.hovered = inSidePanel(panels.osdWrapper, panels.osdLeft, x, y);
            return;
        }

        // Show bar in non-exclusive mode on hover
        if (!screenState.bar && Config.bar.showOnHover && bar.isOver(x, y, width, height, true))
            bar.isHovered = true;

        // Show/hide bar on drag (dragging away from its edge reveals it)
        if (pressed && bar.isOver(dragStart.x, dragStart.y, width, height, true)) {
            const barDrag = bar.onLeft ? dragX : bar.onRight ? -dragX : bar.onTop ? dragY : -dragY;
            if (barDrag > Config.bar.dragThreshold)
                root.setPanel("bar", true);
            else if (barDrag < -Config.bar.dragThreshold)
                root.setPanel("bar", false);
        }

        if (panels.sidebar.offsetScale === 1) {
            // Show osd on hover
            const inOsdArea = inSidePanel(panels.osdWrapper, panels.osdLeft, x, y);
            const showOsd = inOsdArea && (Config.osd.showOnHover || screenState.osd);

            // Always update visibility based on hover if not in shortcut mode
            if (!osdShortcutActive) {
                screenState.osd = showOsd;
                root.panels.osd.hovered = showOsd;
            } else if (inOsdArea) {
                // If hovering over OSD area while in shortcut mode, transition to hover control
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            const showSidebar = pressed && atSideEdge(dragStart.x, panels.sidebar, panels.stackLeft);

            // Show sidebar on hover (top-right corner, bounded by notification panel height)
            if (Config.sidebar.showOnHover && Config.sidebar.enabled) {
                const sidebarTriggerY = Math.max(Config.sidebar.minHoverThreshold, panels.notifsWithStack && panels.notifsTop ? panels.notifications.y + panels.notifications.height + borderThickness : 0);
                const showSidebarHover = atSideEdge(x, panels.sidebar, panels.stackLeft) && y <= sidebarTriggerY;
                if (showSidebarHover && !screenState.sidebar) {
                    root.sidebarHoverActive = true;
                    root.setPanel("sidebar", true);
                }
            }

            // Show/hide session on drag
            if (pressed && inSidePanel(panels.sessionWrapper, panels.sessionLeft, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                const sessionInward = inward(dragX, panels.sessionLeft);
                if (sessionInward > Config.session.dragThreshold)
                    screenState.session = true;
                else if (sessionInward < -Config.session.dragThreshold)
                    screenState.session = false;

                // Show sidebar on drag if in session area and session is nearly fully visible
                if (showSidebar && panels.session.offsetScale <= 0 && inward(dragX, panels.stackLeft) > Config.sidebar.dragThreshold)
                    root.setPanel("sidebar", true);
            } else if (showSidebar && inward(dragX, panels.stackLeft) > Config.sidebar.dragThreshold) {
                // Show sidebar on drag if not in session area
                root.setPanel("sidebar", true);
            }
        } else {
            // Show osd on hover
            const inOsdArea = outOfSidebar(x, panels.osdLeft) && inSidePanel(panels.osdWrapper, panels.osdLeft, x, y);
            const showOsd = inOsdArea && (Config.osd.showOnHover || screenState.osd);

            // Always update visibility based on hover if not in shortcut mode
            if (!osdShortcutActive) {
                screenState.osd = showOsd;
                root.panels.osd.hovered = showOsd;
            } else if (inOsdArea) {
                // If hovering over OSD area while in shortcut mode, transition to hover control
                osdShortcutActive = false;
                root.panels.osd.hovered = true;
            }

            // Show/hide session on drag
            if (pressed && outOfSidebar(x, panels.sessionLeft) && inSidePanel(panels.sessionWrapper, panels.sessionLeft, dragStart.x, dragStart.y) && withinPanelHeight(panels.sessionWrapper, x, y)) {
                const sessionInward = inward(dragX, panels.sessionLeft);
                if (sessionInward > Config.session.dragThreshold)
                    screenState.session = true;
                else if (sessionInward < -Config.session.dragThreshold)
                    screenState.session = false;
            }

            // Show/hide sidebar on hover, or once a hot corner has pulled it out. Only closes it
            // again when this is what opened it in the first place (sidebarHoverActive/
            // sidebarCornerActive) - one opened by a keybind instead stays open regardless of
            // where the pointer happens to be, same as before showOnHover existed
            if (((Config.sidebar.showOnHover && Config.sidebar.enabled) || root.sidebarCornerActive) && !pressed) {
                const sidebarTriggerY = Math.max(Config.sidebar.minHoverThreshold, panels.notifsWithStack && panels.notifsTop ? panels.notifications.y + panels.notifications.height + borderThickness : 0);
                const showSidebarHover = Config.sidebar.showOnHover && atSideEdge(x, panels.sidebar, panels.stackLeft) && y <= sidebarTriggerY;
                if (showSidebarHover && !screenState.sidebar) {
                    root.sidebarHoverActive = true;
                    root.setPanel("sidebar", true);
                } else if (root.sidebarHoverActive || root.sidebarCornerActive) {
                    // Hovering the utilities panel that shares the stack keeps the sidebar open too
                    const inSidebarArea = inRestingSidePanel(panels.sidebar, panels.stackLeft, x, y) || (panels.sessionWithStack && inRestingSidePanel(panels.sessionWrapper, panels.sessionLeft, x, y)) || inRestingSidePanel(panels.utilities, panels.stackLeft, x, y);
                    if (!inSidebarArea)
                        root.setPanel("sidebar", false);
                }
            }

            // NOTE(fork): opened some other way, it is armed once the pointer is over it and closes
            // as the pointer leaves (see sidebarLeaveArmed)
            if (screenState.sidebar && !root.sidebarHoverActive && !root.sidebarCornerActive && !pressed) {
                const inSidebarArea = inRestingSidePanel(panels.sidebar, panels.stackLeft, x, y) || (panels.sessionWithStack && inRestingSidePanel(panels.sessionWrapper, panels.sessionLeft, x, y)) || inRestingSidePanel(panels.utilities, panels.stackLeft, x, y);
                if (inSidebarArea)
                    root.sidebarLeaveArmed = true;
                else if (root.sidebarLeaveArmed)
                    root.setPanel("sidebar", false);
            }

            // Hide sidebar on drag
            if (pressed && inSidePanel(panels.sidebar, panels.stackLeft, dragStart.x, 0) && inward(dragX, panels.stackLeft) < -Config.sidebar.dragThreshold)
                root.setPanel("sidebar", false);
        }

        // Show launcher on hover, or show/hide on drag if hover is disabled
        if (Config.launcher.showOnHover) {
            if (!screenState.launcher && inEdgePanel(panels.launcher, panels.launcher.atTop, x, y))
                screenState.launcher = true;
        } else if (pressed && inEdgePanel(panels.launcher, panels.launcher.atTop, dragStart.x, dragStart.y) && withinPanelWidth(panels.launcher, x, y)) {
            // Dragging away from the edge it hangs from opens it
            const launcherDrag = panels.launcher.atTop ? dragY : -dragY;
            if (launcherDrag > Config.launcher.dragThreshold)
                screenState.launcher = true;
            else if (launcherDrag < -Config.launcher.dragThreshold)
                screenState.launcher = false;
        }

        // NOTE(fork): the dock comes up while the pointer is at the bottom edge below it; once it is up
        // its own hover keeps it there (see modules/dock/Wrapper.qml)
        panels.dock.edgeHovered = DockPrefs.enabled && !pressed && y >= height - Math.max(Config.border.minThickness, bar.insetBottom) - 2 && withinPanelWidth(panels.dock, x, y);

        // Show dashboard on hover
        const showDashboard = Config.dashboard.showOnHover && inEdgePanel(panels.dashboard, panels.dashboard.atTop, x, y);

        // Always update visibility based on hover if not in shortcut mode
        if (!dashboardShortcutActive) {
            root.setPanel("dashboard", showDashboard);
        } else if (showDashboard) {
            // If hovering over dashboard area while in shortcut mode, transition to hover control
            dashboardShortcutActive = false;
        }

        // Show/hide dashboard on drag (for touchscreen devices)
        if (pressed && inEdgePanel(panels.dashboard, panels.dashboard.atTop, dragStart.x, dragStart.y) && withinPanelWidth(panels.dashboard, x, y)) {
            const dashboardDrag = panels.dashboard.atTop ? dragY : -dragY;
            if (dashboardDrag > Config.dashboard.dragThreshold)
                root.setPanel("dashboard", true);
            else if (dashboardDrag < -Config.dashboard.dragThreshold)
                root.setPanel("dashboard", false);
        }

        // Show utilities on hover. Not while a full-height sidebar is covering the space they would open in
        const showUtilities = Config.utilities.showOnHover && inBottomPanel(panels.utilities, x, y, true) && !(Config.sidebar.fullHeight && screenState.sidebar);

        // Always update visibility based on hover if not in shortcut mode
        if (!utilitiesShortcutActive) {
            root.setPanel("utilities", showUtilities);
        } else if (showUtilities) {
            // If hovering over utilities area while in shortcut mode, transition to hover control
            utilitiesShortcutActive = false;
        }

        // A workspace window preview is opened by its icon and then hangs well inside the bar's area,
        // which the generic hit-test below does not know about. Keep it open while the pointer travels
        // from the icon into the panel, and close it once it has left both. Only while it is actually
        // open: currentName outlives the preview, and matching on the name alone left every later move
        // stuck in here, so nothing else on the bar could open a popout again
        const previewOpen = popouts.hasCurrent && popouts.currentName === "windowpreview";
        const trigger = previewOpen ? popouts.windowPreviewTrigger : null;
        const onPreview = previewOpen && ((trigger && trigger.contains(root.mapToItem(trigger, x, y))) || inPopout(x, y));
        if (previewOpen && !onPreview)
            popouts.hasCurrent = false;

        if (onPreview) {
            // Still on the icon or the preview: leave it be
        } else if (!previewOpen && root.inSafeTriangle(x, y)) {
            // On its way to the popout: hold it open, and keep holding as long as it is still
            // getting closer. Wandering about inside the triangle does not count
            const dist = root.popoutDistance(x, y);
            if (dist < root.popoutApexDist) {
                root.popoutApexDist = dist;
                root.popoutApexAt = Date.now();
            }
        } else if (bar.isOver(x, y, width, height)) {
            bar.checkPopout(bar.vertical ? y : x);
            // Not on its way anywhere, so this is where the next trip at the popout sets off from
            root.popoutApex = Qt.point(x, y);
            root.popoutApexAt = Date.now();
            root.popoutApexDist = root.popoutDistance(x, y);
        } else if ((!popouts.currentName.startsWith("traymenu") || ((popouts.current as StackView)?.depth ?? 0) <= 1) && !inPopout(x, y)) {
            popouts.hasCurrent = false;
            bar.closeTray();
        }

        root.popoutLast = Qt.point(x, y);
    }

    // Short dwell, so brushing past a corner doesn't open anything. Stopped again as soon as the
    // pointer leaves, which is what `armedAction` being reset to None stands for
    Timer {
        id: hotCornerTimer

        interval: 150
        onTriggered: {
            switch (root.armedAction) {
            case HotCornerAction.Overview:
                root.screenState.overview = true;
                break;
            case HotCornerAction.Sidebar:
                root.sidebarCornerActive = true;
                root.setPanel("sidebar", true);
                break;
            case HotCornerAction.Screenshot:
                ShellState.openScreenshot(false);
                break;
            case HotCornerAction.Ocr:
                Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/ocr.sh`]);
                break;
            case HotCornerAction.Lens:
                Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/lens.sh`, ...GlobalConfig.general.apps.browser]);
                break;
            case HotCornerAction.ColourPicker:
                Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/colourpicker.sh`]);
                break;
            case HotCornerAction.Qr: {
                const open = GlobalConfig.plugins.qrScan.action === QrScanAction.Open;
                Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/qrscan.sh`, ...(open ? ["open"] : [])]);
                break;
            }
            }
        }
    }

    // Open utilities while files are dragged over it, so they can be dropped on the phone share card.
    // NOTE(fork): and call the drop shelf out of the notch while they are dragged towards the top
    // middle of the screen, where letting go shelves them (see services/Shelf.qml)
    DropArea {
        id: fileDrop

        property point lastPosition

        function updateUtilities(x: real, y: real): void {
            if (!Config.utilities.enabled || !Config.utilities.cards.phoneShare)
                return;

            const showUtilities = root.inBottomPanel(root.panels.utilities, x, y, true) && !(Config.sidebar.fullHeight && root.screenState.sidebar);

            if (!root.utilitiesShortcutActive)
                root.setPanel("utilities", showUtilities);
            else if (showUtilities)
                root.utilitiesShortcutActive = false;
        }

        // Close enough to the notch to be headed for the shelf. Once it is out the zone widens, so
        // the drag can wander over to the bubble without the shelf going back in under it
        function nearNotch(x: real, y: real): bool {
            if (!Config.notch.enabled)
                return false;

            const notch = root.panels.notch;
            const near = notch.fileDragNear;
            const cx = bar.insetLeft + notch.hangX + notch.width / 2;
            const reach = near ? 420 : 240;
            const depth = bar.insetTop + (near ? notch.height + 90 : 70);
            return Math.abs(x - cx) <= reach && y <= depth;
        }

        function updateShelf(x: real, y: real): void {
            if (Shelf.draggingOut)
                return;

            if (fileDrop.nearNotch(x, y)) {
                shelfLeave.stop();
                root.panels.notch.fileDragNear = true;
            } else {
                root.panels.notch.fileDragNear = false;
            }
        }

        anchors.fill: parent
        enabled: !root.fullscreen
        keys: ["text/uri-list"]

        onEntered: drag => fileDrop.updateShelf(drag.x, drag.y)
        onPositionChanged: drag => {
            fileDrop.lastPosition = Qt.point(drag.x, drag.y);
            fileDrop.updateUtilities(drag.x, drag.y);
            fileDrop.updateShelf(drag.x, drag.y);
        }
        // Moving onto the card's own drop area also exits this one, so only close
        // when the drag was last seen outside utilities
        onExited: {
            fileDrop.updateUtilities(fileDrop.lastPosition.x, fileDrop.lastPosition.y);
            // Moving onto the shelf bubble's own drop area exits this one as well, so the shelf is
            // only let go of a moment later, by which time the bubble has the drag if it is going to
            shelfLeave.restart();
        }
        onDropped: drop => {
            const shelve = root.panels.notch.fileDragNear && !Shelf.draggingOut && drop.hasUrls;
            root.panels.notch.fileDragNear = false;
            if (!shelve)
                return;

            Shelf.add(drop.urls);
            // A copy, never a move: the file stays where it was, the shelf only points at it
            drop.accept(Qt.CopyAction);
        }

        Timer {
            id: shelfLeave

            interval: 150
            onTriggered: root.panels.notch.fileDragNear = false
        }
    }

    // Monitor individual visibility changes
    Connections {
        function onLauncherChanged() {
            // If launcher is hidden, clear shortcut flags for dashboard and OSD
            if (!root.screenState.launcher) {
                root.dashboardShortcutActive = false;
                root.osdShortcutActive = false;
                root.utilitiesShortcutActive = false;

                // Also hide dashboard and OSD if they're not being hovered
                const inDashboardArea = root.inEdgePanel(root.panels.dashboard, root.panels.dashboard.atTop, root.mouseX, root.mouseY);
                const inOsdArea = root.inSidePanel(root.panels.osdWrapper, root.panels.osdLeft, root.mouseX, root.mouseY);

                if (!inDashboardArea) {
                    root.setPanel("dashboard", false);
                }
                if (!inOsdArea) {
                    root.screenState.osd = false;
                    root.panels.osd.hovered = false;
                }
            }
        }

        function onDashboardChanged() {
            if (root.screenState.dashboard) {
                // Dashboard became visible, immediately check if this should be shortcut mode
                const inDashboardArea = root.inEdgePanel(root.panels.dashboard, root.panels.dashboard.atTop, root.mouseX, root.mouseY);
                if (!inDashboardArea) {
                    root.dashboardShortcutActive = true;
                }
            } else {
                // Dashboard hidden, clear shortcut flag
                root.dashboardShortcutActive = false;
            }
        }

        function onOsdChanged() {
            if (root.screenState.osd) {
                // OSD became visible, immediately check if this should be shortcut mode
                // If showOnHover is disabled, the OSD was opened by a non-hover trigger
                if (!Config.osd.showOnHover) {
                    root.osdShortcutActive = true;
                } else {
                    const inOsdArea = root.inSidePanel(root.panels.osdWrapper, root.panels.osdLeft, root.mouseX, root.mouseY);
                    if (!inOsdArea) {
                        root.osdShortcutActive = true;
                    }
                }
            } else {
                // OSD hidden, clear shortcut flag
                root.osdShortcutActive = false;
            }
        }

        function onSidebarChanged() {
            // Nothing left for the corner/hover trigger to retract once the sidebar is closed
            // some other way
            if (!root.screenState.sidebar) {
                root.sidebarCornerActive = false;
                root.sidebarHoverActive = false;
            }
            // Opened (or closed) afresh: not armed until the pointer is over it this time
            root.sidebarLeaveArmed = false;
        }

        function onUtilitiesChanged() {
            if (root.screenState.utilities) {
                // Utilities became visible, immediately check if this should be shortcut mode
                const inUtilitiesArea = root.inBottomPanel(root.panels.utilities, root.mouseX, root.mouseY, true);
                if (!root.Config.utilities.showOnHover || !inUtilitiesArea) {
                    root.utilitiesShortcutActive = true;
                }
            } else {
                // Utilities hidden, clear shortcut flag
                root.utilitiesShortcutActive = false;
            }
        }

        target: root.screenState
    }
}
