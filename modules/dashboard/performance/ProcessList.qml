pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// NOTE(fork): the performance tab's process list. A search field and a mine/all filter over the
// list, each row with the app's icon, its name and command, and usage as figures with a small bar
// under them so the busy ones stand out. Ending a process is asked for on the row itself, with a
// plain end and a force quit, and a process of another user's goes through polkit.
StyledRect {
    id: root

    property real maxListHeight: 320
    property var processes: []
    // The same rows keyed by PID. The list is a model of PIDs alone, so a refresh only moves rows
    // that changed place, and each row looks its data up here, instead of the whole list being
    // rebuilt (and scrolled back to the top) every two seconds
    property var byPid: ({})
    property int selectedPid: -1
    // The row asking whether to end its process
    property int confirmPid: -1
    property string sortKey: "cpu"
    property bool sortDescending: true
    property bool showAll
    property string query

    // Kernel threads and other users' processes are only listed under All
    readonly property var visibleProcesses: {
        const q = query.trim().toLowerCase();
        return processes.filter(p => {
            if (!showAll && (p.kernel || !p.mine))
                return false;
            if (!q)
                return true;
            return p.name.toLowerCase().includes(q) || p.app.toLowerCase().includes(q) || p.command.toLowerCase().includes(q) || String(p.pid).startsWith(q);
        });
    }
    readonly property var visiblePids: {
        const rows = [...visibleProcesses];
        const key = sortKey;
        const direction = sortDescending ? -1 : 1;
        rows.sort((a, b) => {
            const av = a[key] ?? -1;
            const bv = b[key] ?? -1;
            const comparison = typeof av === "number" && typeof bv === "number" ? av - bv : String(av).localeCompare(String(bv));
            return comparison * direction || a.pid - b.pid;
        });
        return rows.map(p => p.pid);
    }
    // The GPU column is only worth its room when the driver reports usage per process
    readonly property bool hasGpu: processes.some(p => p.gpu != null)
    // Memory bars are drawn against the heaviest row rather than all of RAM, where nearly every
    // process would be a sliver
    readonly property real maxMemory: Math.max(1, ...visibleProcesses.map(p => p.memoryBytes ?? 0))

    // The installed apps' names and icons, keyed by the names a process of theirs is likely to have:
    // the desktop file's id, its window class and the program it launches. Rebuilt as the app list changes
    readonly property var apps: {
        const apps = {};
        const add = (key, app) => {
            if (key && !(key.toLowerCase() in apps))
                apps[key.toLowerCase()] = app;
        };
        for (const entry of DesktopEntries.applications.values) {
            if (!entry.icon)
                continue;
            const icon = Quickshell.iconPath(entry.icon, true);
            if (!icon)
                continue;
            const app = {
                name: entry.name,
                icon: icon
            };
            add(entry.id, app);
            add(entry.startupClass, app);
            const program = entry.command?.[0] ?? "";
            add(program.slice(program.lastIndexOf("/") + 1), app);
        }
        return apps;
    }
    readonly property var appKeys: Object.keys(apps)
    property string killName

    // One width per column, shared by the header and every row so they line up
    readonly property int cpuWidth: 76
    readonly property int memoryWidth: 88
    readonly property int gpuWidth: 60
    readonly property int diskWidth: 84
    readonly property int networkWidth: 84
    readonly property int actionWidth: 36

    function setSort(key: string): void {
        if (sortKey === key)
            sortDescending = !sortDescending;
        else {
            sortKey = key;
            sortDescending = key !== "name";
        }
    }

    function refresh(): void {
        monitorProc.running = true;
    }

    // The installed app a process belongs to, or null
    function appFor(proc: var): var {
        if (!proc || proc.kernel)
            return null;

        const program = proc.command.split(" ")[0];
        const names = [proc.name, program.slice(program.lastIndexOf("/") + 1)];
        // An Electron app runs as "electron"; the monitor picks out which app it is
        if (proc.app)
            names.unshift(proc.app);
        for (let i = 0; i < names.length; i++)
            names[i] = names[i].toLowerCase().replace(/-(bin|wrapped)$/, "");
        for (const name of names)
            if (name in apps)
                return apps[name];

        // A program and its desktop file often differ only by a suffix: brave and brave-browser, zen and zen-browser
        for (const name of names) {
            if (name.length < 3)
                continue;
            const key = appKeys.find(k => k.startsWith(name + "-") || k.startsWith(name + "."));
            if (key)
                return apps[key];
        }
        return null;
    }

    // Moves the selection by a row from the keyboard, bringing it into view
    function moveSelection(step: int): void {
        if (visiblePids.length === 0)
            return;
        const current = visiblePids.indexOf(selectedPid);
        const index = current < 0 ? 0 : Math.max(0, Math.min(visiblePids.length - 1, current + step));
        selectedPid = visiblePids[index];
        confirmPid = -1;
        list.positionViewAtIndex(index, ListView.Contain);
    }

    function askToEnd(pid: int): void {
        const proc = byPid[pid];
        if (!proc || proc.kernel || pid <= 1)
            return;
        selectedPid = pid;
        confirmPid = pid;
        confirmTimeout.restart();
    }

    function endProcess(pid: int, force: bool): void {
        const proc = byPid[pid];
        confirmPid = -1;
        if (!proc || proc.kernel || pid <= 1)
            return;

        const command = ["kill", force ? "-KILL" : "-TERM", String(pid)];
        // Someone else's process (root's, mostly) needs the rights to end it, asked for through polkit
        killProc.command = proc.mine ? command : ["pkexec", ...command];
        killName = proc.name;
        killProc.running = true;
        if (selectedPid === pid)
            selectedPid = -1;
    }

    function formatBytes(bytes: real): string {
        if (bytes >= 1024 ** 3)
            return `${(bytes / 1024 ** 3).toFixed(1)} GiB`;
        if (bytes >= 1024 ** 2)
            return `${Math.round(bytes / 1024 ** 2)} MiB`;
        return `${Math.round(bytes / 1024)} KiB`;
    }

    function formatRate(bytesPerSecond: real): string {
        return bytesPerSecond < 1024 ? "—" : `${formatBytes(bytesPerSecond)}/s`;
    }

    // Busy reads warm: the usual colour, then tertiary, then error once it is pinning a core
    function heatColour(fraction: real): color {
        if (fraction >= 0.8)
            return Colours.palette.m3error;
        if (fraction >= 0.5)
            return Colours.palette.m3tertiary;
        return Colours.palette.m3primary;
    }

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.large
    implicitWidth: 860
    implicitHeight: layout.implicitHeight + Tokens.padding.medium * 2

    onVisibleChanged: {
        if (visible)
            refresh();
        else {
            monitorProc.running = false;
            retry.stop();
            confirmPid = -1;
            search.text = "";
        }
    }
    Component.onCompleted: {
        if (visible)
            refresh();
    }

    Process {
        id: monitorProc

        command: ["python3", Quickshell.shellPath("scripts/caelestia-process-monitor.py")]

        stdout: SplitParser {
            onRead: line => {
                try {
                    const rows = JSON.parse(line);
                    const map = {};
                    for (const p of rows)
                        map[p.pid] = p;
                    root.byPid = map;
                    root.processes = rows;
                    if (!(root.selectedPid in map))
                        root.selectedPid = -1;
                    if (!(root.confirmPid in map))
                        root.confirmPid = -1;
                } catch (e) {
                    console.warn("Process monitor returned invalid data", e);
                }
            }
        }

        onExited: exitCode => {
            if (root.visible && exitCode !== 0)
                retry.restart();
        }
    }

    Process {
        id: killProc

        stderr: StdioCollector {
            id: killErr
        }

        onExited: exitCode => {
            // 126 is pkexec's own code for the password prompt being dismissed, which needs no telling
            if (exitCode !== 0 && exitCode !== 126)
                Toaster.toast(Tr.tr("Couldn't end %1").arg(root.killName), killErr.text.trim(), "error", Toast.Error);
            root.refresh();
        }
    }

    Timer {
        id: retry

        interval: 2000
        repeat: false
        onTriggered: root.refresh()
    }

    // A question left open on a row is dropped after a while, so a later click cannot end something by surprise
    Timer {
        id: confirmTimeout

        interval: 6000
        onTriggered: root.confirmPid = -1
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            SearchBar {
                id: search

                Layout.fillWidth: true
                topPadding: Tokens.padding.medium
                bottomPadding: Tokens.padding.medium
                placeholderText: Tr.tr("Search by name, command or PID")
                bg.color: Colours.tPalette.m3surfaceContainerHigh
                onTextChanged: root.query = text
                Keys.onEscapePressed: event => {
                    if (text !== "")
                        clear();
                    else
                        focus = false;
                    event.accepted = true;
                }
                Keys.onDownPressed: list.forceActiveFocus()
            }

            FilterChip {
                text: Tr.tr("Mine")
                checked: !root.showAll
                onClicked: root.showAll = false
            }

            FilterChip {
                text: Tr.tr("All")
                checked: root.showAll
                onClicked: root.showAll = true
            }

            StyledText {
                Layout.leftMargin: Tokens.spacing.small
                Layout.rightMargin: Tokens.spacing.small
                text: Tr.trN("%n process", "%n processes", root.visiblePids.length)
                color: Colours.palette.m3outline
                font: Tokens.font.label.medium
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: header.implicitHeight
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainerHigh

            RowLayout {
                id: header

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small + (list.interactive ? Tokens.padding.medium : 0)
                spacing: Tokens.spacing.small

                SortHeader {
                    Layout.leftMargin: 32 + Tokens.spacing.small
                    title: Tr.tr("Process")
                    sortKey: "name"
                    fillWidth: true
                    alignLeft: true
                }
                SortHeader {
                    title: Tr.tr("CPU")
                    sortKey: "cpu"
                    columnWidth: root.cpuWidth
                }
                SortHeader {
                    title: Tr.tr("Memory")
                    sortKey: "memoryBytes"
                    columnWidth: root.memoryWidth
                }
                SortHeader {
                    visible: root.hasGpu
                    title: Tr.tr("GPU")
                    sortKey: "gpu"
                    columnWidth: root.gpuWidth
                }
                SortHeader {
                    title: Tr.tr("Disk")
                    sortKey: "diskRate"
                    columnWidth: root.diskWidth
                }
                SortHeader {
                    title: Tr.tr("Network")
                    sortKey: "network"
                    columnWidth: root.networkWidth
                }
                Item {
                    Layout.preferredWidth: root.actionWidth
                }
            }
        }

        StyledListView {
            id: list

            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, root.maxListHeight)
            visible: root.visiblePids.length > 0
            clip: true
            spacing: 2
            interactive: contentHeight > height
            keyNavigationEnabled: false

            model: ScriptModel {
                values: root.visiblePids
            }

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: list
            }

            Keys.onUpPressed: root.moveSelection(-1)
            Keys.onDownPressed: root.moveSelection(1)
            // Delete asks, and Delete again (or Enter) ends it; with Shift it is a force quit
            Keys.onDeletePressed: event => {
                if (root.confirmPid !== -1 && root.confirmPid === root.selectedPid)
                    root.endProcess(root.selectedPid, !!(event.modifiers & Qt.ShiftModifier));
                else
                    root.askToEnd(root.selectedPid);
            }
            Keys.onReturnPressed: event => {
                if (root.confirmPid !== -1)
                    root.endProcess(root.confirmPid, !!(event.modifiers & Qt.ShiftModifier));
            }
            Keys.onEscapePressed: event => {
                if (root.confirmPid !== -1)
                    root.confirmPid = -1;
                else
                    root.selectedPid = -1;
                event.accepted = true;
            }

            delegate: ProcessRow {}
        }

        StyledText {
            id: emptyState

            Layout.alignment: Qt.AlignHCenter
            visible: root.visiblePids.length === 0
            topPadding: Tokens.padding.large
            bottomPadding: Tokens.padding.large
            text: root.processes.length === 0 ? Tr.tr("Reading processes…") : root.query ? Tr.tr("No processes match \"%1\"").arg(root.query) : Tr.tr("Nothing to show")
            color: Colours.palette.m3outline
            font: Tokens.font.body.small
        }
    }

    component ProcessRow: Item {
        id: row

        required property int modelData
        readonly property var proc: root.byPid[modelData] ?? null
        readonly property bool selected: root.selectedPid === modelData
        readonly property bool confirming: root.confirmPid === modelData
        readonly property bool canEnd: !!proc && !proc.kernel && modelData > 1
        readonly property var app: root.appFor(proc)
        readonly property string icon: app?.icon ?? ""
        // An Electron process is listed by the app it belongs to; "electron" says nothing
        readonly property string title: (proc?.app && app?.name) || (proc?.name ?? "")

        width: list.width - (list.interactive ? Tokens.padding.medium : 0)
        implicitHeight: 48

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.medium
            color: row.confirming ? Qt.alpha(Colours.palette.m3error, 0.14) : row.selected ? Colours.palette.m3secondaryContainer : "transparent"

            StateLayer {
                id: rowLayer

                acceptedButtons: Qt.LeftButton | Qt.RightButton
                color: row.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                onClicked: event => {
                    list.forceActiveFocus();
                    if (event.button === Qt.RightButton)
                        root.askToEnd(row.modelData);
                    else {
                        root.selectedPid = row.selected ? -1 : row.modelData;
                        if (!row.confirming)
                            root.confirmPid = -1;
                    }
                }
                onDoubleClicked: root.askToEnd(row.modelData)
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.small
            anchors.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.small

            StyledRect {
                implicitWidth: 32
                implicitHeight: 32
                radius: Tokens.rounding.full
                color: Colours.tPalette.m3surfaceContainerHighest

                IconImage {
                    anchors.centerIn: parent
                    visible: !!row.icon
                    asynchronous: true
                    implicitSize: 22
                    source: row.icon
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    visible: !row.icon
                    text: row.proc?.kernel ? "memory" : row.proc?.mine ? "terminal" : "admin_panel_settings"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.small
                }
            }

            ColumnLayout {
                // Takes whatever the fixed columns leave, never more: a long command line would otherwise
                // widen it and push the figures out of line with the header
                Layout.fillWidth: true
                Layout.preferredWidth: 0
                Layout.minimumWidth: 0
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: row.title
                    font: Tokens.font.body.medium
                    color: row.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: row.confirming ? (row.proc?.mine ? Tr.tr("End this process? Force quit if it won't close") : Tr.tr("Owned by another user - you'll be asked for your password")) : `${row.proc?.pid ?? ""}  ·  ${row.proc?.command ?? ""}`
                    font: Tokens.font.label.small
                    color: row.confirming ? Colours.palette.m3error : Colours.palette.m3outline
                    elide: Text.ElideRight
                }
            }

            // The figures make way for the question while a row is asking it
            UsageCell {
                visible: !row.confirming
                columnWidth: root.cpuWidth
                text: `${Number(row.proc?.cpu ?? 0).toFixed(1)}%`
                fraction: Math.min(1, (row.proc?.cpu ?? 0) / 100)
                dim: (row.proc?.cpu ?? 0) < 0.05
            }

            UsageCell {
                visible: !row.confirming
                columnWidth: root.memoryWidth
                text: root.formatBytes(row.proc?.memoryBytes ?? 0)
                fraction: (row.proc?.memoryBytes ?? 0) / root.maxMemory
                barColour: Colours.palette.m3secondary
                dim: (row.proc?.memoryBytes ?? 0) === 0
            }

            UsageCell {
                visible: !row.confirming && root.hasGpu
                columnWidth: root.gpuWidth
                text: row.proc?.gpu == null ? "—" : `${Number(row.proc.gpu).toFixed(0)}%`
                fraction: Math.min(1, (row.proc?.gpu ?? 0) / 100)
                dim: !row.proc?.gpu
            }

            UsageCell {
                visible: !row.confirming
                columnWidth: root.diskWidth
                text: root.formatRate(row.proc?.diskRate ?? 0)
                showBar: false
                dim: (row.proc?.diskRate ?? 0) < 1024
            }

            UsageCell {
                visible: !row.confirming
                columnWidth: root.networkWidth
                text: root.formatRate(row.proc?.network ?? 0)
                showBar: false
                dim: (row.proc?.network ?? 0) < 1024
            }

            Item {
                visible: !row.confirming
                Layout.preferredWidth: root.actionWidth
                Layout.fillHeight: true

                IconButton {
                    anchors.centerIn: parent
                    visible: row.canEnd
                    icon: "close"
                    type: IconButton.Text
                    opacity: row.selected || rowLayer.containsMouse || hovered ? 1 : 0.3
                    onClicked: root.askToEnd(row.modelData)

                    Behavior on opacity {
                        Anim {}
                    }
                }
            }

            TextButton {
                visible: row.confirming
                text: Tr.tr("Cancel")
                type: ButtonBase.Text
                onClicked: root.confirmPid = -1
            }

            TextButton {
                visible: row.confirming
                text: Tr.tr("End")
                type: ButtonBase.Filled
                inactiveColour: Colours.palette.m3error
                inactiveOnColour: Colours.palette.m3onError
                onClicked: root.endProcess(row.modelData, false)
            }

            TextButton {
                visible: row.confirming
                text: Tr.tr("Force quit")
                type: ButtonBase.Tonal
                inactiveColour: Colours.palette.m3errorContainer
                inactiveOnColour: Colours.palette.m3onErrorContainer
                onClicked: root.endProcess(row.modelData, true)
            }
        }
    }

    component UsageCell: ColumnLayout {
        id: cell

        property string text
        property real fraction
        property real columnWidth
        property bool dim
        property bool showBar: true
        property color barColour: root.heatColour(fraction)

        Layout.preferredWidth: columnWidth
        Layout.minimumWidth: columnWidth
        Layout.maximumWidth: columnWidth
        spacing: 3

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            text: cell.text
            font: Tokens.font.body.small
            color: cell.dim ? Colours.palette.m3outline : Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.preferredHeight: 3
            // Kept in place when hidden, so every figure in a row sits on the same line
            opacity: cell.showBar ? 1 : 0
            radius: height / 2
            color: Colours.tPalette.m3surfaceContainerHighest

            StyledRect {
                anchors.left: parent.left
                height: parent.height
                width: Math.max(cell.fraction > 0.005 ? height : 0, parent.width * Math.min(1, cell.fraction))
                radius: parent.radius
                color: cell.barColour

                Behavior on width {
                    Anim {}
                }
            }
        }
    }

    component FilterChip: TextButton {
        type: checked ? ButtonBase.Filled : ButtonBase.Tonal
        horizontalPadding: Tokens.padding.large
        verticalPadding: Tokens.padding.small
    }

    component SortHeader: ButtonBase {
        id: sortHeader

        property string title
        property string sortKey
        property bool fillWidth
        property bool alignLeft
        property real columnWidth
        readonly property bool active: root.sortKey === sortKey

        Layout.preferredWidth: fillWidth ? 0 : columnWidth
        Layout.minimumWidth: fillWidth ? 0 : columnWidth
        Layout.maximumWidth: fillWidth ? Number.POSITIVE_INFINITY : columnWidth
        Layout.fillWidth: fillWidth
        implicitWidth: fillWidth ? 0 : columnWidth
        implicitHeight: 32
        type: ButtonBase.Text
        radius: Tokens.rounding.full
        radiusMorph: false
        onClicked: root.setSort(sortKey)

        RowLayout {
            anchors.fill: parent
            layoutDirection: sortHeader.alignLeft ? Qt.LeftToRight : Qt.RightToLeft
            spacing: 2

            StyledText {
                text: sortHeader.title
                font: Tokens.font.label.medium
                color: sortHeader.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
            }

            MaterialIcon {
                visible: sortHeader.active
                text: root.sortDescending ? "arrow_downward" : "arrow_upward"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.small
            }

            Item {
                Layout.fillWidth: true
            }
        }
    }
}
