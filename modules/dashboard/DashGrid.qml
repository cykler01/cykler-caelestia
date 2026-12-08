pragma ComponentBehavior: Bound

import "dash"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus

// NOTE(fork): the dashboard's home page as a grid of tiles. Config.dashboard.grid says which tiles
// there are and which cells each one covers; Config.dashboard.gridColumns/gridRows how many cells
// the grid has. Holding any tile (or the pencil on the shortcuts tile) switches to editing, right
// here on the page: drag a tile to move it, drag its corner to resize it, the cross takes it off,
// and tiles are dragged in (or tapped in) from the tray that opens underneath. Nothing is ever placed over another tile -
// a move or resize that would overlap is shown in red and snaps back.
Item {
    id: root

    required property ScreenState screenState
    required property FileDialog facePicker
    property bool editing
    // NOTE(fork): set to draw just that one tile, at its usual size, and nothing else: the desk
    // editor's drawer shows what each tile it offers looks like with these
    property string previewId
    readonly property bool previewing: root.previewId !== ""
    // The cells it takes up in the preview; its usual size when left at 0
    property int previewW
    property int previewH

    readonly property var previewInfo: {
        if (!root.previewing)
            return null;
        const i = DashTiles.info(root.previewId);
        return {
            w: root.previewW || i.w,
            h: root.previewH || i.h
        };
    }

    // Which group of tiles the tray shows while editing
    property string trayGroup: "cards"
    // A tile being dragged in from the tray: which, how big, and where the pointer is (in root)
    property string newId
    property int newW
    property int newH
    property point newPos
    property point newGrab
    readonly property bool newOverGrid: newId !== "" && newPos.x >= gridArea.x - root.gap && newPos.x <= gridArea.x + gridArea.width + root.gap && newPos.y >= gridArea.y - root.gap && newPos.y <= gridArea.y + gridArea.height + root.gap

    // The cells it would land on: its own size where that fits, else its smallest
    readonly property var newSpot: {
        if (!root.newOverGrid)
            return null;
        const info = DashTiles.info(root.newId);
        for (const size of [[root.newW, root.newH], [info.minW, info.minH]]) {
            const w = size[0];
            const h = size[1];
            const x = Math.max(0, Math.min(root.columns - w, root.cellAt(root.newPos.x - gridArea.x - root.newGrab.x * root.span(w))));
            const y = Math.max(0, Math.min(root.rows - h, root.cellAt(root.newPos.y - gridArea.y - root.newGrab.y * root.span(h))));
            if (root.fits("", x, y, w, h))
                return {
                    x: x,
                    y: y,
                    w: w,
                    h: h,
                    ok: true
                };
        }
        const x = Math.max(0, Math.min(root.columns - root.newW, root.cellAt(root.newPos.x - gridArea.x - root.newGrab.x * root.span(root.newW))));
        const y = Math.max(0, Math.min(root.rows - root.newH, root.cellAt(root.newPos.y - gridArea.y - root.newGrab.y * root.span(root.newH))));
        return {
            x: x,
            y: y,
            w: root.newW,
            h: root.newH,
            ok: false
        };
    }

    readonly property real cell: 60
    readonly property real gap: Tokens.spacing.medium
    readonly property int columns: root.previewing ? root.previewInfo.w : Math.max(4, Config.dashboard.gridColumns)
    readonly property int rows: root.previewing ? root.previewInfo.h : Math.max(2, Config.dashboard.gridRows)
    readonly property real gridWidth: root.span(root.columns)
    readonly property real gridHeight: root.span(root.rows)

    // The tiles, as plain values. Every field is read so this is worked out again whenever any one
    // changes; ones the shell doesn't know or that fall outside the grid are left out
    readonly property var entries: {
        if (root.previewing)
            return [
                {
                    id: root.previewId,
                    x: 0,
                    y: 0,
                    w: root.previewInfo.w,
                    h: root.previewInfo.h
                }
            ];
        const out = [];
        for (const e of Config.dashboard.grid.values) {
            const t = {
                id: e.id,
                x: e.x,
                y: e.y,
                w: e.w,
                h: e.h
            };
            if (DashTiles.known(t.id) && t.x >= 0 && t.y >= 0 && t.w > 0 && t.h > 0 && t.x + t.w <= root.columns && t.y + t.h <= root.rows)
                out.push(t);
        }
        return out;
    }

    // The tile being dragged right now and what dropping it would do, so the tile it would swap
    // with can already slide over to its new place
    property string dragId

    property var dragPlan: ({
            ok: true,
            swapId: ""
        })

    // NOTE(fork): the desk editor's Dashboard page opens the dashboard straight into editing, and
    // leaving that page ends it
    readonly property bool deskEditing: !root.previewing && (root.screenState?.deskEdit ?? false) && root.screenState.deskEditPanel === "dashboard"
    // NOTE(fork): the desk editor offers the tiles in its own drawer (DeskDashTray.qml), with Done
    // and Reset there too, so the tray under the grid is only for editing the dashboard on its own
    readonly property bool showTray: root.editing && !root.deskEditing

    function startNew(id: string, pos: point, grab: point): void {
        const info = DashTiles.info(id);
        root.newW = info.w;
        root.newH = info.h;
        root.newGrab = grab;
        root.newPos = pos;
        root.newId = id;
    }

    function dropNew(): void {
        const spot = root.newSpot;
        const id = root.newId;
        root.newId = "";
        if (spot?.ok)
            GlobalConfig.dashboard.grid.insert({
                id: id,
                x: spot.x,
                y: spot.y,
                w: spot.w,
                h: spot.h
            });
    }

    // The smallest grid that still holds every tile, so the steppers can't cut one off
    function span(n: int): real {
        return n * root.cell + Math.max(0, n - 1) * root.gap;
    }

    function cellPos(n: int): real {
        return n * (root.cell + root.gap);
    }

    // Which cell a position (in the grid's coordinates) falls nearest to the start of
    function cellAt(pos: real): int {
        return Math.round(pos / (root.cell + root.gap));
    }

    // Whether a tile could sit at these cells without leaving the grid or covering another
    function fits(id: string, x: int, y: int, w: int, h: int): bool {
        return root.fitsIgnoring([id], x, y, w, h);
    }

    function overlaps(a: var, x: int, y: int, w: int, h: int): bool {
        return x < a.x + a.w && a.x < x + w && y < a.y + a.h && a.y < y + h;
    }

    function fitsIgnoring(ids: var, x: int, y: int, w: int, h: int): bool {
        if (x < 0 || y < 0 || x + w > root.columns || y + h > root.rows)
            return false;
        for (const e of root.entries)
            if (!ids.includes(e.id) && root.overlaps(e, x, y, w, h))
                return false;
        return true;
    }

    // What dropping tile `id` on these cells would do: fit as it is, swap places with the one tile
    // it lands on (moves only - that tile goes where the dragged one came from, if it fits there),
    // or nothing at all
    function plan(id: string, x: int, y: int, w: int, h: int, moving: bool): var {
        if (root.fits(id, x, y, w, h))
            return {
                ok: true,
                swapId: ""
            };
        if (!moving)
            return {
                ok: false,
                swapId: ""
            };

        const self = root.entries.find(e => e.id === id);
        const hit = root.entries.filter(e => e.id !== id && root.overlaps(e, x, y, w, h));
        if (!self || hit.length !== 1)
            return {
                ok: false,
                swapId: ""
            };

        const other = hit[0];
        const ids = [id, other.id];
        // The other tile takes the dragged one's old corner, and the two mustn't end up overlapping
        const otherFits = root.fitsIgnoring(ids, self.x, self.y, other.w, other.h) && !root.overlaps({
            x: x,
            y: y,
            w: w,
            h: h
        }, self.x, self.y, other.w, other.h);
        if (otherFits && root.fitsIgnoring(ids, x, y, w, h))
            return {
                ok: true,
                swapId: other.id,
                swapX: self.x,
                swapY: self.y
            };
        return {
            ok: false,
            swapId: ""
        };
    }

    // The first free place a w x h tile fits, top to bottom then left to right
    function freeSpot(w: int, h: int): var {
        for (let y = 0; y + h <= root.rows; y++)
            for (let x = 0; x + w <= root.columns; x++)
                if (root.fits("", x, y, w, h))
                    return Qt.point(x, y);
        return null;
    }

    function indexOf(id: string): int {
        const list = GlobalConfig.dashboard.grid;
        for (let i = 0; i < list.count; i++)
            if (list.at(i).id === id)
                return i;
        return -1;
    }

    function place(id: string, x: int, y: int, w: int, h: int): void {
        const index = root.indexOf(id);
        if (index < 0)
            return;
        const entry = GlobalConfig.dashboard.grid.at(index);
        entry.x = x;
        entry.y = y;
        entry.w = w;
        entry.h = h;
    }

    function addTile(id: string): void {
        const info = DashTiles.info(id);
        let w = info.w;
        let h = info.h;
        let spot = root.freeSpot(w, h);
        if (!spot) {
            w = info.minW;
            h = info.minH;
            spot = root.freeSpot(w, h);
        }
        if (!spot) {
            Toaster.toast(Tr.tr("No room for %1").arg(info.name), Tr.tr("Make the grid bigger, or take a tile off first"), "grid_off", Toast.Warning);
            return;
        }
        GlobalConfig.dashboard.grid.insert({
            id: id,
            x: spot.x,
            y: spot.y,
            w: w,
            h: h
        });
    }

    function removeTile(id: string): void {
        const index = root.indexOf(id);
        if (index >= 0)
            GlobalConfig.dashboard.grid.remove(index);
    }

    function openDetails(page: string): void {
        root.screenState.dashboard = false;
        WindowFactory.create(null, {
            startPage: page
        });
    }

    // The editor's controls need a little more room than the narrowest grid gives them
    implicitWidth: Math.max(root.gridWidth, root.showTray ? 620 : 0)
    implicitHeight: root.gridHeight + (root.showTray ? root.gap + editor.implicitHeight : 0)
    onDeskEditingChanged: root.editing = root.deskEditing

    Component.onCompleted: {
        if (root.deskEditing)
            root.editing = true;
    }

    // A tile dragged over from the desk editor's drawer, run through the same drag-in as the tray's
    Connections {
        function onDeskDragIdChanged(): void {
            const s = root.screenState;
            if (s.deskDragId === "") {
                root.newId = "";
                return;
            }
            if (!root.deskEditing)
                return;
            root.startNew(s.deskDragId, root.mapFromItem(null, s.deskDragPos.x, s.deskDragPos.y), s.deskDragGrab);
        }

        function onDeskDragPosChanged(): void {
            const s = root.screenState;
            if (root.newId !== "" && root.newId === s.deskDragId)
                root.newPos = root.mapFromItem(null, s.deskDragPos.x, s.deskDragPos.y);
        }

        function onDeskDragDropped(): void {
            if (root.newId !== "" && root.newId === root.screenState.deskDragId)
                root.dropNew();
        }

        target: root.previewing ? null : root.screenState
        ignoreUnknownSignals: true
    }

    // Editing ends with the dashboard, so it doesn't come back up mid-edit next time
    Connections {
        function onDashboardChanged(): void {
            if (!root.screenState.dashboard)
                root.editing = false;
            else if (root.deskEditing)
                root.editing = true;
        }

        target: root.screenState
    }

    Item {
        id: gridArea

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.gridWidth
        height: root.gridHeight

        // The empty cells, faintly, while editing
        Repeater {
            model: root.editing ? root.columns * root.rows : 0

            StyledRect {
                required property int index

                x: root.cellPos(index % root.columns)
                y: root.cellPos(Math.floor(index / root.columns))
                width: root.cell
                height: root.cell
                radius: Tokens.rounding.medium
                color: Qt.alpha(Colours.palette.m3onSurface, 0.04)
                border.width: 1
                border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
            }
        }

        Repeater {
            model: ScriptModel {
                values: root.entries
                objectProp: "id"
            }

            DashTile {}
        }
    }

    // Done, and the tray of tiles to drag in
    ColumnLayout {
        id: editor

        anchors.top: gridArea.bottom
        anchors.topMargin: root.gap
        anchors.left: parent.left
        anchors.right: parent.right
        visible: opacity > 0
        opacity: root.showTray ? 1 : 0
        spacing: Tokens.spacing.medium

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Repeater {
                model: DashTiles.groups

                StyledRect {
                    id: tab

                    required property var modelData
                    readonly property bool current: root.trayGroup === modelData.id

                    implicitWidth: tabRow.implicitWidth + Tokens.padding.large * 2
                    implicitHeight: 36
                    radius: height / 2
                    color: tab.current ? Colours.palette.m3secondaryContainer : "transparent"

                    Behavior on color {
                        CAnim {}
                    }

                    StateLayer {
                        radius: tab.radius
                        color: tab.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                        onClicked: root.trayGroup = tab.modelData.id
                    }

                    RowLayout {
                        id: tabRow

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: tab.modelData.icon
                            color: tab.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            text: tab.modelData.name
                            color: tab.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.large
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                text: Tr.tr("Reset")
                type: TextButton.Text
                onClicked: DashTiles.resetLayout()
            }

            // The desk editor has a Done of its own in its toolbar, which ends this too
            IconTextButton {
                visible: !root.deskEditing
                icon: "check"
                text: Tr.tr("Done")
                type: IconTextButton.Filled
                onClicked: root.editing = false
            }
        }

        Flow {
            id: tray

            readonly property var available: DashTiles.allIds.filter(id => DashTiles.groupOf(id) === root.trayGroup && !root.entries.some(e => e.id === id))

            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                visible: tray.available.length === 0
                height: 76
                verticalAlignment: Text.AlignVCenter
                text: Tr.tr("Everything here is on the dashboard already")
                color: Colours.palette.m3outline
                font: Tokens.font.label.large
            }

            Repeater {
                model: tray.available

                TrayTile {}
            }
        }
    }

    // A tile on its way in from the tray. It follows the pointer, and over the grid it snaps to the
    // cells it would land on, red where it can't go
    StyledRect {
        id: ghost

        readonly property var spot: root.newSpot
        readonly property var info: root.newId ? DashTiles.info(root.newId) : null

        visible: root.newId !== ""
        z: 100
        x: spot ? gridArea.x + root.cellPos(spot.x) : root.newPos.x - root.newGrab.x * width
        y: spot ? gridArea.y + root.cellPos(spot.y) : root.newPos.y - root.newGrab.y * height
        width: root.span(spot?.w ?? root.newW)
        height: root.span(spot?.h ?? root.newH)
        scale: spot ? 1 : 0.9
        radius: Tokens.rounding.extraLarge
        color: spot && !spot.ok ? Qt.alpha(Colours.palette.m3error, 0.25) : Qt.alpha(Colours.palette.m3primaryContainer, 0.9)
        border.width: 2
        border.color: spot && !spot.ok ? Colours.palette.m3error : Colours.palette.m3primary

        Behavior on x {
            enabled: root.newOverGrid

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on y {
            enabled: root.newOverGrid

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: ghost.info?.icon ?? ""
                color: Colours.palette.m3onPrimaryContainer
                fontStyle: Tokens.font.icon.large
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: ghost.info?.name ?? ""
                color: Colours.palette.m3onPrimaryContainer
                font: Tokens.font.label.large
            }
        }
    }

    // One tile on the grid
    component DashTile: Item {
        id: tile

        required property var modelData
        readonly property string tileId: modelData.id
        // The model is keyed by id, so a tile keeps its delegate (and whatever it is showing) when
        // it moves; its cells are read fresh from the entries rather than from the first modelData
        readonly property var entry: root.entries.find(e => e.id === tileId) ?? modelData
        readonly property var info: DashTiles.info(tileId)
        readonly property string group: DashTiles.groupOf(tileId)
        // While being moved or resized: the pointer's raw position, and the cells that snaps to.
        // The tile itself jumps cell to cell (animated) rather than floating under the pointer
        property bool moving
        property bool resizing
        property real dragX
        property real dragY
        property real dragW
        property real dragH
        readonly property int targetX: tile.moving ? Math.max(0, Math.min(root.columns - entry.w, root.cellAt(tile.dragX))) : entry.x
        readonly property int targetY: tile.moving ? Math.max(0, Math.min(root.rows - entry.h, root.cellAt(tile.dragY))) : entry.y
        readonly property int targetW: tile.resizing ? Math.max(info.minW, Math.min(root.columns - entry.x, root.cellAt(tile.dragW + root.gap))) : entry.w
        readonly property int targetH: tile.resizing ? Math.max(info.minH, Math.min(root.rows - entry.y, root.cellAt(tile.dragH + root.gap))) : entry.h

        readonly property var plan: tile.moving || tile.resizing ? root.plan(tileId, targetX, targetY, targetW, targetH, tile.moving) : ({
                ok: true,
                swapId: ""
            })

        readonly property bool blocked: (tile.moving || tile.resizing) && !tile.plan.ok
        // Another tile being dropped on this one would send it here
        readonly property bool swapping: root.dragId !== "" && root.dragId !== tileId && root.dragPlan.swapId === tileId

        function startDrag(): void {
            root.dragId = tile.tileId;
        }

        function endDrag(): void {
            const plan = tile.plan;
            if (plan.ok) {
                if (plan.swapId) {
                    const other = root.entries.find(e => e.id === plan.swapId);
                    root.place(plan.swapId, plan.swapX, plan.swapY, other.w, other.h);
                }
                root.place(tile.tileId, tile.targetX, tile.targetY, tile.targetW, tile.targetH);
            }
            tile.moving = false;
            tile.resizing = false;
            root.dragId = "";
            root.dragPlan = {
                ok: true,
                swapId: ""
            };
        }

        function cancelDrag(): void {
            tile.moving = false;
            tile.resizing = false;
            root.dragId = "";
            root.dragPlan = {
                ok: true,
                swapId: ""
            };
        }

        onPlanChanged: {
            if (tile.moving || tile.resizing)
                root.dragPlan = tile.plan;
        }

        x: root.cellPos(tile.swapping ? root.dragPlan.swapX : tile.targetX)
        y: root.cellPos(tile.swapping ? root.dragPlan.swapY : tile.targetY)
        width: root.span(tile.targetW)
        height: root.span(tile.targetH)
        z: tile.moving || tile.resizing ? 10 : tile.swapping ? 5 : 0
        // Picked up, it lifts a little; over a spot it can't go it turns red (the edit outline below)
        scale: tile.moving ? 1.04 : 1

        Behavior on x {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on y {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Loader {
            id: content

            anchors.fill: parent
            enabled: !root.editing

            sourceComponent: {
                if (tile.group === "toggles")
                    return toggleTile;
                if (tile.group === "sliders")
                    return sliderTile;
                switch (tile.tileId) {
                case "bluetooth":
                    return bluetoothTile;
                case "activeApps":
                    return activeAppsTile;
                case "shortcuts":
                    return shortcutsTile;
                }
                return cardTile;
            }
        }

        // Holding on a tile starts editing.
        //
        // NOTE(fork): on the tile itself, under its content, rather than on a layer above it. Up
        // there it was meant only to watch each press on its way through, but in practice it kept
        // them: no button, link or arrow on any card in the grid could be clicked. Here a press
        // reaches the tile's own controls first, and holding anywhere that isn't one still edits
        TapHandler {
            enabled: !root.editing && !root.previewing
            gesturePolicy: TapHandler.DragThreshold
            longPressThreshold: 0.45
            onLongPressed: root.editing = true
        }

        // While editing: an outline, the whole tile to drag, a corner to resize, a cross to remove
        StyledRect {
            anchors.fill: parent
            visible: root.editing
            radius: Tokens.rounding.extraLarge
            color: tile.blocked ? Qt.alpha(Colours.palette.m3error, 0.2) : moveArea.containsMouse || tile.moving || tile.swapping ? Qt.alpha(Colours.palette.m3primary, 0.1) : "transparent"
            border.width: 2
            border.color: tile.blocked ? Colours.palette.m3error : moveArea.containsMouse || tile.moving || tile.resizing || tile.swapping ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outline, 0.6)

            Behavior on color {
                CAnim {}
            }

            Behavior on border.color {
                CAnim {}
            }

            MouseArea {
                id: moveArea

                property point press
                property point grabOffset

                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: tile.moving ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: e => press = Qt.point(e.x, e.y)

                onPositionChanged: e => {
                    if (!pressed)
                        return;
                    const p = mapToItem(gridArea, e.x, e.y);
                    if (!tile.moving) {
                        if (Math.hypot(e.x - press.x, e.y - press.y) < 6)
                            return;
                        // Where the tile's corner was grabbed from, in the grid, so the pointer
                        // keeps hold of the same spot on it as it jumps from cell to cell
                        grabOffset = Qt.point(p.x - root.cellPos(tile.entry.x), p.y - root.cellPos(tile.entry.y));
                        tile.dragX = root.cellPos(tile.entry.x);
                        tile.dragY = root.cellPos(tile.entry.y);
                        tile.moving = true;
                        tile.startDrag();
                    }
                    tile.dragX = p.x - grabOffset.x;
                    tile.dragY = p.y - grabOffset.y;
                }

                onReleased: {
                    if (tile.moving)
                        tile.endDrag();
                }

                onCanceled: tile.cancelDrag()
            }

            IconButton {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: -Tokens.padding.small
                visible: !tile.moving && !tile.resizing
                type: IconButton.Tonal
                icon: "close"
                font: Tokens.font.icon.small
                isRound: true
                inactiveColour: Colours.palette.m3errorContainer
                inactiveOnColour: Colours.palette.m3onErrorContainer
                onClicked: root.removeTile(tile.tileId)
            }

            // The resize corner
            StyledRect {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.padding.small
                implicitWidth: 22
                implicitHeight: 22
                radius: Tokens.rounding.small
                color: resizeArea.containsMouse || tile.resizing ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3primary, 0.6)
                visible: !tile.moving

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "open_in_full"
                    rotation: 90
                    color: Colours.palette.m3onPrimary
                    fontStyle: Tokens.font.icon.small
                }

                MouseArea {
                    id: resizeArea

                    property point press
                    property real startW
                    property real startH

                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.SizeFDiagCursor

                    onPressed: e => {
                        press = mapToItem(gridArea, e.x, e.y);
                        // From the size it has in cells, not the one it is animating through
                        startW = root.span(tile.entry.w);
                        startH = root.span(tile.entry.h);
                        tile.dragW = startW;
                        tile.dragH = startH;
                        tile.resizing = true;
                        tile.startDrag();
                    }

                    onPositionChanged: e => {
                        if (!pressed)
                            return;
                        const p = mapToItem(gridArea, e.x, e.y);
                        tile.dragW = startW + p.x - press.x;
                        tile.dragH = startH + p.y - press.y;
                    }

                    onReleased: tile.endDrag()
                    onCanceled: tile.cancelDrag()
                }
            }
        }

        // The old home page cards, each filling its tile
        Component {
            id: cardTile

            StyledRect {
                radius: Tokens.rounding.extraLarge
                color: Colours.tPalette.m3surfaceContainer
                clip: true

                Loader {
                    anchors.fill: parent

                    sourceComponent: {
                        switch (tile.tileId) {
                        case "weather":
                            return weatherCard;
                        case "clock":
                            return clockCard;
                        case "profile":
                            return profileCard;
                        case "calendar":
                            return calendarCard;
                        case "events":
                            return eventsCard;
                        case "day":
                            return dayCard;
                        case "resources":
                            return resourcesCard;
                        case "media":
                            return mediaCard;
                        }
                        return null;
                    }
                }
            }
        }

        Component {
            id: weatherCard

            Item {
                SmallWeather {}
            }
        }

        Component {
            id: clockCard

            Item {
                DateTime {
                    anchors.left: parent.left
                    anchors.right: parent.right
                }
            }
        }

        Component {
            id: profileCard

            Item {
                User {
                    screenState: root.screenState
                    facePicker: root.facePicker
                }
            }
        }

        Component {
            id: calendarCard

            Item {
                Calendar {
                    anchors.verticalCenter: parent.verticalCenter
                    screenState: root.screenState
                }
            }
        }

        Component {
            id: eventsCard

            Item {
                Events {}
            }
        }

        Component {
            id: dayCard

            Item {
                Day {}
            }
        }

        Component {
            id: resourcesCard

            Item {
                Resources {}
            }
        }

        Component {
            id: mediaCard

            Item {
                Media {
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        // A quick toggle: a click switches it, a right click opens its settings. Wide enough, it
        // says what it is and what it is doing next to the icon
        Component {
            id: toggleTile

            StyledRect {
                id: toggleRect

                readonly property string toggleId: tile.tileId.slice(7)
                readonly property bool on: QuickToggles.isOn(toggleId)
                readonly property bool available: QuickToggles.isAvailable(toggleId)
                readonly property bool wide: width >= root.span(2) - 1
                // NOTE(fork): two cells tall or more, the icon sits above the name and status, a
                // small card of its own, rather than one row lost in the middle of a tall pill
                readonly property bool tall: height >= root.span(2) - 1

                radius: on ? Tokens.rounding.extraLarge : Math.min(width, height) / 2
                color: !available ? Qt.alpha(Colours.palette.m3onSurface, 0.06) : on ? Colours.palette.m3primary : Colours.tPalette.m3surfaceContainer

                Behavior on radius {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                StateLayer {
                    color: toggleRect.on ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                    radius: toggleRect.radius
                    disabled: !toggleRect.available
                    acceptedButtons: Qt.LeftButton | Qt.RightButton

                    onClicked: e => {
                        if (e.button === Qt.RightButton) {
                            const page = QuickToggles.detailPage(toggleRect.toggleId);
                            if (page)
                                root.openDetails(page);
                        } else {
                            QuickToggles.toggle(toggleRect.toggleId);
                        }
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - Tokens.padding.medium * 2
                    visible: toggleRect.tall
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: QuickToggles.icon(toggleRect.toggleId)
                        color: toggleRect.on ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                        fill: toggleRect.on ? 1 : 0
                        fontStyle: Tokens.font.icon.builders.large.scale(1.4).build()
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: QuickToggles.name(toggleRect.toggleId)
                        color: toggleRect.on ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                        font: Tokens.font.label.large
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: QuickToggles.status(toggleRect.toggleId)
                        color: toggleRect.on ? Qt.alpha(Colours.palette.m3onPrimary, 0.8) : Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                RowLayout {
                    visible: !toggleRect.tall
                    anchors.fill: parent
                    anchors.leftMargin: toggleRect.wide ? Tokens.padding.large : 0
                    anchors.rightMargin: toggleRect.wide ? Tokens.padding.large : 0
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        Layout.alignment: toggleRect.wide ? Qt.AlignVCenter : Qt.AlignCenter
                        Layout.fillWidth: !toggleRect.wide
                        horizontalAlignment: Text.AlignHCenter
                        text: QuickToggles.icon(toggleRect.toggleId)
                        color: toggleRect.on ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                        fill: toggleRect.on ? 1 : 0
                        fontStyle: Tokens.font.icon.large
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: toggleRect.wide
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: QuickToggles.name(toggleRect.toggleId)
                            color: toggleRect.on ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                            font: Tokens.font.label.large
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: toggleRect.height >= root.cell
                            text: QuickToggles.status(toggleRect.toggleId)
                            color: toggleRect.on ? Qt.alpha(Colours.palette.m3onPrimary, 0.8) : Colours.palette.m3outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Volume or brightness, as a bar that fills from the left. Drag or scroll to change it
        Component {
            id: sliderTile

            StyledRect {
                id: sliderRect

                readonly property string kind: tile.tileId.slice(7)
                readonly property var monitor: kind === "brightness" ? Brightness.getMonitorForScreen(QsWindow.window?.screen) : null
                readonly property real maximum: kind === "volume" ? GlobalConfig.services.maxVolume : 1
                readonly property real value: kind === "volume" ? Audio.volume : (monitor?.brightness ?? 0)
                readonly property real fraction: Math.max(0, Math.min(1, value / Math.max(0.01, maximum)))
                // NOTE(fork): upright in a tile about as tall as it is wide or taller: it fills from
                // the bottom and is dragged up and down, like a fader
                readonly property bool vertical: height > width * 0.9

                function setAt(x: real, y: real): void {
                    sliderRect.set(sliderRect.vertical ? 1 - y / height : x / width);
                }

                function set(fraction: real): void {
                    const v = Math.max(0, Math.min(1, fraction)) * sliderRect.maximum;
                    if (kind === "volume")
                        Audio.setVolume(v);
                    else
                        sliderRect.monitor?.setBrightness(v);
                }

                radius: Math.min(Math.min(width, height) / 2, Tokens.rounding.extraLarge)
                color: Colours.tPalette.m3surfaceContainer
                clip: true

                StyledRect {
                    x: 0
                    y: sliderRect.vertical ? parent.height - height : 0
                    width: sliderRect.vertical ? parent.width : Math.max(parent.radius * 2, parent.width * sliderRect.fraction)
                    height: sliderRect.vertical ? Math.max(parent.radius * 2, parent.height * sliderRect.fraction) : parent.height
                    radius: parent.radius
                    color: Colours.palette.m3secondaryContainer

                    Behavior on width {
                        enabled: !sliderMouse.pressed && !sliderRect.vertical

                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    Behavior on height {
                        enabled: !sliderMouse.pressed && sliderRect.vertical

                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                MaterialIcon {
                    x: sliderRect.vertical ? (parent.width - width) / 2 : Tokens.padding.large
                    y: sliderRect.vertical ? parent.height - height - Tokens.padding.large : (parent.height - height) / 2
                    text: sliderRect.kind === "volume" ? Icons.getVolumeIcon(Audio.volume, Audio.muted) : `brightness_${Math.round(sliderRect.fraction * 6) + 1}`
                    color: Colours.palette.m3onSecondaryContainer
                    fontStyle: Tokens.font.icon.large
                }

                StyledText {
                    x: sliderRect.vertical ? (parent.width - width) / 2 : parent.width - width - Tokens.padding.large
                    y: sliderRect.vertical ? Tokens.padding.large : (parent.height - height) / 2
                    text: `${Math.round(sliderRect.fraction * 100)}%`
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.large
                }

                MouseArea {
                    id: sliderMouse

                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: e => sliderRect.setAt(e.x, e.y)

                    onPositionChanged: e => {
                        if (pressed)
                            sliderRect.setAt(e.x, e.y);
                    }

                    onWheel: e => sliderRect.set(sliderRect.fraction + (e.angleDelta.y > 0 ? 0.05 : e.angleDelta.y < 0 ? -0.05 : 0))
                }
            }
        }

        // Bluetooth, with the connected device and its battery. Clicking switches it, the arrow
        // opens its settings
        Component {
            id: bluetoothTile

            StyledRect {
                id: btRect

                readonly property bool on: QuickToggles.isOn("bluetooth")
                readonly property var device: [...Bluetooth.devices.values].find(d => d.state === BluetoothDeviceState.Connected) ?? null

                radius: Tokens.rounding.extraLarge
                color: on ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainer

                StateLayer {
                    color: btRect.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                    radius: btRect.radius
                    disabled: !QuickToggles.isAvailable("bluetooth")
                    onClicked: QuickToggles.toggle("bluetooth")
                }

                MaterialIcon {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.margins: Tokens.padding.large
                    text: QuickToggles.icon("bluetooth")
                    color: btRect.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.large
                }

                IconButton {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Tokens.padding.small
                    type: IconButton.Text
                    icon: "arrow_outward"
                    inactiveOnColour: btRect.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                    onClicked: root.openDetails("bluetooth")
                }

                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Tokens.padding.large
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Bluetooth")
                        color: btRect.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        font: Tokens.font.title.large
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true

                        text: {
                            if (!btRect.on)
                                return Tr.tr("Off");
                            if (!btRect.device)
                                return Tr.tr("Not connected");
                            const name = btRect.device.name || btRect.device.deviceName || Tr.tr("A device");
                            // TRANSLATORS: %1 = battery percentage, %2 = device name
                            return btRect.device.batteryAvailable ? Tr.tr("%1% · %2").arg(Math.round(btRect.device.battery * 100)).arg(name) : name;
                        }

                        color: btRect.on ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.75) : Colours.palette.m3outline
                        font: Tokens.font.label.medium
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // How many windows are open, with the icons of the apps behind them
        Component {
            id: activeAppsTile

            StyledRect {
                id: appsRect

                readonly property var windows: [...Hypr.toplevels.values].filter(t => t.lastIpcObject?.class)
                readonly property var classes: [...new Set(appsRect.windows.map(t => t.lastIpcObject.class))]

                radius: Math.min(height / 2, Tokens.rounding.extraLarge)
                color: Colours.tPalette.m3surfaceContainer

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.padding.large
                    anchors.rightMargin: Tokens.padding.large
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "info"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.large
                    }

                    StyledText {
                        Layout.fillWidth: true

                        text: {
                            const n = appsRect.classes.length;
                            if (n === 0)
                                return Tr.tr("No apps open");
                            // TRANSLATORS: %n = how many different apps have windows open
                            return Tr.trN("%n app is active", "%n apps are active", n);
                        }

                        color: Colours.palette.m3onSurface
                        font: Tokens.font.body.medium
                        elide: Text.ElideRight
                    }

                    Repeater {
                        model: appsRect.classes.slice(0, Math.max(0, Math.floor((appsRect.width - root.span(3)) / 30)))

                        IconImage {
                            required property string modelData

                            implicitSize: 22
                            source: Icons.getAppIcon(modelData, "application-x-executable")
                        }
                    }
                }
            }
        }

        // Edit, settings, lock and the power menu, as a little square of buttons
        Component {
            id: shortcutsTile

            StyledRect {
                id: shortcutsRect

                readonly property bool oneRow: height < root.span(2) - 1

                radius: Tokens.rounding.extraLarge
                color: Colours.tPalette.m3surfaceContainer

                GridLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.small
                    columns: shortcutsRect.oneRow ? 4 : 2
                    rowSpacing: Tokens.spacing.small
                    columnSpacing: Tokens.spacing.small

                    Repeater {
                        model: [
                            {
                                icon: "edit",
                                action: () => root.editing = true
                            },
                            {
                                icon: "settings",
                                action: () => root.openDetails("")
                            },
                            {
                                icon: "lock",
                                action: () => {
                                    root.screenState.dashboard = false;
                                    ShellState.lockSession();
                                }
                            },
                            {
                                icon: "power_settings_new",
                                action: () => {
                                    root.screenState.dashboard = false;
                                    root.screenState.session = true;
                                }
                            }
                        ]

                        StyledRect {
                            id: shortcut

                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Math.min(height, width) / 2
                            color: shortcut.index === 0 ? Colours.palette.m3secondaryContainer : Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

                            StateLayer {
                                radius: shortcut.radius
                                color: Colours.palette.m3onSurface
                                onClicked: shortcut.modelData.action()
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: shortcut.modelData.icon
                                color: shortcut.index === 0 ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                fontStyle: Tokens.font.icon.medium
                            }
                        }
                    }
                }
            }
        }
    }

    // One of the tray's groups: a header that opens it, and the tiles in it that aren't on the grid
    // One tile in the tray: drag it onto the grid, or tap it to drop it in the first free spot
    component TrayTile: StyledRect {
        id: trayTile

        required property string modelData
        readonly property var info: DashTiles.info(modelData)
        readonly property bool dragging: root.newId === modelData

        implicitWidth: 104
        implicitHeight: 76
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainer
        opacity: dragging ? 0.4 : 1
        scale: trayMouse.pressed && !dragging ? 0.95 : 1

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        ColumnLayout {
            anchors.centerIn: parent
            width: parent.width - Tokens.padding.medium * 2
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: trayTile.info.icon
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: trayTile.info.name
                elide: Text.ElideRight
                font: Tokens.font.label.medium
            }
        }

        MouseArea {
            id: trayMouse

            property point press

            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: root.newId ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: e => press = Qt.point(e.x, e.y)

            onPositionChanged: e => {
                if (!pressed)
                    return;
                const p = mapToItem(root, e.x, e.y);
                if (!root.newId) {
                    if (Math.hypot(e.x - press.x, e.y - press.y) < 6)
                        return;
                    root.startNew(trayTile.modelData, p, Qt.point(press.x / width, press.y / height));
                }
                root.newPos = p;
            }

            onReleased: {
                if (root.newId)
                    root.dropNew();
                else
                    root.addTile(trayTile.modelData);
            }

            onCanceled: root.newId = ""
        }
    }
}
