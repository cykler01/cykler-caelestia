pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.bar.popouts as BarPopouts

StyledRect {
    id: root

    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts

    // NOTE(fork): the toggles are placed by hand rather than by rows of ButtonRow, so they can move
    // about without being rebuilt. Each one keeps its delegate for as long as it is in the card and
    // just slides to wherever `slots` says it goes.
    //
    // Holding a toggle picks it up: it follows the pointer, and as it goes over another toggle it
    // takes that one's place while the rest slide along. Letting go drops it into its new spot and
    // saves the order. A hold that is let go without moving opens the settings page behind the toggle.
    //
    // Once something has been moved the card stays in arranging mode until Done (or the panel
    // closing): every toggle shows a grip on its right edge, and dragging one makes the toggle wider
    // or narrower a column at a time, the others reflowing around it. A tray underneath holds the
    // toggles that aren't shown: tap one to add it, or drag a toggle down into it to hide it
    property bool arranging
    property string heldId
    property bool heldMoved
    property point grabOffset
    property point heldPos
    property string landingId
    property string swapGuard
    property var dragOrder: null
    property string resizeId
    property real resizeFromX
    property int resizeFromSpan
    property var spanOverride: ({})
    property var morph: ({})
    property bool overTray

    // Every toggle the card knows, for the tray of hidden ones
    readonly property var toggleInfo: ({
            wifi: ["wifi", Tr.tr("Wi-Fi")],
            bluetooth: ["bluetooth", Tr.tr("Bluetooth")],
            mic: ["mic", Tr.tr("Microphone")],
            timer: ["timer", Tr.tr("Timer")],
            settings: ["settings", Tr.tr("Settings")],
            lock: ["lock", Tr.tr("Lock")],
            gameMode: ["gamepad", Tr.tr("Game mode")],
            keepAwake: ["coffee", Tr.tr("Keep awake")],
            floatWs: ["select_window", Tr.tr("Floating workspace")],
            floatAll: ["filter_none", Tr.tr("Floating everywhere")],
            wallpaperPlaying: ["smart_display", Tr.tr("Live wallpaper")],
            dnd: ["notifications_off", Tr.tr("Do not disturb")],
            // NOTE(fork): the card had a night light toggle but never offered it here, so it could
            // only be switched on from Nexus
            nightLight: ["bedtime", Tr.tr("Night light")],
            darkMode: ["dark_mode", Tr.tr("Dark mode")],
            vpn: ["vpn_key", Tr.tr("VPN")],
            webcam: ["videocam", Tr.tr("Webcam mirror")]
        })
    readonly property var hiddenIds: Object.keys(toggleInfo).filter(id => (id !== "webcam" || GlobalConfig.plugins.webcam.enabled) && !configToggles.some(t => t.id === id) && (id !== "vpn" || GlobalConfig.utilities.vpn.selectedProvider.length > 0))

    function showToggle(id: string): void {
        const list = GlobalConfig.utilities.quickToggles;
        for (let i = 0; i < list.count; i++) {
            if (list.at(i).id === id) {
                list.at(i).enabled = true;
                return;
            }
        }
        list.insert({
            id: id,
            enabled: true
        });
    }

    function hideToggle(id: string): void {
        const list = GlobalConfig.utilities.quickToggles;
        for (let i = 0; i < list.count; i++)
            if (list.at(i).id === id)
                list.at(i).enabled = false;
    }

    readonly property var detailPages: ({
            wifi: "network",
            vpn: "network",
            bluetooth: "bluetooth",
            mic: "audio",
            dnd: "services",
            keepAwake: "power",
            gameMode: "power",
            wallpaperPlaying: "wallpaper"
        })

    readonly property var configToggles: {
        const seenIds = new Set();

        return Config.utilities.quickToggles.values.filter(item => {
            if (!item.enabled || seenIds.has(item.id))
                return false;

            // TODO: hide wallpaper playing toggle if wallpaper is live

            if (item.id === "vpn")
                return GlobalConfig.utilities.vpn.selectedProvider.length > 0;

            if (item.id === "webcam" && !GlobalConfig.plugins.webcam.enabled)
                return false;

            seenIds.add(item.id);
            return true;
        });
    }
    // Which toggles there are, in a fixed order, so the delegates only change when one comes or goes
    readonly property string idKey: configToggles.map(t => t.id).sort().join(",")
    // The order they are shown in: the one being dragged into, or the saved one
    readonly property var orderIds: dragOrder ?? configToggles.map(t => t.id)
    readonly property int columns: Math.max(1, Config.utilities.cards.toggleColumns)
    readonly property real gap: Tokens.spacing.small
    readonly property real rowGap: Tokens.spacing.small
    readonly property real toggleHeight: Math.max(probe.implicitHeight, caffeineProbe.implicitHeight)
    readonly property real columnStep: (field.width + root.gap) / root.columns

    // Movement is animated while rearranging and for a moment after; otherwise the press squish
    // (which already animates) would be animated a second time and lag behind the press
    readonly property bool animateLayout: arranging || heldId !== "" || resizeId !== "" || settle.running

    function spanFor(id: string): int {
        const t = root.configToggles.find(t => t.id === id);
        return Math.max(1, Math.min(root.columns, root.spanOverride[id] ?? t?.span ?? 1));
    }

    // Where every toggle goes: packed into rows of `columns`, a short row stretched across the card,
    // and the pressed one widened at its neighbours' expense like ButtonRow does
    readonly property var layoutInfo: {
        const rows = [];
        let row = [];
        let used = 0;
        for (const id of root.orderIds) {
            const span = root.spanFor(id);
            if (used + span > root.columns && row.length > 0) {
                rows.push(row);
                row = [];
                used = 0;
            }
            row.push(id);
            used += span;
        }
        if (row.length > 0)
            rows.push(row);

        const slots = {};
        const w = field.width;
        rows.forEach((row, r) => {
            const n = row.length;
            const total = row.reduce((sum, id) => sum + root.spanFor(id), 0);
            const unit = (w - root.gap * (n - 1)) / Math.max(1, total);
            let x = 0;
            for (let i = 0; i < n; i++) {
                const id = row[i];
                let prev = i > 0 ? (root.morph[row[i - 1]] ?? 0) : 0;
                let next = i < n - 1 ? (root.morph[row[i + 1]] ?? 0) : 0;
                if (i > 1)
                    prev /= 2;
                if (i < n - 2)
                    next /= 2;
                const width = unit * root.spanFor(id) + (root.morph[id] ?? 0) - prev - next;
                slots[id] = {
                    x: x,
                    y: r * (root.toggleHeight + root.rowGap),
                    w: width
                };
                x += width + root.gap;
            }
        });
        return {
            slots: slots,
            rows: rows.length
        };
    }
    readonly property real fieldHeight: Math.max(0, layoutInfo.rows * (toggleHeight + rowGap) - rowGap)

    function setMorph(id: string, value: real): void {
        const v = id === root.heldId ? 0 : value;
        if ((root.morph[id] ?? 0) === v)
            return;
        const next = Object.assign({}, root.morph);
        next[id] = v;
        root.morph = next;
    }

    function pickUp(id: string, scenePos: point): void {
        const slot = root.layoutInfo.slots[id];
        if (!slot)
            return;
        const p = field.mapFromItem(null, scenePos.x, scenePos.y);
        root.landingId = "";
        root.swapGuard = "";
        root.dragOrder = [...root.orderIds];
        root.grabOffset = Qt.point(p.x - slot.x, p.y - slot.y);
        root.heldPos = Qt.point(slot.x, slot.y);
        root.heldMoved = false;
        root.heldId = id;
        root.setMorph(id, 0);
    }

    // NOTE(fork): a hidden toggle dragged out of the tray. It is shown straight away and picked up
    // under the pointer, so from there it is an ordinary drag: it reflows the others as it moves,
    // and dropped back over the tray it is hidden again
    function bringOut(id: string, scenePos: point): void {
        root.showToggle(id);
        Qt.callLater(() => {
            if (!root.layoutInfo.slots[id])
                return;
            root.pickUp(id, scenePos);
            root.grabOffset = Qt.point(root.layoutInfo.slots[id].w / 2, root.toggleHeight / 2);
            root.holdMoved(scenePos);
        });
    }

    function holdMoved(scenePos: point): void {
        if (!root.heldId)
            return;
        const p = field.mapFromItem(null, scenePos.x, scenePos.y);
        const slot = root.layoutInfo.slots[root.heldId];
        const w = slot?.w ?? 0;
        const bottom = root.arranging ? root.fieldHeight + Tokens.spacing.medium + tray.height - root.toggleHeight : root.fieldHeight - root.toggleHeight;
        root.heldPos = Qt.point(Math.max(-8, Math.min(field.width - w + 8, p.x - root.grabOffset.x)), Math.max(-8, Math.min(bottom + 8, p.y - root.grabOffset.y)));
        root.heldMoved = true;
        root.arranging = true;

        const t = tray.mapFromItem(null, scenePos.x, scenePos.y);
        root.overTray = tray.height > 0 && t.y >= -4 && t.y <= tray.height + 8;
        if (root.overTray)
            return;

        // Whatever the middle of the held toggle is over takes its place. The one it just traded
        // places with is left alone until it is over something else, or the two would keep trading
        // back and forth while it sits on the line between them
        const cx = root.heldPos.x + w / 2;
        const cy = root.heldPos.y + root.toggleHeight / 2;
        let target = "";
        for (const id of root.orderIds) {
            const s = root.layoutInfo.slots[id];
            if (id !== root.heldId && cx >= s.x && cx <= s.x + s.w && cy >= s.y && cy <= s.y + root.toggleHeight)
                target = id;
        }
        if (target !== root.swapGuard)
            root.swapGuard = "";
        if (!target || target === root.swapGuard)
            return;

        const order = [...root.dragOrder];
        const from = order.indexOf(root.heldId);
        const to = order.indexOf(target);
        order.splice(to, 0, order.splice(from, 1)[0]);
        root.dragOrder = order;
        root.swapGuard = target;
    }

    function holdReleased(moved: bool): void {
        const id = root.heldId;
        if (!id)
            return;
        const order = root.dragOrder;

        // Lets the dropped toggle animate from the pointer to its spot (see the cell's Behaviors)
        root.landingId = id;
        settle.restart();
        root.heldId = "";

        if (moved) {
            if (root.overTray)
                root.hideToggle(id);
            else
                root.saveOrder(order);
            root.overTray = false;
            root.dragOrder = null;
            return;
        }

        root.dragOrder = null;
        if (root.arranging)
            return;
        if (id === "timer") {
            root.screenState.timerPane = true;
            root.screenState.sidebar = true;
        } else if (root.detailPages[id] || id === "settings") {
            root.screenState.utilities = false;
            WindowFactory.create(null, {
                startPage: root.detailPages[id] ?? ""
            });
        }
    }

    function saveOrder(ids: var): void {
        const list = GlobalConfig.utilities.quickToggles;
        // The shown toggles go in this order; hidden ones keep their places among them
        const positions = [];
        for (let i = 0; i < list.count; i++)
            if (ids.includes(list.at(i).id))
                positions.push(i);
        for (let k = 0; k < ids.length && k < positions.length; k++) {
            const want = positions[k];
            for (let j = want; j < list.count; j++) {
                if (list.at(j).id === ids[k]) {
                    if (j !== want)
                        list.move(j, want);
                    break;
                }
            }
        }
    }

    function startResize(id: string, sceneX: real): void {
        root.resizeFromX = sceneX;
        root.resizeFromSpan = root.spanFor(id);
        root.resizeId = id;
    }

    function resizeMoved(sceneX: real): void {
        if (!root.resizeId)
            return;
        const span = Math.max(1, Math.min(root.columns, root.resizeFromSpan + Math.round((sceneX - root.resizeFromX) / Math.max(1, root.columnStep))));
        if (root.spanOverride[root.resizeId] === span)
            return;
        const next = Object.assign({}, root.spanOverride);
        next[root.resizeId] = span;
        root.spanOverride = next;
    }

    function endResize(): void {
        const id = root.resizeId;
        const span = root.spanOverride[id];
        settle.restart();
        root.resizeId = "";
        if (span !== undefined) {
            const list = GlobalConfig.utilities.quickToggles;
            for (let i = 0; i < list.count; i++)
                if (list.at(i).id === id)
                    list.at(i).span = span;
        }
        root.spanOverride = ({});
    }

    readonly property real trayHeight: arranging ? Tokens.spacing.medium + trayContent.implicitHeight : 0
    readonly property real nonAnimHeight: header.implicitHeight + Tokens.spacing.medium + fieldHeight + trayHeight + Tokens.padding.large * 2
    implicitHeight: header.implicitHeight + Tokens.spacing.medium + field.height + tray.height + Tokens.padding.large * 2

    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    Connections {
        target: root.screenState

        function onUtilitiesChanged(): void {
            if (!root.screenState.utilities)
                root.arranging = false;
        }
    }

    Timer {
        id: settle

        interval: 450
    }

    Item {
        id: header

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        implicitHeight: title.implicitHeight

        StyledText {
            id: title

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: Tr.tr("Quick toggles")
            font: Tokens.font.body.medium
        }

        TextButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: Tr.tr("Done")
            type: TextButton.Tonal
            opacity: root.arranging ? 1 : 0
            scale: root.arranging ? 1 : 0.8
            visible: opacity > 0
            onClicked: root.arranging = false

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
        }
    }

    Item {
        id: field

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.leftMargin: Tokens.padding.large
        anchors.rightMargin: Tokens.padding.large
        anchors.topMargin: Tokens.spacing.medium
        height: root.fieldHeight

        Behavior on height {
            enabled: root.animateLayout

            Anim {
                type: Anim.FastSpatial
            }
        }

        Repeater {
            model: root.idKey ? root.idKey.split(",") : []

            Item {
                id: cell

                required property string modelData
                readonly property string toggleId: modelData
                readonly property var slot: root.layoutInfo.slots[toggleId] ?? ({
                        x: 0,
                        y: 0,
                        w: 0
                    })
                readonly property bool pickedUp: root.heldId === toggleId
                readonly property bool following: pickedUp && root.heldMoved
                readonly property bool animate: root.animateLayout && (!following || root.landingId === toggleId)

                x: following ? root.heldPos.x : slot.x
                y: following ? root.heldPos.y : slot.y
                width: slot.w
                height: root.toggleHeight
                z: pickedUp ? 10 : root.landingId === toggleId ? 5 : 0
                scale: pickedUp ? 1.08 : 1
                opacity: root.heldId !== "" && !pickedUp ? 0.8 : 1

                Behavior on x {
                    enabled: cell.animate

                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on y {
                    enabled: cell.animate

                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on width {
                    enabled: root.animateLayout

                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                Loader {
                    anchors.fill: parent
                    sourceComponent: {
                        switch (cell.toggleId) {
                    case "wifi":
                        return wifiComp;
                    case "bluetooth":
                        return bluetoothComp;
                    case "mic":
                        return micComp;
                    case "timer":
                        return timerComp;
                    case "settings":
                        return settingsComp;
                    case "lock":
                        return lockComp;
                    case "gameMode":
                        return gameModeComp;
                    case "keepAwake":
                        return keepAwakeComp;
                    case "floatWs":
                        return floatWsComp;
                    case "floatAll":
                        return floatAllComp;
                    case "wallpaperPlaying":
                        return wallpaperPlayingComp;
                    case "dnd":
                        return dndComp;
                    case "nightLight":
                        return nightLightComp;
                    case "darkMode":
                        return darkModeComp;
                    case "webcam":
                        return webcamComp;
                    case "vpn":
                        return vpnComp;
                        }
                        return null;
                    }
                    onLoaded: item.toggleId = cell.toggleId
                }

                // The grip on the right edge while arranging, for making the toggle wider or narrower
                StyledRect {
                    readonly property bool active: root.resizeId === cell.toggleId

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.rightMargin: 5
                    implicitWidth: 4
                    implicitHeight: active || gripMouse.containsMouse ? parent.height * 0.6 : parent.height * 0.4
                    radius: width / 2
                    opacity: root.arranging && !cell.pickedUp ? 1 : 0
                    visible: opacity > 0
                    color: active || gripMouse.containsMouse ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3onSurface, 0.5)

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    Behavior on implicitHeight {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    MouseArea {
                        id: gripMouse

                        anchors.fill: parent
                        anchors.leftMargin: -10
                        anchors.rightMargin: -6
                        anchors.topMargin: -8
                        anchors.bottomMargin: -8
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: Qt.SizeHorCursor
                        onPressed: e => root.startResize(cell.toggleId, mapToItem(null, e.x, e.y).x)
                        onPositionChanged: e => {
                            if (pressed)
                                root.resizeMoved(mapToItem(null, e.x, e.y).x);
                        }
                        onReleased: root.endResize()
                        onCanceled: root.endResize()
                    }
                }
            }
        }
    }

    // The hidden toggles, while arranging
    Item {
        id: tray

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: field.bottom
        anchors.leftMargin: Tokens.padding.large
        anchors.rightMargin: Tokens.padding.large
        height: root.trayHeight
        clip: true
        opacity: root.arranging ? 1 : 0

        Behavior on height {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        StyledRect {
            id: trayContent

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            implicitHeight: trayColumn.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.medium
            color: root.overTray ? Qt.alpha(Colours.palette.m3error, 0.15) : Qt.alpha(Colours.palette.m3onSurface, 0.04)
            border.width: 1
            border.color: root.overTray ? Colours.palette.m3error : Qt.alpha(Colours.palette.m3outlineVariant, 0.6)

            Behavior on color {
                CAnim {}
            }

            Behavior on border.color {
                CAnim {}
            }

            Column {
                id: trayColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                StyledText {
                    text: root.overTray ? Tr.tr("Let go to hide it") : root.hiddenIds.length > 0 ? Tr.tr("Tap or drag out to add, or drag a toggle here to hide it") : Tr.tr("Drag a toggle here to hide it")
                    color: root.overTray ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                }

                Flow {
                    id: trayFlow

                    width: parent.width
                    spacing: Tokens.spacing.small
                    visible: root.hiddenIds.length > 0

                    Repeater {
                        model: root.hiddenIds

                        IconButton {
                            required property string modelData

                            icon: root.toggleInfo[modelData][0]
                            type: IconButton.Tonal
                            isRound: true
                        }
                    }
                }
            }

            // Tap a hidden toggle to add it at the end, or drag it out into the grid to put it
            // somewhere in particular. One area over the whole tray rather than one per chip: the
            // chip goes from the tray the moment it is brought out, and would take the drag with it
            MouseArea {
                id: trayDrag

                property string pressedId
                property point pressScene
                property bool dragging

                function reset(): void {
                    pressedId = "";
                    dragging = false;
                }

                anchors.fill: parent
                preventStealing: true
                cursorShape: dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor

                onPressed: e => {
                    const f = trayFlow.mapFromItem(trayDrag, e.x, e.y);
                    const chip = trayFlow.visible ? trayFlow.childAt(f.x, f.y) : null;
                    pressedId = chip?.modelData ?? "";
                    if (!pressedId) {
                        e.accepted = false;
                        return;
                    }
                    pressScene = mapToItem(null, e.x, e.y);
                    dragging = false;
                }
                onPositionChanged: e => {
                    if (!pressed || !pressedId)
                        return;
                    const p = mapToItem(null, e.x, e.y);
                    if (!dragging) {
                        if (Math.hypot(p.x - pressScene.x, p.y - pressScene.y) < 8)
                            return;
                        dragging = true;
                        root.bringOut(pressedId, p);
                        return;
                    }
                    root.holdMoved(p);
                }
                onReleased: {
                    if (dragging)
                        root.holdReleased(true);
                    else if (pressedId)
                        root.showToggle(pressedId);
                    reset();
                }
                onCanceled: {
                    if (dragging)
                        root.holdReleased(true);
                    reset();
                }
            }
        }
    }

    // Measure how tall a toggle is, for laying them out
    Toggle {
        id: probe

        visible: false
        icon: "wifi"
    }

    CaffeineButton {
        id: caffeineProbe

        visible: false
    }

    Component {
        id: wifiComp

        Toggle {
            icon: "wifi"
            checked: Nmcli.wifiEnabled
            onClicked: Nmcli.toggleWifi()
        }
    }

    Component {
        id: bluetoothComp

        Toggle {
            icon: "bluetooth"
            checked: Bluetooth.defaultAdapter?.enabled ?? false
            onClicked: {
                const adapter = Bluetooth.defaultAdapter;
                if (adapter)
                    adapter.enabled = !adapter.enabled;
            }
        }
    }

    Component {
        id: micComp

        Toggle {
            icon: "mic"
            checked: !Audio.sourceMuted
            onClicked: {
                const audio = Audio.source?.audio;
                if (audio)
                    audio.muted = !audio.muted;
            }
        }
    }

    Component {
        id: timerComp

        Toggle {
            icon: "timer"
            // Not a switch: pressing it opens the panel the clocks are set in, and it stays lit while
            // that panel is open or either of them has something to show. Pressing it is not what makes `checked`
            // true, so it must not light up on the press and wait for a change that never comes
            // (see optimistic in ButtonBase) - that left it lit with no timer behind it, and dark with one
            checked: CountdownTimer.active || Stopwatch.active || (root.screenState.sidebar && root.screenState.timerPane)
            optimistic: false
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: {
                root.screenState.timerPane = true;
                root.screenState.sidebar = true;
            }
        }
    }

    Component {
        id: settingsComp

        Toggle {
            icon: "settings"
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            isToggle: false
            onClicked: {
                root.screenState.utilities = false;
                WindowFactory.create();
            }
        }
    }

    Component {
        id: lockComp

        Toggle {
            icon: "lock"
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            isToggle: false
            onClicked: {
                root.screenState.utilities = false;
                ShellState.lockSession();
            }
        }
    }

    Component {
        id: gameModeComp

        Toggle {
            icon: "gamepad"
            // NOTE(fork): game mode is the fork's persistent GameMode service, not upstream's
            // RuntimeState.gameMode, so that it survives restarts as it did before
            checked: GameMode.enabled
            onClicked: GameMode.enabled = !GameMode.enabled
        }
    }

    Component {
        id: floatWsComp

        // NOTE(fork): floating mode for the workspace in focus (services/FloatingWorkspaces.qml)
        Toggle {
            icon: "select_window"
            checked: FloatingWorkspaces.focusedFloating
            onClicked: FloatingWorkspaces.toggleFocused()
        }
    }

    Component {
        id: floatAllComp

        Toggle {
            icon: "filter_none"
            checked: FloatingWorkspaces.all
            onClicked: FloatingWorkspaces.toggleAll()
        }
    }

    Component {
        id: keepAwakeComp

        CaffeineButton {}
    }

    Component {
        id: wallpaperPlayingComp

        Toggle {
            icon: "smart_display"
            checked: PersistentState.wallpaperPlaying
            onClicked: PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying
        }
    }

    Component {
        id: dndComp

        Toggle {
            icon: "notifications_off"
            checked: PersistentState.doNotDisturb
            onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
        }
    }

    Component {
        id: nightLightComp

        Toggle {
            icon: "bedtime"
            checked: HyprSunset.active
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: {
                // Nothing on the system can set a colour temperature, so say what is missing rather
                // than letting the button flip and fall back with no explanation
                if (!HyprSunset.available) {
                    Toaster.toast(Tr.tr("Night light"), Tr.tr("Needs hyprsunset installed"), "bedtime", Toast.Info);
                    return;
                }

                HyprSunset.toggle();
            }
        }
    }

    // NOTE(fork): flips the scheme between light and dark, the same as the switch in Nexus
    Component {
        id: darkModeComp

        Toggle {
            icon: Colours.currentLight ? "light_mode" : "dark_mode"
            checked: !Colours.currentLight
            onClicked: Colours.setMode(Colours.currentLight ? "dark" : "light")
        }
    }

    Component {
        id: webcamComp

        Toggle {
            icon: "videocam"
            checked: Webcam.open
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: Webcam.toggle()
        }
    }

    Component {
        id: vpnComp

        Toggle {
            icon: "vpn_key"
            checked: VPN.connected && VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
            enabled: !VPN.connecting && !VPN.disconnecting
            isToggle: VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: VPN.toggle()
        }
    }

    component Toggle: IconButton {
        property string toggleId

        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        isToggle: true
        isRound: true
        shapeMorph: true
        holdable: true
        onHeld: root.pickUp(toggleId, holdScenePos)
        onHoldMoved: p => root.holdMoved(p)
        onHoldReleased: moved => root.holdReleased(moved)
        onShapeMorphExpansionChanged: {
            if (toggleId)
                root.setMorph(toggleId, shapeMorphExpansion);
        }
    }

    // The coffee button. Each press holds off the lock and sleep for longer - 5, 10 and 30 minutes, then an hour -
    // and the press after the last switches it off. The time left sits next to the cup while it runs, so a second
    // press does not leave you guessing what was set
    component CaffeineButton: IconTextButton {
        property string toggleId
        readonly property bool active: IdleInhibitor.caffeineActive

        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        isToggle: true
        isRound: true
        shapeMorph: true
        holdable: true
        onHeld: root.pickUp(toggleId, holdScenePos)
        onHoldMoved: p => root.holdMoved(p)
        onHoldReleased: moved => root.holdReleased(moved)
        onShapeMorphExpansionChanged: {
            if (toggleId)
                root.setMorph(toggleId, shapeMorphExpansion);
        }
        // Every press changes what the label says, so there is no state to flip ahead of the service: the button
        // shows what is actually running (the same reason the timer button turns optimism off)
        optimistic: false
        icon: "coffee"
        label.visible: active
        text: active ? Tr.tr("%1m").arg(IdleInhibitor.caffeineRemainingMins) : ""
        checked: active
        onClicked: IdleInhibitor.cycleCaffeine()
    }
}
