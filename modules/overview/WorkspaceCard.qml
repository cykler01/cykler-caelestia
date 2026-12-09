pragma ComponentBehavior: Bound

import "geometry.js" as Geometry
import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services

// A scaled-down picture of one workspace: every window on it is drawn at the position
// and size Hyprland reports, scaled down from its monitor into this tile. Clicking a
// window focuses it, clicking anywhere else on the tile focuses the workspace.
ClippingRectangle {
    id: root

    required property int wsId
    required property bool active
    required property int cardWidth
    required property int cardHeight
    required property ScreenState screenState
    // The usable area of the monitor the overview is on, to fall back on for a workspace
    // Hyprland has not made yet. Dropping a window on an empty tile is what makes that
    // workspace, so for a moment it has no monitor of its own to scale the window into
    required property var fallbackUsable
    // Outlined as the keyboard's current choice, apart from the focused workspace
    property bool selected
    // A window is being dragged over this tile and would land here if let go
    property bool dropTarget
    // The window being dragged, if any, so its preview here can be dimmed
    property var draggedClient: null
    // The window a dragged one would trade places with, if it is on this tile
    property var swapClient: null
    // The whole workspace is being dragged from here
    property bool lifted
    // Position on the page, so the tiles can come in one after another
    property int order
    // How far below its place the tile starts as it comes in. The Grid positions the tiles, so
    // this is a transform rather than a y of its own: moving y would fight the layout
    property real enterOffset

    signal pointerMoved
    // Pressed on the tile itself rather than on a window, so the whole workspace can be dragged
    signal tileGrabbed(real grabX, real grabY)
    signal windowGrabbed(var card, real grabX, real grabY)

    // NOTE(fork): the point in Hyprland's layout coordinates (what a window's `at` is given in)
    // under a point given in the coordinates of `item`: the inverse of how WindowCard places a window
    function layoutPoint(item: Item, x: real, y: real): point {
        const local = windowLayer.mapFromItem(item, x, y);
        return Qt.point((root.usable?.x ?? 0) + (local.x - root.offsetX) / Math.max(0.0001, root.fit), (root.usable?.y ?? 0) + (local.y - root.offsetY) / Math.max(0.0001, root.fit));
    }

    // The window under a point given in the coordinates of `item`, or null
    function windowAt(item: Item, x: real, y: real): var {
        for (let i = 0; i < windowCards.count; ++i) {
            const card = windowCards.itemAt(i);
            if (card && card.contains(card.mapFromItem(item, x, y)))
                return card.client;
        }
        return null;
    }

    // NOTE(fork): which side of which window a window dragged here would be put beside, shown on
    // that window's card ({ client, dir } from splitTargetAt, or null)
    property var insertTarget: null

    // The window under a point and which of its edges the point is nearest, so a window dropped
    // into this tile from elsewhere can split in right where it was dropped near, the same way
    // Hyprland's own click-drag preview picks a side - rather than always landing on a fixed one.
    // Hands back the window too: preselect splits relative to whichever window is focused at
    // the time, not whatever the pointer happens to be over, so the caller needs to focus this
    // one specifically first rather than just the workspace
    //
    // NOTE(fork): not simply the nearest edge, which made a drop near any edge a split there. Over
    // the middle of a window it splits along that window's longer side, the way Hyprland itself
    // does: beside a wide one, above or below a tall one. A band along an edge that faces another
    // window - or the gap between the two - puts it in between them, and says so (`between`), so
    // the workspace can show the slot it would go into rather than half a window. Along an outside
    // edge, the split against the window's shape takes aiming for: a thin band
    function splitTargetAt(item: Item, x: real, y: real): var {
        const edge = root.edgeTargetAt(item, x, y);
        if (edge)
            return edge;
        // How deep the bands reach into a window, as a share of its size: generous along an edge
        // shared with another window, the usual along an outside edge a split would normally come
        // from, thin along the others
        const shared = 0.22;
        const band = 0.16;
        const thinBand = 0.07;
        // How far out into the gap between windows still counts as that window's edge
        const reach = 18;
        let nearest = null;
        for (let i = 0; i < windowCards.count; ++i) {
            const card = windowCards.itemAt(i);
            if (!card || card.client === root.draggedClient)
                continue;
            const local = card.mapFromItem(item, x, y);
            const fx = local.x / card.width;
            const fy = local.y / card.height;
            if (card.contains(local)) {
                // The tile is scaled evenly, so the card is the window's own shape
                const wide = card.width >= card.height;
                const depth = side => root.neighbourAt(card, side) ? shared : (side === "l" || side === "r") === wide ? band : thinBand;
                const hit = side => ({
                        dir: side,
                        client: card.client,
                        between: !!root.neighbourAt(card, side)
                    });
                if (fx < depth("l"))
                    return hit("l");
                if (fx > 1 - depth("r"))
                    return hit("r");
                if (fy < depth("u"))
                    return hit("u");
                if (fy > 1 - depth("d"))
                    return hit("d");
                return {
                    dir: wide ? (fx < 0.5 ? "l" : "r") : (fy < 0.5 ? "u" : "d"),
                    client: card.client,
                    between: false
                };
            }
            // In the gap beside it: whichever window's edge is closest, within reach
            const dx = local.x < 0 ? -local.x : local.x > card.width ? local.x - card.width : 0;
            const dy = local.y < 0 ? -local.y : local.y > card.height ? local.y - card.height : 0;
            const d = Math.max(dx, dy);
            if (d > reach || (dx > 0 && dy > 0))
                continue;
            const dir = dx > 0 ? (local.x < 0 ? "l" : "r") : (local.y < 0 ? "u" : "d");
            if (!nearest || d < nearest.d)
                nearest = {
                    dir,
                    client: card.client,
                    d
                };
        }
        return nearest ? {
            dir: nearest.dir,
            client: nearest.client,
            between: !!root.neighbourAt(root.cardFor(nearest.client), nearest.dir)
        } : null;
    }

    // NOTE(fork): the tiled windows' cards, and the box around them all, in windowLayer's space
    function tiledBounds(): var {
        const cards = [];
        for (let i = 0; i < windowCards.count; ++i) {
            const card = windowCards.itemAt(i);
            if (card && card.client !== root.draggedClient && !card.client?.lastIpcObject?.floating)
                cards.push(card);
        }
        if (cards.length === 0)
            return null;
        return {
            cards,
            left: Math.min(...cards.map(c => c.x)),
            top: Math.min(...cards.map(c => c.y)),
            right: Math.max(...cards.map(c => c.x + c.width)),
            bottom: Math.max(...cards.map(c => c.y + c.height))
        };
    }

    // NOTE(fork): along the outside edge of the workspace, where it runs past more than one window,
    // a window goes down that whole side - a full-height column, or a full-width row - rather than
    // beside just the one window it is nearest. Out past the windows to the tile's edge, and a thin
    // strip in from it. With one window along that edge it is the same as going beside that window,
    // which the ordinary bands already do
    function edgeTargetAt(item: Item, x: real, y: real): var {
        const b = root.tiledBounds();
        if (!b || b.cards.length < 2)
            return null;
        const p = windowLayer.mapFromItem(item, x, y);
        const depthX = Math.max(10, (b.right - b.left) * 0.06);
        const depthY = Math.max(10, (b.bottom - b.top) * 0.06);
        const along = side => b.cards.filter(c => side === "l" ? Math.abs(c.x - b.left) < 4 : side === "r" ? Math.abs(c.x + c.width - b.right) < 4 : side === "u" ? Math.abs(c.y - b.top) < 4 : Math.abs(c.y + c.height - b.bottom) < 4).length;
        const inY = p.y >= b.top && p.y <= b.bottom;
        const inX = p.x >= b.left && p.x <= b.right;
        const hits = [];
        if (inY && p.x < b.left + depthX)
            hits.push({ dir: "l", d: p.x - b.left });
        if (inY && p.x > b.right - depthX)
            hits.push({ dir: "r", d: b.right - p.x });
        if (inX && p.y < b.top + depthY)
            hits.push({ dir: "u", d: p.y - b.top });
        if (inX && p.y > b.bottom - depthY)
            hits.push({ dir: "d", d: b.bottom - p.y });
        hits.sort((m, n) => m.d - n.d);
        const hit = hits.find(h => along(h.dir) >= 2);
        return hit ? { dir: hit.dir, client: null, between: false, edge: true } : null;
    }

    function cardFor(client: var): var {
        for (let i = 0; i < windowCards.count; ++i) {
            const card = windowCards.itemAt(i);
            if (card?.client === client)
                return card;
        }
        return null;
    }

    // The window card across the given side of `card` (l/r/u/d), touching it but for the gap
    // between windows and overlapping it along that side, or null
    function neighbourAt(card: var, side: string): var {
        if (!card)
            return null;
        const slack = 14;
        for (let i = 0; i < windowCards.count; ++i) {
            const o = windowCards.itemAt(i);
            if (!o || o === card || o.client === root.draggedClient)
                continue;
            const overlapY = Math.min(card.y + card.height, o.y + o.height) - Math.max(card.y, o.y);
            const overlapX = Math.min(card.x + card.width, o.x + o.width) - Math.max(card.x, o.x);
            if (side === "l" && overlapY > 0 && Math.abs(o.x + o.width - card.x) < slack)
                return o;
            if (side === "r" && overlapY > 0 && Math.abs(card.x + card.width - o.x) < slack)
                return o;
            if (side === "u" && overlapX > 0 && Math.abs(o.y + o.height - card.y) < slack)
                return o;
            if (side === "d" && overlapX > 0 && Math.abs(card.y + card.height - o.y) < slack)
                return o;
        }
        return null;
    }

    readonly property var workspace: Hypr.workspaces.values.find(w => w.id === root.wsId) ?? null
    // A plain array of toplevels. The Repeater below cannot take a `list<HyprlandToplevel>`
    // directly, it has to be handed something it can turn into model data.

    readonly property var windows: {
        const windows = [];
        const list = Hypr.toplevelsForWs(String(root.wsId), GlobalConfig.bar.workspaces.ignoredTags);
        for (let i = 0; i < list.length; ++i)
            windows.push(list[i]);

        // Least recently focused first, so the focused window ends up on top
        windows.sort((a, b) => (b?.lastIpcObject?.focusHistoryID ?? 0) - (a?.lastIpcObject?.focusHistoryID ?? 0));
        return windows;
    }
    readonly property bool occupied: root.windows.length > 0

    readonly property string wsLabel: {
        const name = root.workspace?.name;
        return name && name !== String(root.wsId) ? name : String(root.wsId);
    }

    // Windows report logical layout coordinates, so they are placed relative to the usable part
    // of the monitor they sit on (see geometry.js) and scaled into this tile by one factor for
    // both axes, then centred: a workspace on a monitor shaped differently to the tile is
    // letterboxed rather than stretched, and on a matching monitor it fills the tile.
    readonly property var usable: Geometry.usableRect(root.workspace?.monitor?.lastIpcObject) ?? root.fallbackUsable
    // The tile's content is inset by its border, so window geometry has to match

    readonly property real contentWidth: root.cardWidth - root.border.width * 2

    readonly property real contentHeight: root.cardHeight - root.border.width * 2

    readonly property real fit: root.usable ? Math.min(root.contentWidth / root.usable.width, root.contentHeight / root.usable.height) : 0

    readonly property real offsetX: root.usable ? (root.contentWidth - root.usable.width * root.fit) / 2 : 0

    readonly property real offsetY: root.usable ? (root.contentHeight - root.usable.height * root.fit) / 2 : 0

    implicitWidth: root.cardWidth
    implicitHeight: root.cardHeight
    // Lifts a little for the keyboard's choice and more for a window about to land on it
    scale: root.dropTarget ? 1.04 : root.lifted ? 0.96 : root.selected ? 1.015 : 1
    transform: Translate {
        y: root.enterOffset
    }

    Behavior on scale {
        Anim {
            type: Anim.FastSpatial
        }
    }

    // Each tile rises into place a moment after the one before it
    Component.onCompleted: enter.start()

    SequentialAnimation {
        id: enter

        PropertyAction {
            target: root
            property: "opacity"
            value: 0
        }

        PropertyAction {
            target: root
            property: "enterOffset"
            value: 14
        }

        PauseAnimation {
            duration: root.order * 30
        }

        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "opacity"
                to: 1
                duration: 220
                easing.type: Easing.OutCubic
            }

            NumberAnimation {
                target: root
                property: "enterOffset"
                to: 0
                duration: 320
                easing.type: Easing.OutCubic
            }
        }
    }

    radius: Tokens.rounding.large
    // Occupied workspaces sit one step up the surface ladder from the empty ones, so the tones
    // read as panel, tile, window preview. Empty tiles only take the plain surface tone, held
    // by their outline, the way an empty slot should read.

    color: root.occupied ? Colours.tPalette.m3surfaceContainerHigh : Colours.tPalette.m3surfaceContainer

    // A hairline, as on every other floating surface in the shell; only the focused workspace
    // takes a colour, and the shadow is left to the panel the tiles sit on
    border.width: 1

    border.color: root.borderColour

    // Animated through a plain property: ClippingRectangle's border is an alias into an
    // inner rectangle, and a Behavior directly on border.color crashes Quickshell
    property color borderColour: root.active ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.5)

    Behavior on borderColour {
        CAnim {}
    }

    // Behind the windows, so a click that misses them focuses this workspace
    StateLayer {
        id: stateLayer

        onPressed: e => root.tileGrabbed(e.x, e.y)
        onClicked: {
            Hypr.focusWorkspace(root.wsId);
            root.screenState.overview = false;
        }
    }

    Item {
        id: windowLayer

        anchors.fill: parent

        Repeater {
            id: windowCards

            model: ScriptModel {
                values: root.windows
            }

            WindowCard {
                id: card

                required property var modelData

                client: modelData
                ghosted: root.draggedClient !== null && modelData === root.draggedClient
                dropHighlight: root.swapClient !== null && modelData === root.swapClient
                insertSide: root.insertTarget?.client === modelData && !root.insertTarget.between ? root.insertTarget.dir : ""
                onGrabbed: (grabX, grabY) => root.windowGrabbed(card, grabX, grabY)
                screenState: root.screenState
                fit: root.fit
                offsetX: root.offsetX
                offsetY: root.offsetY
                originX: root.usable?.x ?? 0
                originY: root.usable?.y ?? 0
                tileWidth: root.contentWidth
                tileHeight: root.contentHeight
            }
        }
    }

    // NOTE(fork): a window let go along the workspace's edge goes down that whole side: a bar the
    // length of it, just inside the windows
    StyledRect {
        id: edgeBar

        readonly property string dir: root.insertTarget?.edge ? root.insertTarget.dir : ""
        readonly property var bounds: edgeBar.dir ? root.tiledBounds() : null
        readonly property bool across: edgeBar.dir === "l" || edgeBar.dir === "r"
        readonly property real thickness: 6

        visible: opacity > 0
        opacity: edgeBar.bounds ? 1 : 0
        z: 5
        radius: Tokens.rounding.full
        color: Colours.palette.m3primary

        x: {
            const b = edgeBar.bounds;
            if (!b)
                return 0;
            const o = windowLayer.mapToItem(root, b.left, 0).x;
            if (!edgeBar.across)
                return o + Tokens.padding.small;
            return edgeBar.dir === "l" ? o + Tokens.padding.small : o + (b.right - b.left) - Tokens.padding.small - edgeBar.thickness;
        }
        y: {
            const b = edgeBar.bounds;
            if (!b)
                return 0;
            const o = windowLayer.mapToItem(root, 0, b.top).y;
            if (edgeBar.across)
                return o + Tokens.padding.small;
            return edgeBar.dir === "u" ? o + Tokens.padding.small : o + (b.bottom - b.top) - Tokens.padding.small - edgeBar.thickness;
        }
        width: edgeBar.bounds ? (edgeBar.across ? edgeBar.thickness : edgeBar.bounds.right - edgeBar.bounds.left - Tokens.padding.small * 2) : 0
        height: edgeBar.bounds ? (edgeBar.across ? edgeBar.bounds.bottom - edgeBar.bounds.top - Tokens.padding.small * 2 : edgeBar.thickness) : 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    // NOTE(fork): the slot a window let go here would go into, between two windows: a bar along the
    // gap between them, the length of the edge they share
    StyledRect {
        id: slot

        readonly property var card: root.insertTarget?.between ? root.cardFor(root.insertTarget.client) : null
        readonly property var other: slot.card ? root.neighbourAt(slot.card, root.insertTarget.dir) : null
        readonly property string dir: root.insertTarget?.dir ?? ""
        readonly property bool across: slot.dir === "l" || slot.dir === "r"
        readonly property real thickness: 6

        visible: opacity > 0
        opacity: slot.card && slot.other ? 1 : 0
        z: 5
        radius: Tokens.rounding.full
        color: Colours.palette.m3primary

        x: {
            if (!slot.card || !slot.other)
                return 0;
            const c = slot.card.mapToItem(root, 0, 0);
            if (!slot.across)
                return c.x + Math.max(0, Math.min(slot.card.width, slot.other.width) * 0.1);
            const edge = slot.dir === "l" ? c.x : c.x + slot.card.width;
            const far = slot.other.mapToItem(root, 0, 0).x + (slot.dir === "l" ? slot.other.width : 0);
            return (edge + far) / 2 - slot.thickness / 2;
        }
        y: {
            if (!slot.card || !slot.other)
                return 0;
            const c = slot.card.mapToItem(root, 0, 0);
            if (slot.across)
                return Math.max(c.y, slot.other.mapToItem(root, 0, 0).y) + Tokens.padding.small;
            const edge = slot.dir === "u" ? c.y : c.y + slot.card.height;
            const far = slot.other.mapToItem(root, 0, 0).y + (slot.dir === "u" ? slot.other.height : 0);
            return (edge + far) / 2 - slot.thickness / 2;
        }
        width: {
            if (!slot.card || !slot.other)
                return 0;
            if (slot.across)
                return slot.thickness;
            return Math.min(slot.card.width, slot.other.width) * 0.8;
        }
        height: {
            if (!slot.card || !slot.other)
                return 0;
            if (!slot.across)
                return slot.thickness;
            const top = Math.max(slot.card.mapToItem(root, 0, 0).y, slot.other.mapToItem(root, 0, 0).y);
            const bottom = Math.min(slot.card.mapToItem(root, 0, 0).y + slot.card.height, slot.other.mapToItem(root, 0, 0).y + slot.other.height);
            return Math.max(0, bottom - top - Tokens.padding.small * 2);
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    // Only real pointer movement counts, so a tile that merely ends up under a resting pointer
    // (after the keyboard moves the page, say) doesn't steal the selection back
    HoverHandler {
        onPointChanged: root.pointerMoved()
    }

    // The keyboard's current choice, drawn inside the tile's own outline so it can sit on the
    // focused workspace without hiding that it is the focused one. A thin ring alone would all
    // but vanish at a hairline, so the tile is tinted with it as well, the way the drop target
    // below is tinted with the primary.
    StyledRect {
        anchors.fill: parent
        anchors.margins: 3
        radius: root.radius - 3
        color: Qt.alpha(Colours.palette.m3tertiary, 0.12)
        border.width: 1
        border.color: Colours.palette.m3tertiary
        opacity: root.selected ? 1 : 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    // Lit while a dragged window is over the tile
    StyledRect {
        anchors.fill: parent
        radius: root.radius
        color: Qt.alpha(Colours.palette.m3primary, 0.18)
        border.width: 1
        border.color: Colours.palette.m3primary
        opacity: root.dropTarget ? 1 : 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    // An empty workspace has no preview to put in the tile, so its number is drawn large and
    // faint across the middle instead: a page of free slots then reads as a row of numbers
    // rather than a row of blank boxes. The corner badge is left off for those, so the number
    // isn't said twice.
    StyledText {
        anchors.centerIn: parent
        visible: !root.occupied
        text: root.wsLabel
        color: Qt.alpha(root.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant, root.active || root.selected ? 0.55 : 0.28)
        font: Tokens.font.headline.builders.large.scale(Math.max(1, root.cardHeight / 130)).weight(Font.DemiBold).build()
    }

    // The workspace number top left and how many windows it holds top right, both overlaid on
    // the tile so they stay readable over a bright window preview
    StyledRect {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: Tokens.padding.small

        visible: root.occupied
        // Both badges are circles until their contents outgrow one, so a page of tiles has the
        // same shape in both top corners rather than a pill on one side and a circle on the other
        implicitWidth: Math.max(implicitHeight, label.implicitWidth + Tokens.padding.small * 2)
        implicitHeight: label.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.full
        // The focused workspace's number is filled in rather than only tinted: a hairline border
        // around the tile alone is easy to miss across a page of ten
        color: root.active ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3surfaceContainerLowest, 0.65)
        border.width: 1
        border.color: root.active ? "transparent" : Qt.alpha(Colours.palette.m3outline, 0.35)

        // The handle for carrying the whole workspace: a window preview usually covers all of the
        // tile, so there is often no bare part of it to grab. A click here still opens it.
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.OpenHandCursor
            onPressed: e => {
                const at = mapToItem(root, e.x, e.y);
                root.tileGrabbed(at.x, at.y);
            }
            onClicked: {
                Hypr.focusWorkspace(root.wsId);
                root.screenState.overview = false;
            }
        }

        StyledText {
            id: label

            anchors.centerIn: parent
            text: root.wsLabel
            color: root.active ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
            font: Tokens.font.label.builders.large.weight(Font.DemiBold).build()
        }
    }

    StyledRect {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.small

        visible: root.occupied
        implicitWidth: Math.max(implicitHeight, count.implicitWidth + Tokens.padding.small * 2)
        implicitHeight: count.implicitHeight + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.full
        color: Qt.alpha(Colours.palette.m3surfaceContainerLowest, 0.65)
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outline, 0.35)

        StyledText {
            id: count

            anchors.centerIn: parent
            text: root.windows.length
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.builders.large.weight(Font.DemiBold).build()
        }
    }
}
