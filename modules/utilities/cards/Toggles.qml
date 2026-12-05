pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.bar.popouts as BarPopouts
import "../../../utils/toggleRows.js" as ToggleRows

StyledRect {
    id: root

    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts

    readonly property var quickToggles: {
        const seenIds = new Set();

        return Config.utilities.quickToggles.values.filter(item => {
            if (!item.enabled || seenIds.has(item.id))
                return false;

            // TODO: hide wallpaper playing toggle if wallpaper is live

            if (item.id === "vpn")
                return GlobalConfig.utilities.vpn.selectedProvider.length > 0;

            seenIds.add(item.id);
            return true;
        });
    }
    readonly property int columns: Math.max(1, Config.utilities.cards.toggleColumns)
    readonly property var rows: ToggleRows.pack(quickToggles, columns)

    // NOTE(fork): rearranging from the card itself. Holding a toggle opens the editor: each toggle can be dragged
    // to a new place (the grid makes room as it goes), stretched by the handle on its corner and hidden with the
    // badge on the other, and hidden ones come back from the chips underneath. The editor works on its own copy,
    // `work`, and writes it to the same quickToggles list the Nexus page edits after each change
    property bool editing
    property var work: []
    property string dragId
    property string resizeId
    property point dragPos
    property point grabOffset
    readonly property real tileHeight: probe.implicitHeight
    readonly property real tileSpacing: Tokens.spacing.small
    readonly property var columnChoices: [...new Set([3, 4, 5, columns])].sort((x, y) => x - y)
    readonly property var toggleIcons: ({
            wifi: "wifi",
            bluetooth: "bluetooth",
            mic: "mic",
            timer: "timer",
            settings: "settings",
            lock: "lock",
            gameMode: "gamepad",
            wallpaperPlaying: "smart_display",
            dnd: "notifications_off",
            vpn: "vpn_key"
        })
    readonly property var toggleNames: ({
            wifi: Tr.tr("Wi-Fi"),
            bluetooth: Tr.tr("Bluetooth"),
            mic: Tr.tr("Microphone"),
            timer: Tr.tr("Timer"),
            settings: Tr.tr("Settings"),
            lock: Tr.tr("Lock"),
            gameMode: Tr.tr("Game mode"),
            wallpaperPlaying: Tr.tr("Live wallpaper"),
            dnd: Tr.tr("Do not disturb"),
            vpn: Tr.tr("VPN")
        })
    readonly property bool vpnAvailable: GlobalConfig.utilities.vpn.selectedProvider.length > 0
    // The toggles that could be shown but aren't, offered back while editing
    readonly property var hiddenToggles: Object.keys(toggleIcons).filter(id => !work.some(t => t.id === id) && (id !== "vpn" || vpnAvailable))
    // Where each toggle sits in the editor, by id: laid out exactly as the card lays out its rows
    readonly property var geometry: {
        const out = {};
        const width = editGrid.width;
        const rowsOf = ToggleRows.pack(work, columns);
        rowsOf.forEach((row, r) => {
            const spans = row.reduce((sum, t) => sum + ToggleRows.spanOf(t, columns), 0);
            const free = width - tileSpacing * (row.length - 1);
            let x = 0;
            for (const t of row) {
                const w = free * ToggleRows.spanOf(t, columns) / spans;
                out[t.id] = {
                    x,
                    y: r * (tileHeight + tileSpacing),
                    w
                };
                x += w + tileSpacing;
            }
        });
        out.height = Math.max(0, rowsOf.length * (tileHeight + tileSpacing) - tileSpacing);
        return out;
    }

    function entryIndex(id: string): int {
        return GlobalConfig.utilities.quickToggles.values.findIndex(t => t.id === id);
    }

    function startEditing(): void {
        work = quickToggles.map(t => ({
                    id: t.id,
                    span: ToggleRows.spanOf(t, columns)
                }));
        editing = true;
    }

    // Writes the editor's copy back: what it shows, in its order and widths, at the front of the list, and
    // everything else switched off behind it
    function commit(): void {
        const list = GlobalConfig.utilities.quickToggles;
        work.forEach((t, k) => {
            let i = entryIndex(t.id);
            if (i < 0) {
                list.insert({
                    id: t.id,
                    enabled: true
                });
                i = entryIndex(t.id);
            }
            const entry = list.at(i);
            if (!entry.enabled)
                entry.enabled = true;
            if (ToggleRows.spanOf(entry, columns) !== t.span)
                entry.span = t.span;
            if (i !== k)
                list.move(i, k);
        });

        const shown = new Set(work.map(t => t.id));
        list.values.forEach((t, i) => {
            if (t.enabled && !shown.has(t.id) && (t.id !== "vpn" || vpnAvailable))
                list.at(i).enabled = false;
        });
    }

    function finishEditing(): void {
        commit();
        editing = false;
    }

    function resetToggles(): void {
        GlobalConfig.utilities.resetOption("quickToggles");
        Qt.callLater(startEditing);
    }

    function hideToggle(id: string): void {
        work = work.filter(t => t.id !== id);
        commit();
    }

    function addToggle(id: string): void {
        work = [...work, {
            id,
            span: 1
        }];
        commit();
    }

    function tileAt(x: real, y: real): string {
        for (const t of work) {
            const g = geometry[t.id];
            if (g && x >= g.x && x <= g.x + g.w && y >= g.y && y <= g.y + tileHeight)
                return t.id;
        }
        return "";
    }

    // The dragged toggle takes the place of whichever one the pointer is over, and the rest reflow round it
    function dragTo(x: real, y: real): void {
        dragPos = Qt.point(x, y);
        const over = tileAt(x, y);
        if (!over || over === dragId)
            return;

        const next = work.filter(t => t.id !== dragId);
        next.splice(work.findIndex(t => t.id === over), 0, work.find(t => t.id === dragId));
        work = next;
    }

    // The handle has been dragged to `x`: as many columns as reach it
    function resizeTo(x: real): void {
        const g = geometry[resizeId];
        if (!g)
            return;

        const column = (editGrid.width - tileSpacing * (columns - 1)) / columns;
        const span = Math.max(1, Math.min(columns, Math.round((x - g.x + tileSpacing) / (column + tileSpacing))));
        if (work.find(t => t.id === resizeId)?.span !== span)
            work = work.map(t => t.id === resizeId ? {
                    id: t.id,
                    span
                } : t);
    }

    implicitHeight: layout.implicitHeight + Tokens.padding.extraLargeIncreased

    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    // Leaves editing when the panel closes, so it opens back up as plain toggles
    Connections {
        function onUtilitiesChanged(): void {
            if (!root.screenState.utilities && root.editing)
                root.finishEditing();
        }

        target: root.screenState
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        StyledText {
            visible: !root.editing
            text: Tr.tr("Quick toggles")
            font: Tokens.font.body.medium
        }

        // The editor's header: how many columns, putting the defaults back, and finishing
        RowLayout {
            Layout.fillWidth: true
            visible: root.editing
            spacing: Tokens.spacing.small

            StyledRect {
                implicitWidth: columnRow.implicitWidth + Tokens.padding.extraSmall * 2
                implicitHeight: columnRow.implicitHeight + Tokens.padding.extraSmall * 2
                radius: Tokens.rounding.full
                color: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)

                Row {
                    id: columnRow

                    anchors.centerIn: parent
                    spacing: 2

                    Repeater {
                        model: root.columnChoices

                        StyledRect {
                            id: choice

                            required property int modelData
                            readonly property bool current: modelData === root.columns

                            implicitWidth: implicitHeight
                            implicitHeight: choiceLabel.implicitHeight + Tokens.padding.small * 2
                            radius: Tokens.rounding.full
                            color: current ? Colours.palette.m3primary : "transparent"

                            StyledText {
                                id: choiceLabel

                                anchors.centerIn: parent
                                text: choice.modelData
                                color: choice.current ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.large
                            }

                            StateLayer {
                                color: choice.current ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                                onClicked: {
                                    GlobalConfig.utilities.cards.toggleColumns = choice.modelData;
                                    root.work = root.work.map(t => ({
                                                id: t.id,
                                                span: Math.min(t.span, choice.modelData)
                                            }));
                                    root.commit();
                                }
                            }
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                text: Tr.tr("Reset")
                type: TextButton.Tonal
                onClicked: root.resetToggles()
            }

            IconTextButton {
                icon: "check"
                text: Tr.tr("Done")
                onClicked: root.finishEditing()
            }
        }

        Repeater {
            model: root.editing ? [] : root.rows

            QuickToggleRow {
                required property var modelData

                model: modelData
            }
        }

        // The editor's grid. Toggles are placed by hand from `geometry` rather than in rows, so each one keeps
        // its delegate while the order changes under it and can glide to its new place
        Item {
            id: editGrid

            Layout.fillWidth: true
            Layout.topMargin: Tokens.padding.small
            visible: root.editing
            implicitHeight: root.geometry.height ?? 0

            Behavior on implicitHeight {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            Repeater {
                model: ScriptModel {
                    values: root.editing ? root.work : []
                    objectProp: "id"
                }

                EditTile {}
            }

            // One area over the whole grid works out what each press is for - the hide badge, the stretch
            // handle or the toggle itself - so a drag survives the toggles being shuffled under it
            MouseArea {
                property string pressedBadge

                anchors.fill: parent
                anchors.margins: -Tokens.padding.small
                preventStealing: true

                onPressed: mouse => {
                    const x = mouse.x - Tokens.padding.small;
                    const y = mouse.y - Tokens.padding.small;
                    pressedBadge = "";
                    for (const t of root.work) {
                        const g = root.geometry[t.id];
                        if (!g)
                            continue;
                        if (Math.hypot(x - g.x - 4, y - g.y - 4) <= 12) {
                            pressedBadge = t.id;
                            return;
                        }
                        if (Math.hypot(x - g.x - g.w + 4, y - g.y - root.tileHeight + 4) <= 12) {
                            root.resizeId = t.id;
                            return;
                        }
                    }
                    const over = root.tileAt(x, y);
                    if (over) {
                        const g = root.geometry[over];
                        root.grabOffset = Qt.point(x - g.x, y - g.y);
                        root.dragPos = Qt.point(x, y);
                        root.dragId = over;
                    }
                }
                onPositionChanged: mouse => {
                    const x = mouse.x - Tokens.padding.small;
                    const y = mouse.y - Tokens.padding.small;
                    if (root.dragId)
                        root.dragTo(x, y);
                    else if (root.resizeId)
                        root.resizeTo(x);
                }
                onReleased: mouse => {
                    if (pressedBadge && containsMouse)
                        root.hideToggle(pressedBadge);
                    else if (root.dragId || root.resizeId)
                        root.commit();
                    pressedBadge = "";
                    root.dragId = "";
                    root.resizeId = "";
                }
                onCanceled: {
                    pressedBadge = "";
                    root.dragId = "";
                    root.resizeId = "";
                }
            }
        }

        StyledText {
            Layout.topMargin: Tokens.padding.small
            visible: root.editing && root.hiddenToggles.length > 0
            text: Tr.tr("Hidden · tap to add")
            color: Colours.palette.m3outline
            font: Tokens.font.label.medium
        }

        Flow {
            Layout.fillWidth: true
            visible: root.editing && root.hiddenToggles.length > 0
            spacing: Tokens.spacing.small

            Repeater {
                model: root.editing ? root.hiddenToggles : []

                IconTextButton {
                    required property string modelData

                    icon: "add"
                    text: root.toggleNames[modelData] ?? modelData
                    type: IconTextButton.Tonal
                    onClicked: root.addToggle(modelData)
                }
            }
        }
    }

    // Only here to be measured, so the editor's toggles come out the same height as the card's
    IconButton {
        id: probe

        visible: false
        icon: "wifi"
    }

    component EditTile: Item {
        id: tile

        required property var modelData
        readonly property string tid: modelData.id
        readonly property var geo: root.geometry[tid] ?? {
            x: 0,
            y: 0,
            w: 0
        }
        readonly property bool dragged: root.dragId === tid

        x: dragged ? root.dragPos.x - root.grabOffset.x : geo.x
        y: dragged ? root.dragPos.y - root.grabOffset.y : geo.y
        z: dragged ? 2 : root.resizeId === tid ? 1 : 0
        width: geo.w
        height: root.tileHeight
        scale: dragged ? 1.05 : 1

        Behavior on x {
            enabled: !tile.dragged

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on y {
            enabled: !tile.dragged

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.full
            color: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
            border.width: tile.dragged || root.resizeId === tile.tid ? 2 : 1
            border.color: tile.dragged || root.resizeId === tile.tid ? Colours.palette.m3primary : Colours.palette.m3outlineVariant

            Row {
                anchors.centerIn: parent
                spacing: Tokens.spacing.small

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.toggleIcons[tile.tid] ?? "help"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                }

                // The name once there's room for it, so a wide toggle reads as which one it is
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: tile.width > root.tileHeight * 2.6
                    text: root.toggleNames[tile.tid] ?? ""
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.large
                }
            }
        }

        // Hides it
        StyledRect {
            x: -6
            y: -6
            implicitWidth: 18
            implicitHeight: 18
            radius: Tokens.rounding.full
            color: Colours.palette.m3surfaceContainerHighest
            border.width: 1
            border.color: Colours.palette.m3outlineVariant

            MaterialIcon {
                anchors.centerIn: parent
                text: "remove"
                color: Colours.palette.m3onSurface
                fontStyle: Tokens.font.icon.builders.small.scale(0.8).build()
            }
        }

        // Stretches it across more columns, or fewer
        StyledRect {
            x: tile.width - 12
            y: tile.height - 12
            implicitWidth: 18
            implicitHeight: 18
            visible: root.columns > 1
            radius: Tokens.rounding.full
            color: Colours.palette.m3primary

            MaterialIcon {
                anchors.centerIn: parent
                text: "open_in_full"
                color: Colours.palette.m3onPrimary
                fontStyle: Tokens.font.icon.builders.small.scale(0.6).build()
                rotation: 90
            }
        }
    }

    component QuickToggleRow: ButtonRow {
        property alias model: repeater.model

        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Repeater {
            id: repeater

            delegate: DelegateChooser {
                role: "id"

                DelegateChoice {
                    roleValue: "wifi"
                    delegate: Toggle {
                        icon: "wifi"
                        checked: Nmcli.wifiEnabled
                        onClicked: Nmcli.toggleWifi()
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: Toggle {
                        icon: "bluetooth"
                        checked: Bluetooth.defaultAdapter?.enabled ?? false
                        onClicked: {
                            const adapter = Bluetooth.defaultAdapter;
                            if (adapter)
                                adapter.enabled = !adapter.enabled;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "mic"
                    delegate: Toggle {
                        icon: "mic"
                        checked: !Audio.sourceMuted
                        onClicked: {
                            const audio = Audio.source?.audio;
                            if (audio)
                                audio.muted = !audio.muted;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "timer"
                    delegate: Toggle {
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
                DelegateChoice {
                    roleValue: "settings"
                    delegate: Toggle {
                        icon: "settings"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            WindowFactory.create();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "lock"
                    delegate: Toggle {
                        icon: "lock"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            ShellState.lockSession();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "gameMode"
                    delegate: Toggle {
                        icon: "gamepad"
                        // NOTE(fork): game mode is the fork's persistent GameMode service, not upstream's
                        // RuntimeState.gameMode, so that it survives restarts as it did before
                        checked: GameMode.enabled
                        onClicked: GameMode.enabled = !GameMode.enabled
                    }
                }
                DelegateChoice {
                    roleValue: "wallpaperPlaying"
                    delegate: Toggle {
                        icon: "smart_display"
                        checked: PersistentState.wallpaperPlaying
                        onClicked: PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying
                    }
                }
                DelegateChoice {
                    roleValue: "dnd"
                    delegate: Toggle {
                        icon: "notifications_off"
                        checked: PersistentState.doNotDisturb
                        onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
                    }
                }
                DelegateChoice {
                    roleValue: "vpn"
                    delegate: Toggle {
                        icon: "vpn_key"
                        checked: VPN.connected && VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        enabled: !VPN.connecting && !VPN.disconnecting
                        isToggle: VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: VPN.toggle()
                    }
                }
            }
        }
    }

    component Toggle: IconButton {
        id: toggle

        required property var modelData

        fillWeight: ToggleRows.spanOf(modelData, root.columns)
        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        fillWidth: true
        isToggle: true
        isRound: true
        shapeMorph: true

        // Holding a toggle opens the editor. With this connected, letting go after the hold doesn't count as a
        // click, so the toggle isn't flipped on the way in
        Connections {
            function onPressAndHold(): void {
                // A tick later: opening the editor takes away the toggle that is still being held
                Qt.callLater(root.startEditing);
            }

            target: toggle.stateLayer
        }
    }
}
