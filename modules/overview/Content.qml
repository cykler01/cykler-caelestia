pragma ComponentBehavior: Bound

import "geometry.js" as Geometry
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.utils

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property real reveal
    // 0 with the grid off the bottom of the screen, 1 once it has been pulled up into place
    required property real lift

    readonly property bool blurred: !!Hypr.options["decoration:blur:enabled"]
    readonly property var monitor: Hypr.monitorFor(screen)
    readonly property int activeWsId: monitor?.activeWorkspace?.id ?? 1

    // Ten tiles to a page, in a 2x5 grid
    readonly property int columns: 5
    readonly property int rows: 2
    readonly property int perPage: columns * rows

    // Workspaces that have a window on them, on any monitor
    readonly property var occupiedIds: {
        const ids = new Set();
        for (const t of Hypr.toplevels.values) {
            const id = t.workspace?.id ?? -1;
            if (id > 0 && !Hypr.isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags))
                ids.add(id);
        }
        return [...ids].sort((a, b) => a - b);
    }

    // How many windows the overview is showing in all, for the header line
    readonly property int windowCount: {
        let n = 0;
        for (const t of Hypr.toplevels.values)
            if ((t.workspace?.id ?? -1) > 0 && !Hypr.isToplevelIgnored(t, GlobalConfig.bar.workspaces.ignoredTags))
                n++;
        return n;
    }

    // Every workspace the overview can show, in order, split into pages of ten. By default
    // that is every workspace in groups of ten (matching the keybinds), out to the last group
    // that has a window or is focused plus one empty group so a fresh one can be reached.
    // With "only in use" it is just the workspaces with windows, the focused one and the
    // first free number, so none of the empty ones in between.
    readonly property var workspaceIds: {
        const per = root.perPage;
        if (GlobalConfig.overview.onlyInUse) {
            const ids = new Set(root.occupiedIds);
            if (root.activeWsId > 0)
                ids.add(root.activeWsId);
            let free = 1;
            while (ids.has(free))
                free++;
            ids.add(free);
            return [...ids].sort((a, b) => a - b);
        }

        const highest = Math.max(1, root.activeWsId, ...root.occupiedIds);
        const groups = Math.floor((highest - 1) / per) + 2;
        return Array.from({
            length: groups * per
        }, (_, i) => i + 1);
    }
    readonly property int pageCount: Math.max(1, Math.ceil(root.workspaceIds.length / root.perPage))
    property int page: 0
    // 1 / -1 as a new page slides in from the right / left, easing to 0 once it has arrived
    property real slide
    property int shownPage: 0
    // The workspace the keyboard has picked; the mouse moves it too
    property int selectedId: 1
    readonly property var pageIds: root.workspaceIds.slice(root.page * root.perPage, (root.page + 1) * root.perPage)

    // Tiles take the shape of this screen's usable area, so windows fill them instead of
    // being stretched into a shape the monitor doesn't have
    readonly property var usable: Geometry.usableRect(root.monitor?.lastIpcObject)
    readonly property real aspect: root.usable ? Math.max(1.3, Math.min(2.4, root.usable.width / root.usable.height)) : 16 / 9

    // Dragging a window between tiles. A press on a window is noted in `pending`; the drag
    // itself is tracked here rather than on the window, because turning the page (dragging out
    // to the side) destroys the tiles of the page it started on.
    property var pending: null
    property var dragClient: null
    // The workspace being dragged when it is a whole one, or -1
    property int dragWs: -1
    readonly property bool dragging: root.dragClient !== null || root.dragWs > 0
    // What the pointer carries is a workspace number instead of an app icon
    property bool ghostIsWorkspace
    property string ghostLabel
    // What the pointer carries: the app's icon, kept after the drop so it can shrink away
    property string ghostIcon
    property string ghostClass
    readonly property real ghostSize: 64
    // Where the drag was grabbed, in this item's coordinates. Everything the drag draws wells
    // out of that point rather than from wherever the pointer happened to be left last time
    property point ghostOrigin
    // 0 with the ghost still on the grab, 1 once it has caught up with the pointer
    property real emerge: 1
    property point dragPoint
    // The workspace a dropped window would land on, or -1
    property int dropWsId: -1
    // The tile for dropWsId, so a drop onto an occupied workspace can ask it which existing
    // window the pointer is nearest, to split in on that side the way a native click-drag would
    property var dropTile: null
    // The window under the pointer that a Shift-drop would trade places with
    property var swapClient: null
    // NOTE(fork): which side of which window a tiled window let go here would be put beside, the
    // way a Super-drag does in Hyprland ({ client, dir }, or null)
    property var insertTarget: null
    // Shift held during a window drag trades places with the window under the pointer instead
    property bool shiftHeld
    // Where in the card it was grabbed, from its top left corner
    property point grabOffset
    // NOTE(fork): a tiled window picked up is taken out of its workspace for the length of the drag,
    // so the windows left behind close up around the gap in the previews, the way they do when a
    // Super-drag lifts it. Here is where it came from and what it sat beside, to put it back as it
    // was if it is let go nowhere in particular: { address, wsId, beside, dir }
    property var stashed: null
    // Which side of the panel the pointer is out past while dragging, so the page can be turned
    readonly property int dragEdge: !root.dragging || root.pageCount < 2 ? 0 : root.dragPoint.x < panel.x ? -1 : root.dragPoint.x > panel.x + panel.width ? 1 : 0

    readonly property int gap: Tokens.spacing.large
    // The grid only ever takes a fraction of the screen, so the tiles stay a modest
    // size and there is plenty of room left around them
    readonly property real gridMaxWidth: root.width * 0.8
    readonly property real gridMaxHeight: root.height * 0.7
    // Each tile is as large as the grid allows. The window is unmapped between openings,
    // so guard the size against a zero width.
    readonly property real cardWidth: Math.max(1, Math.floor(Math.min((root.gridMaxWidth - root.gap * (root.columns - 1)) / root.columns, ((root.gridMaxHeight - root.gap * (root.rows - 1)) / root.rows) * root.aspect)))
    readonly property real cardHeight: Math.round(root.cardWidth / root.aspect)
    readonly property real gridWidth: root.cardWidth * root.columns + root.gap * (root.columns - 1)
    readonly property real gridHeight: root.cardHeight * root.rows + root.gap * (root.rows - 1)

    property point lastScene

    // NOTE(fork): the panel slides out of the left edge, the way the dashboard comes down out of
    // the top: it grows out from beside the bar (or the frame, where the bar is elsewhere) with its
    // content riding on its leading edge, and lets go of the edge to glide into the middle of the
    // screen as it finishes growing. Closing runs it backwards, into the edge again. lift's curve
    // overshoots its target either way; below 0 there is nothing left to draw
    readonly property real morph: Math.max(0, root.lift)
    // Two halves: out of the edge to its full width, a drawer pulled out with the workspaces riding
    // on its leading edge (cut off only where they go into the edge); then the whole panel lets go
    // and glides into the middle. Closing is the same backwards, so the panel is never off the
    // edge without all of it showing
    readonly property real slideOut: Math.min(1, root.morph / 0.5)
    readonly property real glide: {
        const t = Math.max(0, (root.morph - 0.5) / 0.5);
        return t < 1 ? t * t * (3 - 2 * t) : t;
    }
    readonly property real contentProg: Math.max(0, Math.min(1, (root.morph - 0.1) / 0.3))
    readonly property var barRef: ShellState.componentsFor(root.screen)?.bar
    // NOTE(fork): where the frame's inner edge is, beside the panel. Against the bar that is the
    // bar's width - except where its middle is hidden (an empty workspace with bar.hideMiddleOnDesktop),
    // where the frame there is only the border, and joined to the bar the panel left a strip of
    // wallpaper between them
    // The gap is measured from where the bar's spacers start, but the frame curves open a little
    // before that (its rounding), so a panel reaching that far is still beside the gap
    readonly property real gapSlack: Math.max(Config.border.rounding, Tokens.rounding.extraLarge) + Config.border.thickness
    readonly property bool besideBarGap: !!root.barRef?.middleHidden && panel.y >= root.barRef.middleStart - root.gapSlack && panel.y + panel.height <= root.barRef.middleEnd + root.gapSlack
    readonly property real edgeX: !root.barRef?.onLeft ? Config.border.thickness : root.besideBarGap ? root.barRef.borderThickness : root.barRef.contentThickness

    function close(): void {
        root.screenState.overview = false;
    }

    // Selects the workspace at this position in the whole list (clamped to it) and turns to its page
    function select(index: int): void {
        const ids = root.workspaceIds;
        if (ids.length === 0)
            return;

        const i = Math.max(0, Math.min(ids.length - 1, index));
        root.selectedId = ids[i];
        root.page = Math.floor(i / root.perPage);
    }

    function selectedIndex(): int {
        return Math.max(0, root.workspaceIds.indexOf(root.selectedId));
    }

    // Moving off the edge of a page carries on into the next or previous one
    function moveSelection(dx: int, dy: int): void {
        root.select(root.selectedIndex() + dx + dy * root.columns);
    }

    // Changes page, keeping the same position on it where there is one
    function setPage(target: int): void {
        const page = Math.max(0, Math.min(root.pageCount - 1, target));
        root.select(page * root.perPage + root.selectedIndex() % root.perPage);
    }

    function resetSelection(): void {
        root.select(Math.max(0, root.workspaceIds.indexOf(root.activeWsId)));
    }

    function jumpTo(id: int): void {
        Hypr.focusWorkspace(id);
        root.close();
    }

    // Takes a tiled window out of its workspace, noting the window it shares the longest edge with
    // and which side of it it is on, so it can go back into the same place
    function liftWindow(client: var, wsId: int): void {
        const me = client?.lastIpcObject;
        if (!me?.at || !me?.size)
            return;
        const mine = [me.at[0], me.at[1], me.at[0] + me.size[0], me.at[1] + me.size[1]];
        let best = null;
        for (const t of Hypr.toplevels.values) {
            const o = t.lastIpcObject;
            if (t === client || t.workspace?.id !== wsId || o?.floating || !o?.at || !o?.size)
                continue;
            const r = [o.at[0], o.at[1], o.at[0] + o.size[0], o.at[1] + o.size[1]];
            const near = (a, b) => Math.abs(a - b) < 40;
            const overlapX = Math.min(mine[2], r[2]) - Math.max(mine[0], r[0]);
            const overlapY = Math.min(mine[3], r[3]) - Math.max(mine[1], r[1]);
            // Which side of that window this one sits on
            let dir = "";
            let overlap = 0;
            if (near(mine[2], r[0]) && overlapY > 0) {
                dir = "l";
                overlap = overlapY;
            } else if (near(mine[0], r[2]) && overlapY > 0) {
                dir = "r";
                overlap = overlapY;
            } else if (near(mine[3], r[1]) && overlapX > 0) {
                dir = "u";
                overlap = overlapX;
            } else if (near(mine[1], r[3]) && overlapX > 0) {
                dir = "d";
                overlap = overlapX;
            }
            if (dir && (!best || overlap > best.overlap))
                best = {
                    beside: t.address,
                    dir,
                    overlap
                };
        }
        root.stashed = {
            address: client.address,
            wsId,
            beside: best?.beside ?? "",
            dir: best?.dir ?? ""
        };
        Hypr.stashWindow(client.address);
        root.refreshSoon();
    }

    // NOTE(fork): the other window of a workspace that holds just two tiled windows side by side (or
    // one above the other), when a drop beside `beside` on side `dir` goes in between the two of
    // them; null otherwise. Two in a row made three is what gets evened out (see Hypr.moveWindowBetween)
    function pairPartner(wsId: int, beside: var, dir: string): var {
        const tiled = Hypr.toplevels.values.filter(t => t.workspace?.id === wsId && t !== root.dragClient && !t.lastIpcObject?.floating && t.lastIpcObject?.at && t.lastIpcObject?.size);
        if (tiled.length !== 2 || !beside || !tiled.includes(beside))
            return null;
        const other = tiled.find(t => t !== beside);
        const a = beside.lastIpcObject;
        const b = other.lastIpcObject;
        const near = (p, q) => Math.abs(p - q) < 40;
        const sameRow = near(a.at[1], b.at[1]) && near(a.size[1], b.size[1]);
        const sameColumn = near(a.at[0], b.at[0]) && near(a.size[0], b.size[0]);
        // The side of `beside` the window goes on has to face the other one
        if (dir === "l" && sameRow && b.at[0] < a.at[0])
            return other;
        if (dir === "r" && sameRow && b.at[0] > a.at[0])
            return other;
        if (dir === "u" && sameColumn && b.at[1] < a.at[1])
            return other;
        if (dir === "d" && sameColumn && b.at[1] > a.at[1])
            return other;
        return null;
    }

    // Puts a lifted window back where it came from
    function returnWindow(): void {
        const st = root.stashed;
        root.stashed = null;
        if (!st)
            return;
        if (st.dir && st.beside)
            Hypr.moveWindowToWorkspaceSplit(st.address, st.wsId, st.dir, st.beside);
        else
            Hypr.moveWindowToWorkspace(st.address, st.wsId);
        root.refreshSoon();
    }

    function beginDrag(sceneX: real, sceneY: real): void {
        const p = root.pending;
        if (!p)
            return;

        // Only if this press really was on that window, not a stale note from an earlier one
        const press = dragger.centroid.pressPosition;
        if (Math.abs(press.x - p.pressX) > 2 || Math.abs(press.y - p.pressY) > 2)
            return;

        // Both before the drag is live, so the ghost is never drawn at a stale point first.
        // The press is already past the handler's drag threshold by a few pixels, so the ghost
        // has next to nowhere to travel and lands under the pointer straight away
        root.emerge = 0;
        root.ghostOrigin = Qt.point(p.pressX, p.pressY);

        root.ghostIsWorkspace = p.kind === "workspace";
        root.ghostLabel = p.label ?? "";
        root.ghostIcon = p.icon ?? "";
        root.ghostClass = p.windowClass ?? "";
        root.grabOffset = Qt.point(p.grabX ?? 0, p.grabY ?? 0);
        if (root.ghostIsWorkspace)
            root.dragWs = p.wsId;
        else
            root.dragClient = p.client;
        if (!root.ghostIsWorkspace && !p.client?.lastIpcObject?.floating)
            root.liftWindow(p.client, p.wsId);
        root.updateDrag(sceneX, sceneY);
        emergeAnim.restart();
        waveAnim.restart();
    }

    function updateDrag(sceneX: real, sceneY: real): void {
        root.lastScene = Qt.point(sceneX, sceneY);
        if (!root.dragging)
            return;

        root.dragPoint = root.mapFromItem(null, sceneX, sceneY);

        let target = -1;
        let targetTile = null;
        let swap = null;
        let insert = null;
        for (let i = 0; i < tiles.count; ++i) {
            const tile = tiles.itemAt(i);
            if (tile && tile.contains(tile.mapFromItem(root, root.dragPoint.x, root.dragPoint.y))) {
                target = tile.wsId;
                targetTile = tile;
                // NOTE(fork): as a Super-drag in Hyprland does it. Over another window, a tiled
                // window is put beside it on the side the pointer is nearest, and with Shift held
                // trades places with it instead. A floating one goes wherever it is let go, so
                // there is nothing to work out for it here
                if (!root.ghostIsWorkspace && !root.dragClient?.lastIpcObject?.floating) {
                    const under = tile.windowAt(root, root.dragPoint.x, root.dragPoint.y);
                    if (root.shiftHeld) {
                        if (under && under !== root.dragClient)
                            swap = under;
                    } else {
                        // Over a window, or in the gap between two
                        insert = tile.splitTargetAt(root, root.dragPoint.x, root.dragPoint.y);
                    }
                }
                break;
            }
        }
        root.dropWsId = target;
        root.dropTile = targetTile;
        root.swapClient = swap;
        root.insertTarget = insert;
    }

    // Hyprland says nothing when a layout changes under a swap, so the previews are asked to
    // catch up once the windows have settled
    function refreshSoon(): void {
        Hyprland.refreshToplevels();
        Hyprland.refreshWorkspaces();
        refreshTimer.restart();
    }

    // Trades the whole contents of two workspaces
    function swapWorkspaces(a: int, b: int): void {
        for (const t of Hypr.toplevels.values) {
            const id = t.workspace?.id ?? -1;
            if (id === a)
                Hypr.moveWindowToWorkspace(t.address, b);
            else if (id === b)
                Hypr.moveWindowToWorkspace(t.address, a);
        }
    }

    // Letting go of a window works the way a Super-drag does: a floating one lands where it was let
    // go, a tiled one is put beside the window it was let go over (or into another workspace),
    // and with Shift held it trades places with that window instead. A whole workspace over
    // another trades their contents, and anywhere else nothing happens
    function endDrag(): void {
        const p = root.pending;
        if (root.dragging && p) {
            if (root.ghostIsWorkspace) {
                if (root.dropWsId > 0 && root.dropWsId !== root.dragWs) {
                    root.swapWorkspaces(root.dragWs, root.dropWsId);
                    root.refreshSoon();
                }
            } else if (root.swapClient !== null) {
                // Back in its own place first, so the swap has somewhere to send the other one
                root.returnWindow();
                Hypr.swapWindows(root.dragClient.address, root.swapClient.address);
                root.refreshSoon();
            } else if (root.dragClient?.lastIpcObject?.floating && root.dropTile && root.dropWsId > 0) {
                // NOTE(fork): a floating window lands where it was let go, in its own workspace or
                // another, the way a Super-drag puts it down: the preview's top left corner,
                // turned into the screen's coordinates and kept on screen
                const ipc = root.dragClient.lastIpcObject;
                const corner = root.dropTile.layoutPoint(root, root.dragPoint.x - root.grabOffset.x, root.dragPoint.y - root.grabOffset.y);
                const area = root.dropTile.usable;
                let x = corner.x;
                let y = corner.y;
                if (area) {
                    x = Math.max(area.x, Math.min(x, area.x + area.width - ipc.size[0]));
                    y = Math.max(area.y, Math.min(y, area.y + area.height - ipc.size[1]));
                }
                if (root.dropWsId !== p.wsId)
                    Hypr.moveWindowToWorkspace(root.dragClient.address, root.dropWsId);
                Hypr.moveWindowTo(root.dragClient.address, Math.round(x), Math.round(y));
                root.refreshSoon();
            } else if (root.insertTarget?.edge && root.dropWsId > 0) {
                // Down a whole side of the workspace, the windows already there kept as they are
                root.stashed = null;
                const windows = Hypr.toplevels.values.filter(t => t.workspace?.id === root.dropWsId && t !== root.dragClient && !t.lastIpcObject?.floating && t.lastIpcObject?.at && t.lastIpcObject?.size).map(t => ({
                            address: t.address,
                            x: t.lastIpcObject.at[0],
                            y: t.lastIpcObject.at[1],
                            w: t.lastIpcObject.size[0],
                            h: t.lastIpcObject.size[1]
                        }));
                Hypr.moveWindowToEdge(root.dragClient.address, root.dropWsId, root.insertTarget.dir, windows);
                root.refreshSoon();
            } else if (root.insertTarget !== null && root.dropWsId > 0) {
                // A tiled window put beside the one it was let go over, on that side. Within its
                // own workspace it is taken out first, so it has somewhere to be put back in from
                root.stashed = null;
                const outer = root.pairPartner(root.dropWsId, root.insertTarget.client, root.insertTarget.dir);
                if (outer) {
                    // splitratio is the first of the two's share, doubled (1 is half each). The pair
                    // splits between the outer window and the one being split, which the new window
                    // then shares evenly - so the outer one wants a third: 2/3 when it comes first
                    // (left or top), 4/3 when it is second
                    const dir = root.insertTarget.dir;
                    const across = dir === "l" || dir === "r";
                    const o = outer.lastIpcObject.size[across ? 0 : 1];
                    const b = root.insertTarget.client.lastIpcObject.size[across ? 0 : 1];
                    const share = o / Math.max(1, o + b);
                    const outerFirst = dir === "l" || dir === "u";
                    const now = outerFirst ? 2 * share : 2 * (1 - share);
                    const want = outerFirst ? 2 / 3 : 4 / 3;
                    Hypr.moveWindowBetween(root.dragClient.address, root.dropWsId, dir, root.insertTarget.client.address, outer.address, want - now);
                }
                else
                    Hypr.moveWindowToWorkspaceSplit(root.dragClient.address, root.dropWsId, root.insertTarget.dir, root.insertTarget.client?.address ?? "");
                root.refreshSoon();
            } else if (root.dropWsId > 0 && root.dropWsId !== p.wsId) {
                // Onto a workspace but not over any window: an empty one just takes it, an
                // occupied one splits it in beside the window it was nearest
                const occupied = (Hypr.workspaces.values.find(w => w.id === root.dropWsId)?.lastIpcObject?.windows ?? 0) > 0;
                const target = occupied ? root.dropTile?.splitTargetAt(root, root.dragPoint.x, root.dragPoint.y) : null;
                const dir = target?.dir || (occupied && root.dropTile ? (root.dragPoint.x - root.dropTile.mapToItem(root, 0, 0).x < root.dropTile.width / 2 ? "l" : "r") : "");
                root.stashed = null;
                if (dir)
                    Hypr.moveWindowToWorkspaceSplit(root.dragClient.address, root.dropWsId, dir, target?.client?.address ?? "");
                else
                    Hypr.moveWindowToWorkspace(root.dragClient.address, root.dropWsId);
                root.refreshSoon();
            }
        }

        // Let go nowhere that takes it: back where it was
        root.returnWindow();

        root.dragClient = null;
        root.dragWs = -1;
        root.dropWsId = -1;
        root.dropTile = null;
        root.swapClient = null;
        root.insertTarget = null;
        root.pending = null;
    }

    focus: true

    Component.onCompleted: root.resetSelection()

    // The list changes as windows come and go; keep the selection on its workspace, or fall
    // back to the focused one if that workspace is no longer listed
    onWorkspaceIdsChanged: {
        const i = root.workspaceIds.indexOf(root.selectedId);
        if (i >= 0)
            root.select(i);
        else
            root.resetSelection();
    }

    // The tiles swap at once, so the new page slides in over the old one's place. Only while
    // the overview is up: it snaps to the focused workspace's page as it opens.
    onPageChanged: {
        if (root.screenState.overview && root.reveal > 0.5 && root.page !== root.shownPage) {
            root.slide = root.page > root.shownPage ? 1 : -1;
            slideAnim.restart();
        }
        root.shownPage = root.page;
    }

    onRevealChanged: {
        if (root.reveal > 0)
            root.forceActiveFocus();
    }

    Keys.onEscapePressed: root.close()

    // Shift pressed or let go while the pointer is still: the drop it would make changes with it
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Shift) {
            root.shiftHeld = false;
            root.updateDrag(root.lastScene.x, root.lastScene.y);
        }
    }

    Keys.onPressed: event => {
        event.accepted = true;

        if (event.key === Qt.Key_Shift) {
            root.shiftHeld = true;
            root.updateDrag(root.lastScene.x, root.lastScene.y);
            return;
        }

        switch (event.key) {
        case Qt.Key_Left:
            root.moveSelection(-1, 0);
            return;
        case Qt.Key_Right:
            root.moveSelection(1, 0);
            return;
        case Qt.Key_Up:
            root.moveSelection(0, -1);
            return;
        case Qt.Key_Down:
            root.moveSelection(0, 1);
            return;
        case Qt.Key_Home:
            root.select(root.page * root.perPage);
            return;
        case Qt.Key_End:
            root.select((root.page + 1) * root.perPage - 1);
            return;
        case Qt.Key_PageUp:
            root.setPage(root.page - 1);
            return;
        case Qt.Key_PageDown:
            root.setPage(root.page + 1);
            return;
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            root.jumpTo(root.selectedId);
            return;
        }

        // 1-9 jump to that tile on this page, 0 is the tenth
        let position = -1;
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9)
            position = event.key - Qt.Key_0;
        else if (event.key === Qt.Key_0)
            position = 10;

        const id = position > 0 ? root.pageIds[position - 1] : undefined;
        if (id !== undefined)
            root.jumpTo(id);
        else
            event.accepted = false;
    }

    // While it is up the previews are kept current, since a layout change (a swap, a resize
    // from elsewhere) sends no event of its own. Both calls matter: toplevels carries each
    // window's own geometry (what WindowCard draws), workspaces is what settles it after a
    // move/split changes how many windows share the layout - either on its own can leave a
    // preview showing a window's old, pre-change size
    Timer {
        // Quicker while a window is carried, so the workspace it left closes up promptly
        interval: root.dragging ? 150 : 500
        repeat: true
        triggeredOnStart: true
        running: root.screenState.overview
        onTriggered: {
            Hyprland.refreshToplevels();
            Hyprland.refreshWorkspaces();
            Hypr.noteDrawnSizes();
        }
    }

    Timer {
        id: refreshTimer

        interval: 350
        onTriggered: {
            Hyprland.refreshToplevels();
            Hyprland.refreshWorkspaces();
        }
    }

    Anim {
        id: slideAnim

        target: root
        property: "slide"
        to: 0
        type: Anim.DefaultSpatial
    }

    Connections {
        function onOverviewChanged(): void {
            root.returnWindow();
            root.dragClient = null;
            root.dragWs = -1;
            root.dropWsId = -1;
            root.dropTile = null;
            root.swapClient = null;
            root.pending = null;
            if (root.screenState.overview) {
                root.resetSelection();
                root.forceActiveFocus();
            }
        }

        function onOverviewPageRequested(delta: int): void {
            root.setPage(root.page + delta);
        }

        target: root.screenState
    }

    DragHandler {
        id: dragger

        target: null
        onActiveChanged: {
            if (active)
                root.beginDrag(centroid.scenePosition.x, centroid.scenePosition.y);
            else
                root.endDrag();
        }
        onCentroidChanged: {
            root.shiftHeld = (centroid.modifiers & Qt.ShiftModifier) !== 0;
            root.updateDrag(centroid.scenePosition.x, centroid.scenePosition.y);
        }
    }

    // A touchpad does not always close a gesture with an event of its own, so a pause is what
    // tells the next drag from the tail of the last one (see the pager at the end of this file)
    Timer {
        id: gesturePause

        interval: 220
        onTriggered: pager.reset()
    }

    // Holding a dragged window out past the side of the panel turns the page
    Timer {
        interval: 700
        repeat: true
        running: root.dragEdge !== 0
        onTriggered: root.setPage(root.page + root.dragEdge)
    }

    StyledRect {
        anchors.fill: parent
        // A light tint when the compositor blurs what is behind it (see Overview.qml), and a
        // darker one where blur is switched off (battery saving, game mode) so it still stands out
        color: Qt.alpha(Colours.palette.m3scrim, root.blurred ? 0.18 : 0.55)
        opacity: root.reveal

        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    Item {
        id: stage

        width: parent.width
        height: parent.height

        Elevation {
            anchors.fill: panel
            radius: panel.radius
            level: 3
            opacity: Math.min(1, root.morph * 3)
        }

        StyledRect {
            id: panel

            readonly property real fullWidth: root.gridWidth + Tokens.padding.extraLarge * 2
            readonly property real fullHeight: content.implicitHeight + Tokens.padding.extraLarge * 2

            readonly property real restX: (stage.width - fullWidth) / 2
            readonly property real fromEdge: Math.max(0, x - root.edgeX)

            x: root.edgeX + (restX - root.edgeX) * root.glide
            y: (stage.height - height) / 2
            width: fullWidth * root.slideOut
            height: fullHeight
            // Square where it meets the edge, rounding off as it leaves it
            radius: Math.min(Tokens.rounding.extraLarge, width / 2)
            topLeftRadius: Math.min(radius, fromEdge * 3)
            bottomLeftRadius: Math.min(radius, fromEdge * 3)
            // The shell's own surface, the colour of the frame it comes out of
            color: Colours.tPalette.m3surface
            visible: width > 0.5
            clip: true

            // NOTE(fork): a tonal surface lifted by its shadow alone, the way the shell's other
            // panels are - no outline, and no sheen across the top

            // Keeps clicks that land between the tiles from closing the overview
            MouseArea {
                anchors.fill: parent
            }

            Column {
                id: content

                anchors.right: parent.right
                anchors.rightMargin: Tokens.padding.extraLarge
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.large
                opacity: root.contentProg
                scale: 0.94 + 0.06 * root.contentProg

                // A slim line above the grid saying what the panel is and how much is open, so it
                // reads as a surface of its own rather than a bare grid floating on the scrim
                Item {
                    width: root.gridWidth
                    implicitHeight: Math.max(heading.implicitHeight, summary.implicitHeight)

                    Row {
                        id: heading

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.spacing.small

                        // The icon in a filled container, as the shell's other panels head themselves
                        StyledRect {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: implicitHeight
                            implicitHeight: headingIcon.implicitHeight + Tokens.padding.small * 2
                            radius: Tokens.rounding.full
                            color: Colours.palette.m3primaryContainer

                            MaterialIcon {
                                id: headingIcon

                                anchors.centerIn: parent
                                text: "grid_view"
                                color: Colours.palette.m3onPrimaryContainer
                                fontStyle: Tokens.font.icon.small
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Tr.tr("Workspaces")
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.label.builders.large.letterSpacing(1.2).weight(Font.DemiBold).build()
                        }
                    }

                    StyledText {
                        id: summary

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        animate: true
                        text: Tr.trN("%n window open", "%n windows open", root.windowCount)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }
                }

                // Fixed to the size of a full page, so the panel doesn't change size on a short last page
                Item {
                    width: root.gridWidth
                    height: root.gridHeight
                    opacity: 1 - Math.abs(root.slide) * 0.8
                    transform: Translate {
                        x: root.slide * root.gridWidth * 0.12
                    }

                    Grid {
                        // Centred, so a short page (only in use, or the last one) isn't pushed into a corner
                        anchors.centerIn: parent
                        columns: root.columns
                        rowSpacing: root.gap
                        columnSpacing: root.gap

                        Repeater {
                            id: tiles

                            model: ScriptModel {
                                values: root.pageIds
                            }

                            WorkspaceCard {
                                id: tile

                                required property int modelData
                                required property int index

                                wsId: modelData
                                active: root.activeWsId === modelData
                                selected: root.selectedId === modelData
                                dropTarget: root.dragging && root.dropWsId === modelData && root.swapClient === null && root.pending?.wsId !== modelData
                                draggedClient: root.dragClient
                                lifted: root.dragWs === modelData
                                swapClient: root.swapClient
                                insertTarget: root.dragging && root.dropTile === tile ? root.insertTarget : null
                                order: index
                                cardWidth: root.cardWidth
                                cardHeight: root.cardHeight
                                fallbackUsable: root.usable
                                screenState: root.screenState
                                onPointerMoved: root.selectedId = modelData
                                onWindowGrabbed: (card, gx, gy) => {
                                    const at = card.mapToItem(root, gx, gy);
                                    root.pending = {
                                        kind: "window",
                                        client: card.client,
                                        wsId: modelData,
                                        icon: card.appIcon,
                                        windowClass: card.ipc?.class ?? "",
                                        pressX: at.x,
                                        pressY: at.y,
                                        grabX: gx,
                                        grabY: gy,
                                        cardW: card.width,
                                        cardH: card.height
                                    };
                                }
                                onTileGrabbed: (gx, gy) => {
                                    // Only a workspace with something on it is worth carrying
                                    if (!tile.occupied)
                                        return;
                                    const at = tile.mapToItem(root, gx, gy);
                                    root.pending = {
                                        kind: "workspace",
                                        wsId: modelData,
                                        label: tile.wsLabel,
                                        pressX: at.x,
                                        pressY: at.y
                                    };
                                }
                            }
                        }
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Tokens.spacing.small
                    visible: root.pageCount > 1

                    Repeater {
                        model: root.pageCount

                        StyledRect {
                            id: dot

                            required property int index
                            readonly property bool current: index === root.page

                            implicitWidth: dot.current ? Tokens.padding.large : Tokens.padding.small
                            implicitHeight: Tokens.padding.small
                            radius: Tokens.rounding.full
                            color: dot.current ? Colours.palette.m3primary : Colours.palette.m3outlineVariant

                            Behavior on implicitWidth {
                                Anim {
                                    type: Anim.FastSpatial
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -Tokens.padding.extraSmall
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.setPage(dot.index)
                            }
                        }
                    }
                }
            }
        }

        Repeater {
            model: root.pageCount > 1 ? [-1, 1] : []

            // The same round arrow button the nexus uses for going back a page, instead of a
            // bordered circle of its own. Held out past a side while dragging, it fills with
            // the primary colour to show that the page is about to turn.
            IconButton {
                id: arrow

                required property int modelData
                readonly property bool available: root.page + modelData >= 0 && root.page + modelData < root.pageCount
                readonly property bool turning: root.dragEdge === modelData

                anchors.verticalCenter: panel.verticalCenter
                x: modelData < 0 ? panel.x - width - Tokens.padding.large : panel.x + panel.width + Tokens.padding.large
                type: IconButton.Tonal
                isRound: true
                icon: modelData < 0 ? "chevron_left" : "chevron_right"
                font: Tokens.font.icon.large
                inactiveColour: arrow.turning ? Colours.palette.m3primary : Colours.tPalette.m3surfaceContainerHigh
                inactiveOnColour: arrow.turning ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                disabled: !arrow.available
                // NOTE(fork): gone rather than greyed out at the first or last page, where there is
                // nowhere for it to go
                opacity: (arrow.available ? 1 : 0) * root.contentProg
                visible: opacity > 0
                onClicked: root.setPage(root.page + arrow.modelData)

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }
    }

    // Carries the ghost out from the grab to the pointer
    Anim {
        id: emergeAnim

        target: root
        property: "emerge"
        from: 0
        to: 1
        type: Anim.DefaultSpatial
    }

    // A ring that wells out from under the pointer as the drag begins, so the lift starts
    // where the hand is instead of a disc simply turning up there
    StyledRect {
        id: wave

        x: root.ghostOrigin.x - width / 2
        y: root.ghostOrigin.y - height / 2
        implicitWidth: root.ghostSize
        implicitHeight: root.ghostSize
        radius: Tokens.rounding.full
        border.width: 2
        border.color: Colours.palette.m3primary
        visible: opacity > 0
        opacity: 0
        scale: 0.35

        ParallelAnimation {
            id: waveAnim

            Anim {
                target: wave
                property: "scale"
                from: 0.35
                to: 2.2
                type: Anim.DefaultSpatial
            }

            SequentialAnimation {
                Anim {
                    target: wave
                    property: "opacity"
                    from: 0
                    to: 0.55
                    type: Anim.FastEffects
                }

                Anim {
                    target: wave
                    property: "opacity"
                    to: 0
                    type: Anim.SlowEffects
                }
            }
        }
    }

    // The app being dragged, as its icon in a disc under the pointer. It wells up out of the
    // grab as the drag starts and shrinks away when it ends.
    StyledRect {
        id: ghost

        // NOTE(fork): a window is carried as its icon too: a preview the size of its card covered
        // up the very tiles it was being dropped on
        readonly property bool shown: root.dragging

        x: root.ghostOrigin.x + (root.dragPoint.x - root.ghostOrigin.x) * root.emerge - width / 2
        y: root.ghostOrigin.y + (root.dragPoint.y - root.ghostOrigin.y) * root.emerge - height / 2
        width: root.ghostSize
        height: root.ghostSize
        radius: Tokens.rounding.full
        // Over somewhere it can go, it fills with the primary colour rather than gaining an outline
        color: root.dropWsId > 0 || root.swapClient !== null ? Colours.palette.m3primaryContainer : Colours.palette.m3secondaryContainer
        visible: opacity > 0
        opacity: ghost.shown ? 0.95 : 0
        scale: ghost.shown ? (root.dropWsId > 0 || root.swapClient !== null ? 1.1 : 1) : 0.5

        // Carried under the pointer like the current wallpaper in the launcher is
        Elevation {
            z: -1
            anchors.fill: parent
            radius: parent.radius
            level: 4
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        StyledText {
            anchors.centerIn: parent
            visible: root.ghostIsWorkspace
            text: root.ghostLabel
            color: Colours.palette.m3onSecondaryContainer
            font: Tokens.font.title.large
        }

        IconImage {
            anchors.centerIn: parent
            visible: !root.ghostIsWorkspace && root.ghostIcon !== ""
            asynchronous: true
            implicitSize: root.ghostSize * 0.65
            source: root.ghostIcon
        }

        MaterialIcon {
            anchors.centerIn: parent
            visible: !root.ghostIsWorkspace && root.ghostIcon === ""
            text: Icons.getAppCategoryIcon(root.ghostClass, "window")
            color: Colours.palette.m3onSecondaryContainer
            fontStyle: Tokens.font.icon.size(root.ghostSize * 0.5).build()
        }
    }

    // Turns the page from anywhere over the overview, on a touchpad as well as by wheel. A two
    // finger drag on a touchpad is delivered as scroll events rather than as pointer movement:
    // sideways for a drag across the pages, up or down for one along them, and each axis has to
    // be read on its own. The distance is added up along whichever axis the gesture settled on
    // until it is worth a page, and as one continuous drag arrives as many events, a gesture
    // gets a single page, the way PageUp/PageDown give one each.
    //
    // An area rather than a handler on the root item: every tile and the panel itself have areas
    // of their own over all of it, and a wheel handler underneath them is never handed the
    // scroll at all. This one sits above the lot and takes no press, so clicks, drags and hovers
    // carry on through to what is under it.
    MouseArea {
        id: pager

        // How far the gesture has carried along the axis it settled on, in the same units the
        // wheel reports (120 to a notch)
        property real travelled
        // The axis being followed: 0 until one of them is clearly the one going somewhere
        property int axis: 0
        // A touchpad swipe has already turned a page, so what is left of it is the tail end
        property bool spent: false

        function reset(): void {
            pager.travelled = 0;
            pager.axis = 0;
            pager.spent = false;
        }

        anchors.fill: parent
        acceptedButtons: Qt.NoButton

        onWheel: event => {
            // A touchpad reports continuous pixel deltas where a wheel reports angle ones; only
            // the former is the two finger drag, so only it is held to one page
            const continuous = event.pixelDelta.x !== 0 || event.pixelDelta.y !== 0;
            const dx = continuous ? event.pixelDelta.x : event.angleDelta.x;
            const dy = continuous ? event.pixelDelta.y : event.angleDelta.y;

            // Nothing either way is the gesture ending, so the next drag starts from here
            if (dx === 0 && dy === 0) {
                pager.reset();
                return;
            }

            // Picked once, by whichever axis is pulling the harder, so a hand that wanders off
            // its line does not have the drag counted on both
            if (pager.axis === 0) {
                if (Math.abs(dx) + Math.abs(dy) < 8)
                    return;
                pager.axis = Math.abs(dx) > Math.abs(dy) ? 1 : 2;
            }

            if (pager.spent)
                return;

            // Dragging left or up carries the grid on to the next page, the way pulling it
            // across would, and back to the right or down returns to the one before
            pager.travelled += pager.axis === 1 ? -dx : dy;

            if (Math.abs(pager.travelled) >= 120) {
                root.setPage(root.page + (pager.travelled > 0 ? 1 : -1));
                pager.travelled = 0;
                pager.spent = continuous;
            }
            gesturePause.restart();
        }
    }
}
