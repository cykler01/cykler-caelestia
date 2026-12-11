pragma ComponentBehavior: Bound

import "../../utils/widgetgrid.js" as WidgetGrid
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.utils
import qs.modules.background.widgets

// Glass widget cards laid out on a snapping grid that covers the desktop. Which cards show and the cell each one
// sits in come from background.desktopWidgets; cards that haven't been placed by hand flow in from a corner.
Item {
    id: root

    required property Item wallpaper
    // The screen's own state, which carries whether the layout is being rearranged
    property var screenState
    // How far the bar band's centre sits from the screen's own, so anything that should line up with the notch
    // (which centres on the band, not the screen) can be shifted by it
    property real notchOffset: 0
    // Whether the desktop is actually uncovered. Holding a card to rearrange is only offered then:
    // with windows over it there is no desktop to press on, and the cards are faded out anyway
    property bool deskClear: true
    // NOTE(fork): the desktop is inside the desktop editor's card (see DeskEditor.qml). The editor's
    // toolbar does what the floating Add/Done pills do, so those stay away, and the picker is shown in
    // the editor's drawer rather than over a desktop drawn at a fraction of its size
    property bool framed
    property Item pickerHost: null

    // NOTE(fork): the surfaces a card can wear, in the order the palette button on its handle cycles
    // them (see modules/background/DesktopCard.qml for what each one draws)
    readonly property var surfaceStyles: ["glass", "blur", "frosted", "material", "clear"]

    // NOTE(fork): set by the desk editor while one of its panel pages (dashboard, utilities, ...) is
    // up: the cards are left as they are, neither rearranged nor pressed, so nothing is changed on
    // the desktop by clicking about under the panel being customised
    property bool editPaused
    readonly property bool editMode: (screenState?.widgetEdit ?? false) && !editPaused

    enabled: !editPaused
    // The cards take the hold themselves while the layout is settled; once rearranging, the drag
    // handles are over them and holding one means dragging it
    readonly property bool holdToRearrange: !root.editMode && root.deskClear

    // Which card is being dragged in move mode (the entry it shows), where the pointer is within it, and where it
    // would land. Keyed by entry rather than by kind, since the same widget can be on the desktop twice
    property int heldIndex: -1
    property point pointer
    property point grab
    property int dropCol: -1
    property int dropRow: -1
    property bool dropValid: true
    // The card that is following the pointer rather than its cell. Set before heldIndex when a card
    // is picked up and cleared before it when it is put down, so a card's position Behavior is already
    // off when it starts tracking the pointer and already back on when it is let go: the drop then
    // glides into the cell instead of snapping (see WidgetCard.qml)
    property int liftedIndex: -1
    // Whether the landing spot is on screen and should glide between cells, rather than jumping in
    // from wherever the last drag left it
    property bool dropShown

    // The sticky note being typed into, if any. A press anywhere else on the desktop puts it down
    // (see noteCatcher below): the surface keeps the keyboard while a note is open, so clicking off
    // it would otherwise leave the caret blinking in it
    property Item noteEditor: null

    // Set while a card needs the keyboard, which is only while a note is being typed into. The
    // background surface asks for keyboard focus only for as long as that is so (see
    // modules/background/Background.qml), since there is nothing else out on the desktop to type into
    property bool wantsKeyboard
    // The widget picker is open over the desktop, from the button in the rearrange bar
    property bool addingWidget
    // The entry whose style is being changed, from the brush on its card, or -1. The same picker
    // does both jobs: adding one of every style there is, or swapping the style of one already out
    property int stylingIndex: -1

    readonly property var widgetConfig: GlobalConfig.background.desktopWidgets
    readonly property int gridCols: Math.floor(width / WidgetGrid.unit)
    readonly property int gridRows: Math.floor(height / WidgetGrid.unit)
    // Every node's enabled/col/row is read here so the layout is worked out again whenever one changes
    readonly property var placements: {
        // NOTE(fork): held still while a change made of several writes goes in (see endResize), so
        // the cards don't jump through the half-written layouts in between
        if (root.layoutFrozen)
            return root.frozenPlacements;
        const entries = widgetConfig.entries.values;
        for (const e of entries)
            void [e.enabled, e.col, e.row, e.right, e.type, e.w, e.h];
        // The variant decides how many squares the card takes. The heights go in alongside the entries rather than
        // into copies of them: entries.values hands out the config nodes themselves, and copying those into plain
        // objects loses every property the layout needs
        // NOTE(fork): a card resized by hand takes its own size instead (see resizeCorner)
        const heights = entries.map(e => WidgetCatalog.entryHeight(e.id, e.type, e.h));
        const widths = entries.map(e => WidgetCatalog.entryWidth(e.id, e.type, e.w));
        const out = WidgetGrid.place(entries, gridCols, gridRows, widgetConfig.columns, widgetConfig.position, heights, widths);
        // A resized card is held to exactly its size, rather than growing to whatever its content asks
        out.forEach((p, i) => p.sized = entries[i].w > 0 || entries[i].h > 0);
        return out;
    }

    // The cards on screen, in entry order. Derived rather than kept in step by hand: adding, removing or turning
    // a widget off is one config write, and this simply reads the result. Every card looks its own cell up in
    // `placements`, so rebuilding the list never hands a card the wrong widget
    readonly property var shownEntries: placements.filter(p => p.enabled).map(p => ({
            // Portfolio is a stocks style, but has its own delegate and config is still keyed by the style
            widgetId: p.id === "stocks" && p.type === "portfolio" ? "portfolio" : p.id,
            entryIndex: p.index
        }))

    // NOTE(fork): the cards' top edges, for the snow plugin to settle on (see Snow.qml). Read from the
    // placements rather than the cards themselves, so the snow lands where a card sits rather than
    // where it is gliding to. The key changes whenever a card moves or resizes, which is what clears
    // the snow off a card that has been put somewhere else
    // A clear card has no top edge to speak of, so nothing settles on it
    readonly property var snowLedges: placements.filter(p => p.enabled && surfaceStyleFor(p.index) !== "clear").map(p => ({
                key: `${p.index}:${p.col}:${p.row}:${p.w}`,
                x: p.col * WidgetGrid.unit,
                y: p.row * WidgetGrid.unit,
                w: p.w * WidgetGrid.unit - WidgetGrid.gap
            }))
    // While cards are being picked up and moved, nothing should be resting on them
    readonly property bool snowPaused: editMode || heldIndex >= 0

    function slotFor(index: int): var {
        if (index === resizingIndex && resizeRect && placements[index])
            return Object.assign({}, placements[index], resizeRect, {
                sized: true
            });
        return placements[index] ?? ({
                col: 0,
                row: 0,
                w: WidgetGrid.cardCells,
                h: 5,
                type: "",
                index: -1
            });
    }

    function placementOf(index: int): var {
        return placements[index] ?? null;
    }

    // Where the held card sits relative to the pointer, so it doesn't jump under it
    function beginDrag(index: int, atX: real, atY: real): void {
        const p = placementOf(index);
        if (!p)
            return;

        liftedIndex = index;
        grab = Qt.point(atX - p.col * WidgetGrid.unit, atY - p.row * WidgetGrid.unit);
        pointer = Qt.point(atX, atY);
        heldIndex = index;
        updateDrop();
        dropShown = true;
    }

    function updateDrop(): void {
        const p = placementOf(heldIndex);
        if (!p)
            return;

        dropCol = Math.max(0, Math.min(gridCols - p.w, Math.round((pointer.x - grab.x) / WidgetGrid.unit)));
        dropRow = Math.max(0, Math.min(gridRows - p.h, Math.round((pointer.y - grab.y) / WidgetGrid.unit)));
        dropValid = !WidgetGrid.collides(placements, heldIndex, dropCol, dropRow, p.w, p.h);
    }

    function dragTo(atX: real, atY: real): void {
        if (heldIndex < 0)
            return;

        pointer = Qt.point(atX, atY);
        updateDrop();
    }

    // Drops the card, pinning every other card where it is now so nothing shifts once the layout
    // stops flowing into place
    function endDrag(): void {
        const index = heldIndex;
        if (index < 0)
            return;

        const col = dropCol;
        const row = dropRow;
        const valid = dropValid;
        dropShown = false;
        liftedIndex = -1;
        heldIndex = -1;

        if (!valid)
            return;

        pinAll(index, col, row);
    }

    // Writes where every card is now into its entry, so nothing shifts once the layout stops flowing
    // into place; the card at `index`, if any, goes to (col, row) instead
    function pinAll(index: int, col: int, row: int): void {
        const cells = placements.map(p => ({
                    index: p.index,
                    enabled: p.enabled,
                    w: p.w,
                    col: p.col,
                    row: p.row
                }));
        const moved = cells.find(c => c.index === index);
        if (moved) {
            moved.col = col;
            moved.row = row;
        }

        const entries = widgetConfig.entries;
        cells.forEach(cell => {
            const entry = entries.at(cell.index);
            if (!cell.enabled || !entry)
                return;

            const anchor = WidgetGrid.anchor(cell.col, cell.w, gridCols);
            entry.col = anchor.col;
            entry.row = cell.row;
            entry.right = anchor.right;
        });
    }

    // NOTE(fork): dragging a card's corner to resize it, stretching or squeezing it from its style's
    // own size within bounds (WidgetCatalog.boundsFor). The size is only a preview while the corner is
    // held (slotFor hands it to the card and its handle) and is written on release: writing as it went
    // rebuilt the handles, and the corner being dragged with them, after the first cell. A size that
    // would run into another card or off the grid is skipped rather than shoving the rest about
    property int resizingIndex: -1
    property var resizeRect: null
    property bool layoutFrozen
    property var frozenPlacements: []

    // The cards' real heights, which can be more than their cells when content asks for it, so the
    // handles (and the corners on them) cover the card that is actually there
    property var cardHeights: ({})

    function reportHeight(index: int, h: real): void {
        if (index < 0 || cardHeights[index] === h)
            return;
        const next = Object.assign({}, cardHeights);
        next[index] = h;
        cardHeights = next;
    }

    function beginResize(index: int): void {
        const p = placementOf(index);
        if (!p)
            return;
        resizingIndex = index;
        resizeRect = {
            col: p.col,
            row: p.row,
            w: p.w,
            h: p.h
        };
    }

    // sx/sy: which corner, -1 for left/top and 1 for right/bottom. px/py: the pointer, on this item
    function resizeCorner(index: int, sx: int, sy: int, px: real, py: real): void {
        const p = placementOf(index);
        if (!p || resizingIndex !== index)
            return;
        const b = WidgetCatalog.boundsFor(p.id, p.type);
        let left = p.col;
        let right = p.col + p.w;
        let top = p.row;
        let bottom = p.row + p.h;
        const cx = Math.round(px / WidgetGrid.unit);
        const cy = Math.round(py / WidgetGrid.unit);
        if (sx > 0)
            right = Math.max(left + b.minW, Math.min(left + b.maxW, gridCols, cx));
        else
            left = Math.min(right - b.minW, Math.max(right - b.maxW, 0, cx));
        if (sy > 0)
            bottom = Math.max(top + b.minH, Math.min(top + b.maxH, gridRows, cy));
        else
            top = Math.min(bottom - b.minH, Math.max(bottom - b.maxH, 0, cy));

        const next = {
            col: left,
            row: top,
            w: right - left,
            h: bottom - top
        };
        const cur = resizeRect;
        if (cur && cur.col === next.col && cur.row === next.row && cur.w === next.w && cur.h === next.h)
            return;
        if (WidgetGrid.collides(placements, index, next.col, next.row, next.w, next.h))
            return;
        resizeRect = next;
    }

    function endResize(): void {
        const index = resizingIndex;
        const r = resizeRect;
        const p = placementOf(index);
        const entry = widgetConfig.entries.at(index);
        if (p && r && entry && !(r.col === p.col && r.row === p.row && r.w === p.w && r.h === p.h)) {
            // All of it goes in as one: the layout is held as it is until every write is done, and
            // the card keeps showing its new size until the layout has it too
            frozenPlacements = placements;
            layoutFrozen = true;
            // Everything else stays where it is, so nothing flowing re-flows round the new size
            pinAll(index, r.col, r.row);
            const anchor = WidgetGrid.anchor(r.col, r.w, gridCols);
            entry.col = anchor.col;
            entry.right = anchor.right;
            entry.row = r.row;
            const own = r.w === WidgetCatalog.widthFor(p.id, p.type) && r.h === WidgetCatalog.heightFor(p.id, p.type);
            entry.w = own ? 0 : r.w;
            entry.h = own ? 0 : r.h;
            layoutFrozen = false;
        }
        resizingIndex = -1;
        resizeRect = null;
    }

    // NOTE(fork): a widget being dragged in from the picker (AddWidgetSheet, in the desk editor). Its
    // footprint, while it is over the desktop; the landing spot the move drag uses shows where it
    // would go. Positions come in scene coordinates, so the editor shrinking the desktop is allowed for
    property var incoming: null

    // NOTE(fork): `cells` is how tall the picker measured the card to be (see WidgetPreview.qml's
    // effectiveCells), which is the height it really takes once dropped when its content needs more
    // than the catalog gives it; the catalog's height is used when the picker has not measured it yet
    function dragIncoming(kind: string, type: string, scenePos: point, cells: int): bool {
        const p = root.mapFromItem(null, scenePos.x, scenePos.y);
        if (p.x < 0 || p.y < 0 || p.x >= width || p.y >= height) {
            cancelIncoming();
            return false;
        }

        const w = Math.min(gridCols, WidgetCatalog.widthFor(kind, type));
        const h = Math.min(gridRows, Math.max(WidgetCatalog.heightFor(kind, type), cells ?? 0));
        incoming = {
            w,
            h
        };
        dropCol = Math.max(0, Math.min(gridCols - w, Math.round(p.x / WidgetGrid.unit - w / 2)));
        dropRow = Math.max(0, Math.min(gridRows - h, Math.round(p.y / WidgetGrid.unit - h / 2)));
        dropValid = !WidgetGrid.collides(placements, -1, dropCol, dropRow, w, h);
        dropShown = true;
        return true;
    }

    // How far the desktop is drawn zoomed out right now (the desk editor shrinks it into a card)
    function sceneZoom(): real {
        const a = root.mapToItem(null, 0, 0);
        const b = root.mapToItem(null, 100, 0);
        return (b.x - a.x) / 100;
    }

    function cancelIncoming(): void {
        if (incoming === null)
            return;
        incoming = null;
        dropShown = false;
    }

    // Adds the widget where its landing spot is, if there is room there. Every card already out is
    // pinned where it is first, so the new one going in doesn't push the rest about
    function dropIncoming(kind: string, type: string): bool {
        const w = incoming?.w ?? 0;
        const col = dropCol;
        const row = dropRow;
        const ok = incoming !== null && dropShown && dropValid;
        cancelIncoming();
        if (!ok)
            return false;

        pinAll(-1, 0, 0);
        const anchor = WidgetGrid.anchor(col, w, gridCols);
        widgetConfig.entries.insert({
            id: kind,
            type: type,
            enabled: true,
            col: anchor.col,
            row: row,
            right: anchor.right
        });
        return true;
    }

    // NOTE(fork): which surface a card wears: its own if it has one, the desktop's default otherwise
    function surfaceStyleFor(index: int): string {
        const own = widgetConfig.entries.at(index)?.style ?? "";
        return own !== "" ? own : widgetConfig.surfaceStyle;
    }

    // One press of the palette button on a card's handle: the next surface after the one it is wearing
    // now, so a card following the default starts from what it actually shows rather than from glass
    function cycleSurfaceStyle(index: int): void {
        const entry = widgetConfig.entries.at(index);
        if (!entry)
            return;

        const current = root.surfaceStyleFor(index);
        entry.style = root.surfaceStyles[(root.surfaceStyles.indexOf(current) + 1) % root.surfaceStyles.length];
    }

    // The surface only gets the keyboard while rearranging, so the focus has to be taken then
    onEditModeChanged: {
        if (editMode)
            forceActiveFocus();
        else {
            root.addingWidget = false;
            root.stylingIndex = -1;
            root.endDrag();
        }
    }

    // The picker takes the keyboard for itself while it is up, for its own Escape
    focus: editMode && !root.addingWidget && root.stylingIndex < 0

    Keys.onEscapePressed: {
        if (screenState)
            screenState.widgetEdit = false;
    }

    // How far the rearrange overlays are in. The mode is entered by holding a card, and everything it
    // draws - the grid, the drag handles, the two buttons - used to appear on a single frame, so this is
    // what they are brought in and out with instead. It sits on an item of its own, and is a plain
    // property rather than a readonly one: under Qt 6.12 a Behavior on either the root's own property or
    // on a readonly one segfaults the shell the moment it starts, and both were tried here first
    Item {
        id: reveal

        property real progress: root.editMode ? 1 : 0

        Behavior on progress {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.modules.background.desktopwidgets"
        defaultLogLevel: LoggingCategory.Warning
    }

    Repeater {
        model: root.shownEntries

        DelegateChooser {
            role: "widgetId"

            DelegateChoice {
                roleValue: "calendar"
                delegate: CalendarCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "day"
                delegate: DayCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "events"
                delegate: EventsCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "clock"
                delegate: ClockCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "weather"
                delegate: WeatherCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "pomodoro"
                delegate: FocusCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "resources"
                delegate: SystemCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "network"
                delegate: NetworkCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "media"
                delegate: MediaCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "lyrics"
                delegate: LyricsCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "claude"
                delegate: ClaudeLimitsCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "shelf"
                delegate: ShelfCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "builds"
                delegate: BuildsCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "battery"
                delegate: BatteryCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "bluetooth"
                delegate: BluetoothBatteryCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "fetch"
                delegate: FetchCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "visualiser"
                delegate: VisualiserCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "sticky"
                delegate: StickyCard {
                    gridHost: root
                    onKeyboardWanted: wanted => root.wantsKeyboard = wanted
                }
            }
            DelegateChoice {
                roleValue: "photo"
                delegate: PhotoCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "github"
                delegate: ContributionsCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "stocks"
                delegate: StockCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "portfolio"
                delegate: PortfolioCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "progress"
                delegate: ProgressCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "todo"
                delegate: TodoCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "glance"
                delegate: GlanceCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "search"
                delegate: SearchCard {
                    gridHost: root
                    onKeyboardWanted: wanted => root.wantsKeyboard = wanted
                }
            }
            DelegateChoice {
                roleValue: "sun"
                delegate: SunCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "christmas"
                delegate: ChristmasCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "palette"
                delegate: PaletteCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "shortcuts"
                delegate: ShortcutsCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "toggles"
                delegate: TogglesCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "timer"
                delegate: TimersCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "games"
                delegate: GamesCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "thermal"
                delegate: ThermalCard {
                    gridHost: root
                }
            }
            DelegateChoice {
                roleValue: "phone"
                delegate: PhoneCard {
                    gridHost: root
                }
            }
        }
    }

    // The grid the cards snap to, under everything, only while the layout is being rearranged
    Canvas {
        anchors.fill: parent
        z: -1
        visible: reveal.progress > 0
        opacity: reveal.progress
        // Settles in from a touch larger, so the grid reads as coming down onto the desktop
        scale: 1.015 - 0.015 * reveal.progress

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.strokeStyle = Qt.alpha(Colours.palette.m3outline, 0.3);
            ctx.lineWidth = 1;
            ctx.beginPath();
            for (let x = WidgetGrid.unit; x < width; x += WidgetGrid.unit) {
                ctx.moveTo(x + 0.5, 0);
                ctx.lineTo(x + 0.5, height);
            }
            for (let y = WidgetGrid.unit; y < height; y += WidgetGrid.unit) {
                ctx.moveTo(0, y + 0.5);
                ctx.lineTo(width, y + 0.5);
            }
            ctx.stroke();
        }

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: {
            if (visible)
                requestPaint();
        }
    }

    // Where the held card would land: tinted when it fits, red when it would sit on another card
    StyledRect {
        id: landing

        readonly property var held: root.heldIndex >= 0 ? root.placementOf(root.heldIndex) : root.incoming

        z: 2
        visible: held !== null
        x: root.dropCol * WidgetGrid.unit
        y: root.dropRow * WidgetGrid.unit
        width: (held?.w ?? 0) * WidgetGrid.unit - WidgetGrid.gap
        height: (held?.h ?? 0) * WidgetGrid.unit - WidgetGrid.gap
        radius: Tokens.rounding.extraLarge
        color: root.dropValid ? Colours.palette.m3primary : Colours.palette.m3error
        border.width: 2
        border.color: Qt.alpha(root.dropValid ? Colours.palette.m3primary : Colours.palette.m3error, 0.6)
        opacity: root.dropShown ? 0.22 : 0

        // Glides from cell to cell as the card is dragged over them, rather than ticking across
        Behavior on x {
            enabled: root.dropShown

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on y {
            enabled: root.dropShown

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on color {
            CAnim {}
        }
    }

    // A clear handle over each card, since the cards themselves are for reading rather than grabbing.
    // NOTE(fork): only built while rearranging (and while fading in and out with the grid). Kept in
    // the tree all the time, every handle and its four resize corners was thrown away and built
    // again whenever the layout was worked out afresh, a few times a second, for nothing on screen
    Repeater {
        model: reveal.progress > 0 ? root.placements : []

        Item {
            id: handle

            required property var modelData

            // NOTE(fork): the handle rides along with the card it belongs to. It used to sit at the
            // cell the layout has on file, so the moment a card was picked up the card went with the
            // pointer and its cross stayed behind on the old cell - a cross for a card that was no
            // longer under it. The card reads the same two numbers for its own position while held
            // (see WidgetCard.qml), so both move as one thing
            readonly property bool held: root.heldIndex === modelData.index
            // Moves exactly as the card under it does (see WidgetCard.qml), so the two stay one thing
            readonly property bool glides: root.editMode && root.liftedIndex !== modelData.index
            // Eases with the card while a corner is dragged (see `sizing` in WidgetCard.qml)
            readonly property bool sizing: root.resizingIndex === modelData.index

            enabled: root.editMode
            opacity: reveal.progress
            visible: modelData.enabled && reveal.progress > 0
            // Over the card being dragged, which lifts itself above the rest, so the cross stays in
            // sight on the card it belongs to rather than passing under it
            z: handle.held ? 5 : 3
            // NOTE(fork): the size being dragged out while a corner is held, and the card's real
            // height otherwise (see resizeCorner, reportHeight)
            readonly property var slot: root.resizingIndex === modelData.index ? root.slotFor(modelData.index) : modelData

            x: handle.held ? root.pointer.x - root.grab.x : slot.col * WidgetGrid.unit
            y: handle.held ? root.pointer.y - root.grab.y : slot.row * WidgetGrid.unit
            width: slot.w * WidgetGrid.unit - WidgetGrid.gap
            height: root.resizingIndex === modelData.index ? slot.h * WidgetGrid.unit - WidgetGrid.gap : root.cardHeights[modelData.index] ?? slot.h * WidgetGrid.unit - WidgetGrid.gap
            scale: handle.held ? WidgetGrid.liftScale : 1

            Behavior on x {
                enabled: handle.glides

                Anim {
                    type: handle.sizing ? Anim.FastSpatial : Anim.DefaultSpatial
                }
            }

            Behavior on y {
                enabled: handle.glides

                Anim {
                    type: handle.sizing ? Anim.FastSpatial : Anim.DefaultSpatial
                }
            }

            Behavior on width {
                enabled: handle.sizing

                Anim {
                    type: Anim.FastSpatial
                }
            }

            Behavior on height {
                enabled: handle.sizing

                Anim {
                    type: Anim.FastSpatial
                }
            }

            Behavior on scale {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.ClosedHandCursor

                onPressed: mouse => {
                    const p = mapToItem(root, mouse.x, mouse.y);
                    root.beginDrag(parent.modelData.index, p.x, p.y);
                }

                onPositionChanged: mouse => {
                    const p = mapToItem(root, mouse.x, mouse.y);
                    root.dragTo(p.x, p.y);
                }

                onReleased: root.endDrag()
                onCanceled: root.endDrag()
            }

            // NOTE(fork): a corner on each corner of the card, to drag to resize it (resizeCorner).
            // Double-click one to put the style's own size back
            Repeater {
                model: [[-1, -1], [1, -1], [-1, 1], [1, 1]]

                ResizeCorner {
                    required property var modelData

                    sx: modelData[0]
                    sy: modelData[1]
                    index: handle.modelData.index
                    shown: !handle.held && reveal.progress > 0
                }
            }

            // NOTE(fork): what can be done to a card from the desktop itself, rather than going back
            // through the settings for it: take it off, and change which style of it is showing.
            // Declared after the press that fills the card so these are what the pointer hits, and
            // both write exactly what the settings page writes, so the rest of the layout closes up
            // or re-flows behind them. Inset far enough that the circles sit inside the card's corner
            // curve instead of cutting across it
            Row {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.extraSmall
                // Pop out of the corner as the mode comes in, a beat behind the grid
                transformOrigin: Item.TopLeft
                scale: 0.5 + 0.5 * Math.max(0, Math.min(1, reveal.progress * 1.6 - 0.6))

                // The one thing here that throws something away, so it wears the error colour
                HandleButton {
                    icon: "close"
                    fill: Colours.palette.m3error
                    ink: Colours.palette.m3onError
                    onActivated: root.widgetConfig.entries.remove(handle.modelData.index)
                }

                // Only where there is another style to change to
                HandleButton {
                    icon: "style"
                    fill: Colours.palette.m3secondaryContainer
                    ink: Colours.palette.m3onSecondaryContainer
                    visible: WidgetCatalog.typesFor(handle.modelData.id).length > 1
                    onActivated: root.stylingIndex = handle.modelData.index
                }

                // NOTE(fork): the card's own surface, cycled in place. Which glass a card wears is a
                // matter of taste and the card is the only place the choice means anything, so it is
                // made here as well as being settable as a default in the settings. Cards too narrow
                // for a third button keep the default
                HandleButton {
                    icon: "palette"
                    fill: Colours.palette.m3tertiaryContainer
                    ink: Colours.palette.m3onTertiaryContainer
                    visible: handle.modelData.w >= 3
                    onActivated: root.cycleSurfaceStyle(handle.modelData.index)
                }
            }
        }
    }

    // Adding a widget and arranging them are the same job, so the picker is here rather than only in
    // the settings. Leaving the mode needs no saving: the layout is written on each drop
    RowLayout {
        id: editBar

        // The distance it slides in from, read here rather than inside the Translate below: a
        // transform is not an item, so Tokens has no screen to resolve against in one
        readonly property real dropIn: Tokens.spacing.medium

        z: 5

        // In and out with the grid, and dropping the last few pixels into place, so the mode reads as
        // one thing coming up rather than a jump plus two buttons arriving separately
        opacity: reveal.progress
        visible: reveal.progress > 0 && !root.framed
        enabled: root.editMode && !root.framed
        transform: Translate {
            y: -editBar.dropIn * (1 - reveal.progress)
        }
        anchors.horizontalCenter: parent.horizontalCenter
        // Under the notch rather than under the middle of the screen, since those are not the same place
        anchors.horizontalCenterOffset: root.notchOffset
        anchors.top: parent.top
        anchors.topMargin: WidgetGrid.margin * WidgetGrid.unit
        spacing: Tokens.spacing.small

        Pill {
            icon: "add"
            text: Tr.tr("Add widget")
            fill: Colours.palette.m3secondaryContainer
            ink: Colours.palette.m3onSecondaryContainer
            onActivated: root.addingWidget = true
        }

        Pill {
            icon: "check"
            text: Tr.tr("Done")
            fill: Colours.palette.m3primary
            ink: Colours.palette.m3onPrimary
            onActivated: root.screenState.widgetEdit = false
        }
    }

    // Put an open sticky note down when the desktop is pressed anywhere else. Over everything, but it
    // never keeps the press: it is handed straight on to whatever is under it, so the click that
    // closes the note still lands on the card, button or wallpaper it was meant for
    MouseArea {
        id: noteCatcher

        anchors.fill: parent
        z: 100
        enabled: root.noteEditor !== null
        acceptedButtons: Qt.AllButtons

        onPressed: mouse => {
            const note = root.noteEditor;
            if (note) {
                const p = mapToItem(note, mouse.x, mouse.y);
                if (!note.contains(p))
                    note.stopEditing();
            }
            mouse.accepted = false;
        }
    }

    // Only built while it is open: the tiles are live widgets, and an idle picker should not be
    // running a forecast and a CPU reading behind the desktop
    Loader {
        id: picker

        readonly property var styling: root.stylingIndex >= 0 ? root.placementOf(root.stylingIndex) : null

        parent: root.framed && root.pickerHost ? root.pickerHost : root
        anchors.fill: parent
        z: 6
        active: root.editMode && (root.addingWidget || root.stylingIndex >= 0)

        sourceComponent: AddWidgetSheet {
            embedded: root.framed && root.pickerHost !== null
            desk: root
            entryIndex: root.stylingIndex
            entryKind: picker.styling?.id ?? ""
            entryType: picker.styling?.type ?? ""
            onClosed: {
                root.addingWidget = false;
                root.stylingIndex = -1;
            }
        }
    }

    // One round button on a card's handle, for the things that can be done to the card itself
    component HandleButton: StyledRect {
        id: button

        required property string icon
        required property color fill
        required property color ink

        signal activated

        implicitWidth: buttonLabel.implicitHeight + Tokens.padding.extraSmall * 2
        implicitHeight: implicitWidth
        radius: Tokens.rounding.full
        color: button.fill

        MaterialIcon {
            id: buttonLabel

            anchors.centerIn: parent
            text: button.icon
            color: button.ink
            fontStyle: Tokens.font.icon.small
        }

        StateLayer {
            radius: button.radius
            color: button.ink
            onClicked: button.activated()
        }
    }

    component Pill: StyledRect {
        id: pill

        required property string icon
        required property string text
        required property color fill
        required property color ink

        signal activated

        implicitWidth: pillRow.implicitWidth + Tokens.padding.large * 2
        implicitHeight: pillRow.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: pill.fill

        RowLayout {
            id: pillRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: pill.icon
                color: pill.ink
                fontStyle: Tokens.font.icon.small
            }

            StyledText {
                text: pill.text
                color: pill.ink
                font: Tokens.font.label.medium
            }
        }

        StateLayer {
            radius: parent.radius
            color: pill.ink
            onClicked: pill.activated()
        }
    }

    // A corner bracket that resizes the card it sits on from that corner
    component ResizeCorner: Item {
        id: corner

        property int sx
        property int sy
        property int index
        property bool shown
        readonly property bool active: cornerMouse.pressed || cornerMouse.containsMouse
        readonly property real arm: 14
        readonly property real thick: 4

        x: sx < 0 ? -6 : (parent?.width ?? 0) - width + 6
        y: sy < 0 ? -6 : (parent?.height ?? 0) - height + 6
        z: 2
        width: 26
        height: 26
        visible: shown
        opacity: active ? 1 : 0.75

        // The bracket: two short bars meeting in the corner
        Rectangle {
            x: corner.sx < 0 ? 4 : corner.width - 4 - corner.arm
            y: corner.sy < 0 ? 4 : corner.height - 4 - corner.thick
            width: corner.arm
            height: corner.thick
            radius: corner.thick / 2
            color: corner.active ? Colours.palette.m3primary : Colours.palette.m3onSurface
        }

        Rectangle {
            x: corner.sx < 0 ? 4 : corner.width - 4 - corner.thick
            y: corner.sy < 0 ? 4 : corner.height - 4 - corner.arm
            width: corner.thick
            height: corner.arm
            radius: corner.thick / 2
            color: corner.active ? Colours.palette.m3primary : Colours.palette.m3onSurface
        }

        MouseArea {
            id: cornerMouse

            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: corner.sx === corner.sy ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor

            onPressed: root.beginResize(corner.index)
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                const p = mapToItem(root, mouse.x, mouse.y);
                root.resizeCorner(corner.index, corner.sx, corner.sy, p.x, p.y);
            }
            onReleased: root.endResize()
            onCanceled: root.endResize()
            onDoubleClicked: {
                const entry = root.widgetConfig.entries.at(corner.index);
                if (entry) {
                    entry.w = 0;
                    entry.h = 0;
                }
            }
        }
    }
}
