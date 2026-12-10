pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.services

// The to-do list: the third tab of the notification popout (see modules/notifpopout/Content.qml),
// with a list-of-lists tab strip, the tasks in the chosen list (wrapping properly, unlike the
// one-line launcher entries), and an add-task field. Click a task's text to rename it in place;
// the clock icon opens the small deadline/reminder editor underneath it.
Item {
    id: root

    required property bool open
    required property ScreenState screenState
    // Which list is showing. Starts on the one last worked in - which outlives this item, so
    // closing the sidebar, switching tabs or restarting the shell all come back to it rather than
    // to the first list. Falls back to the default list if the chosen one was deleted.
    property string selectedListId: Todo.lastListId
    // The task currently being renamed inline, or "" for none
    property string editingId: ""
    // The task whose deadline/reminder editor is open, or "" for none
    property string schedulingId: ""
    // NOTE(fork): the task whose description and subtasks are open for editing, if any
    property string detailsId: ""
    // NOTE(fork): the task whose action strip (schedule, details, delete) is open
    property string actionsId: ""
    // NOTE(fork): rows only glide and grow for something done to the list itself: a task added,
    // ticked, removed, renamed or scheduled. A row changing size because the list did (the sidebar
    // opening at a new width rewraps a long task) is placed at once. Animated, the row's background
    // grew slowly while its text was already full height, and a long task's later lines were
    // drawn over the task below until it caught up
    property bool animateRows
    property bool addingList: false
    // NOTE(fork): the list being renamed in the field under the tabs, "" while none is
    property string renamingListId
    // A tab being dragged to another place: which list, from where, to where, and how far it has
    // been carried. The others slide aside as it passes them; the order is only saved on release
    property string dragListId
    property int dragFrom: -1
    property int dragTo: -1
    property real dragDx
    property real dragWidth

    function startRename(id: string): void {
        root.addingList = false;
        root.renamingListId = id;
        listField.text = Todo.listName(id);
        listField.forceActiveFocus();
        listField.selectAll();
    }

    readonly property var currentTasks: {
        Todo.revision; // re-evaluate when tasks change
        const listId = root.selectedListId;
        const tasks = Todo.tasks.filter(t => t.listId === listId);
        // Not done first (soonest deadline first, then no deadline), done tasks last
        // NOTE(fork): anything else equal keeps the order the tasks were added in. The engine's
        // sort doesn't keep equal items in place, so ticking one task off reshuffled the rest
        const order = new Map(tasks.map((t, i) => [t.id, i]));
        return tasks.slice().sort((a, b) => {
            if (a.done !== b.done)
                return a.done ? 1 : -1;
            // NOTE(fork): the one just ticked off heads the done ones, newest first
            if (a.done)
                return (b.doneAt ?? 0) - (a.doneAt ?? 0) || order.get(a.id) - order.get(b.id);
            if (!a.deadline !== !b.deadline)
                return a.deadline ? -1 : 1;
            return a.deadline.localeCompare(b.deadline) || order.get(a.id) - order.get(b.id);
        });
    }

    // How the list on show divides up, for the ring in the header. An overdue task counts as
    // overdue only, so the three parts add up to the whole list.
    readonly property int totalTasks: root.currentTasks.length
    readonly property int doneTasks: root.currentTasks.filter(t => t.done).length
    readonly property int overdueTasks: root.currentTasks.filter(t => root.isOverdue(t)).length
    readonly property int todoTasks: root.totalTasks - root.doneTasks - root.overdueTasks

    function rowsChanging(): void {
        root.animateRows = true;
        rowsSettle.restart();
    }

    function formatDate(iso: string): string {
        if (!iso)
            return "";

        const d = new Date(iso);
        if (Number.isNaN(d.getTime()))
            return "";

        const now = new Date();
        const sameYear = d.getFullYear() === now.getFullYear();
        return d.toLocaleString(Qt.locale(), sameYear ? "d MMM, HH:mm" : "d MMM yyyy, HH:mm");
    }

    function isOverdue(task: var): bool {
        if (!task.deadline || task.done)
            return false;

        const at = Date.parse(task.deadline);
        return !Number.isNaN(at) && at < Date.now();
    }

    // The fixed offsets on offer before the deadline, besides the deadline itself and a custom time
    function reminderOffsets(): var {
        return [
            {
                label: Tr.tr("5 minutes before"),
                // NOTE(fork): for the chips, under "Remind me before"
                short: Tr.trCtx("5 min", "reminder before the deadline"),
                ms: 5 * 60000
            },
            {
                label: Tr.tr("30 minutes before"),
                // NOTE(fork): for the chips, under "Remind me before"
                short: Tr.trCtx("30 min", "reminder before the deadline"),
                ms: 30 * 60000
            },
            {
                label: Tr.tr("1 hour before"),
                // NOTE(fork): for the chips, under "Remind me before"
                short: Tr.trCtx("1 hour", "reminder before the deadline"),
                ms: 60 * 60000
            },
            {
                label: Tr.tr("1 day before"),
                // NOTE(fork): for the chips, under "Remind me before"
                short: Tr.trCtx("1 day", "reminder before the deadline"),
                ms: 24 * 60 * 60000
            },
            {
                label: Tr.tr("1 week before"),
                // NOTE(fork): for the chips, under "Remind me before"
                short: Tr.trCtx("1 week", "reminder before the deadline"),
                ms: 7 * 24 * 60 * 60000
            }
        ];
    }

    onEditingIdChanged: root.rowsChanging()
    onSchedulingIdChanged: root.rowsChanging()
    // Remembered across sessions rather than only for as long as this item lives (see
    // services/Todo.qml). Not a two-way binding: selectedListId is set from here too
    onSelectedListIdChanged: Todo.selectList(root.selectedListId)

    onOpenChanged: {
        if (open) {
            root.editingId = "";
            root.schedulingId = "";
            root.addingList = false;
            root.renamingListId = "";
            if (!Todo.lists.some(l => l.id === root.selectedListId))
                root.selectedListId = Todo.defaultListId;
            addField.forceActiveFocus();
        }
    }

    focus: true

    Keys.onEscapePressed: {
        if (root.schedulingId !== "") {
            root.schedulingId = "";
        } else if (root.editingId !== "") {
            root.editingId = "";
        } else {
            root.screenState.sidebar = false;
        }
    }

    Timer {
        id: rowsSettle

        interval: 700
        onTriggered: root.animateRows = false
    }

    // Underneath everything else, so it only ever sees a click that nothing above it wanted -
    // blank space in the panel, not a tap on some other row or button. Closing the rename field
    // this way discards whatever was typed, since it is never saved without pressing enter.
    MouseArea {
        anchors.fill: parent

        onClicked: {
            root.editingId = "";
            root.schedulingId = "";
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        // NOTE(fork): the lists as pills in one track, the one on show saying how far through it
        // is ("To-Do 2/6"), and a round add button on the right that goes to the add-task field.
        // A new list is made from the small + at the end of the track. This replaced a strip of
        // separate list tabs beside a ring of done, overdue and left
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            ColumnLayout {
                id: header

                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    // NOTE(fork): as wide as its tabs, until the add button needs the room - then it
                    // gives way and scrolls, rather than pushing the button off the side
                    StyledRect {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.maximumWidth: implicitWidth
                        implicitWidth: tabFlick.contentWidth + Tokens.padding.extraSmall * 2
                        implicitHeight: tabRow.implicitHeight + Tokens.padding.extraSmall * 2
                        radius: Tokens.rounding.full
                        color: "transparent"
                        border.width: 1
                        border.color: Colours.palette.m3outlineVariant

                        StyledFlickable {
                            id: tabFlick

                            anchors.fill: parent
                            anchors.margins: Tokens.padding.extraSmall
                            contentWidth: tabRow.implicitWidth
                            flickableDirection: Flickable.HorizontalFlick
                            clip: true

                            // NOTE(fork): one pill for the list on show, shared by every tab, that
                            // travels to the one picked like a drop of something thick: the edge
                            // on the side it is heading leads, the other drags behind and catches
                            // up, so it stretches out (thinning a little) on the way and pulls back
                            // together once there. Each edge eases after its target every frame,
                            // so it follows the tab as its label grows too
                            StyledRect {
                                id: goop

                                readonly property Item target: tabRep.count > 0 ? tabRep.itemAt(Math.max(0, Todo.lists.findIndex(l => l.id === root.selectedListId))) : null
                                readonly property real targetLeft: target ? tabRow.x + target.x + target.shift : 0
                                readonly property real targetRight: target ? targetLeft + target.width : 0
                                property real edgeL: targetLeft
                                property real edgeR: targetRight
                                property bool placed
                                readonly property real stretch: Math.max(0, (edgeR - edgeL) - (targetRight - targetLeft))

                                x: edgeL
                                width: Math.max(0, edgeR - edgeL)
                                height: (target?.height ?? 0) * (1 - Math.min(0.22, stretch / Math.max(1, (target?.width ?? 1) * 3)))
                                y: tabRow.y + ((target?.height ?? 0) - height) / 2
                                radius: Tokens.rounding.full
                                color: Colours.palette.m3primary
                                visible: target !== null

                                // The tab picked is scrolled into view, when the track is too short for them all
                                function reveal(): void {
                                    if (!target)
                                        return;
                                    const pad = Tokens.padding.small;
                                    const maxX = Math.max(0, tabFlick.contentWidth - tabFlick.width);
                                    if (targetLeft - pad < tabFlick.contentX)
                                        tabFlick.contentX = Math.max(0, targetLeft - pad);
                                    else if (targetRight + pad > tabFlick.contentX + tabFlick.width)
                                        tabFlick.contentX = Math.min(maxX, targetRight + pad - tabFlick.width);
                                }

                                onTargetChanged: {
                                    if (!placed && target) {
                                        edgeL = targetLeft;
                                        edgeR = targetRight;
                                        placed = true;
                                    }
                                    Qt.callLater(reveal);
                                }
                                onTargetRightChanged: Qt.callLater(reveal)

                                FrameAnimation {
                                    running: goop.placed && (Math.abs(goop.edgeL - goop.targetLeft) > 0.3 || Math.abs(goop.edgeR - goop.targetRight) > 0.3)
                                    onTriggered: {
                                        if (!PowerSaving.animations) {
                                            goop.edgeL = goop.targetLeft;
                                            goop.edgeR = goop.targetRight;
                                            return;
                                        }
                                        const dt = Math.min(frameTime, 0.05);
                                        // The edge out in front moves fast, the one behind slow
                                        const goingRight = goop.targetLeft > goop.edgeL;
                                        const fast = 1 - Math.exp(-16 * dt);
                                        const slow = 1 - Math.exp(-7 * dt);
                                        const l = goop.edgeL + (goop.targetLeft - goop.edgeL) * (goingRight ? slow : fast);
                                        const r = goop.edgeR + (goop.targetRight - goop.edgeR) * (goingRight ? fast : slow);
                                        goop.edgeL = Math.abs(l - goop.targetLeft) < 0.3 ? goop.targetLeft : l;
                                        goop.edgeR = Math.abs(r - goop.targetRight) < 0.3 ? goop.targetRight : r;
                                    }
                                }
                            }

                            RowLayout {
                                id: tabRow

                                spacing: Tokens.spacing.extraSmall

                                Repeater {
                                    id: tabRep

                                    model: Todo.lists

                                    StyledRect {
                                        id: tab

                                        required property var modelData
                                        required property int index
                                        readonly property bool current: modelData.id === root.selectedListId
                                        readonly property bool dragged: root.dragListId === modelData.id
                                        // How far it is drawn from its place in the row: under the
                                        // pointer while dragged, a step aside while one passes it
                                        readonly property real shift: {
                                            if (root.dragListId === "")
                                                return 0;
                                            if (dragged)
                                                return root.dragDx;
                                            const step = root.dragWidth + tabRow.spacing;
                                            if (root.dragFrom < root.dragTo && index > root.dragFrom && index <= root.dragTo)
                                                return -step;
                                            if (root.dragFrom > root.dragTo && index >= root.dragTo && index < root.dragFrom)
                                                return step;
                                            return 0;
                                        }
                                        property real shownShift: shift

                                        implicitWidth: tabLabel.implicitWidth + Tokens.padding.large * 2
                                        implicitHeight: tabLabel.implicitHeight + Tokens.padding.small * 2
                                        radius: Tokens.rounding.full
                                        color: "transparent"
                                        z: dragged ? 2 : 0
                                        scale: dragged ? 1.06 : 1
                                        transform: Translate {
                                            x: tab.shownShift
                                        }

                                        Behavior on shownShift {
                                            enabled: !tab.dragged && root.dragListId !== ""

                                            Anim {
                                                type: Anim.FastSpatial
                                            }
                                        }

                                        Behavior on scale {
                                            Anim {
                                                type: Anim.FastSpatial
                                            }
                                        }

                                        // Tap to show it, double-tap to rename it, hold and drag to move it
                                        StateLayer {
                                            id: tabMouse

                                            property real startX

                                            function finish(): void {
                                                if (!tab.dragged)
                                                    return;
                                                const id = root.dragListId;
                                                const to = root.dragTo;
                                                root.dragListId = "";
                                                root.dragFrom = -1;
                                                root.dragTo = -1;
                                                root.dragDx = 0;
                                                tabFlick.interactive = true;
                                                Todo.moveList(id, to);
                                            }

                                            radius: parent.radius
                                            color: tab.current ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                                            pressAndHoldInterval: 350
                                            preventStealing: tab.dragged
                                            cursorShape: tab.dragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                            onClicked: root.selectedListId = tab.modelData.id
                                            onDoubleClicked: root.startRename(tab.modelData.id)
                                            onPressAndHold: e => {
                                                if (Todo.lists.length < 2)
                                                    return;
                                                startX = mapToItem(tabRow, e.x, e.y).x;
                                                root.selectedListId = tab.modelData.id;
                                                root.dragWidth = tab.width;
                                                root.dragFrom = tab.index;
                                                root.dragTo = tab.index;
                                                root.dragDx = 0;
                                                root.dragListId = tab.modelData.id;
                                                tabFlick.interactive = false;
                                            }
                                            onPositionChanged: e => {
                                                if (!tab.dragged)
                                                    return;
                                                const x = mapToItem(tabRow, e.x, e.y).x;
                                                // Kept within the row, give or take a little
                                                const minDx = -tab.x - 6;
                                                const maxDx = tabRow.width - tab.x - tab.width + 6;
                                                root.dragDx = Math.max(minDx, Math.min(maxDx, x - startX));
                                                // Its place is after every other tab whose middle it has passed
                                                const centre = tab.x + root.dragDx + tab.width / 2;
                                                let to = 0;
                                                for (let i = 0; i < tabRep.count; i++) {
                                                    const other = tabRep.itemAt(i);
                                                    if (i !== tab.index && other && other.x + other.width / 2 < centre)
                                                        to++;
                                                }
                                                root.dragTo = to;
                                            }
                                            onReleased: finish()
                                            onCanceled: finish()
                                        }

                                        StyledText {
                                            id: tabLabel

                                            anchors.centerIn: parent
                                            // The default list goes by To-Do, as the list on its own
                                            text: {
                                                const name = tab.modelData.id === Todo.defaultListId && Todo.lists.length === 1 && tab.modelData.name === Tr.tr("Tasks") ? Tr.tr("To-Do") : tab.modelData.name;
                                                return tab.current ? `${name} ${root.doneTasks}/${root.totalTasks}` : name;
                                            }
                                            color: tab.current ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                                            font: Tokens.font.label.builders.large.weight(Font.DemiBold).build()

                                            Behavior on color {
                                                CAnim {}
                                            }
                                        }
                                    }
                                }

                                IconButton {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.leftMargin: Tokens.spacing.extraSmall
                                    icon: "playlist_add"
                                    type: IconButton.Text
                                    isRound: true
                                    font: Tokens.font.icon.small
                                    padding: Tokens.padding.extraSmall
                                    inactiveOnColour: Colours.palette.m3outline

                                    onClicked: {
                                        root.renamingListId = "";
                                        listField.text = "";
                                        root.addingList = true;
                                        listField.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    // Goes to the add-task field at the bottom
                    StyledRect {
                        id: addTaskBtn

                        implicitWidth: 44
                        implicitHeight: 44
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primary

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: "add"
                            color: Colours.palette.m3onPrimary
                            fontStyle: Tokens.font.icon.medium
                        }

                        StateLayer {
                            radius: Tokens.rounding.full
                            color: Colours.palette.m3onPrimary
                            onClicked: addField.forceActiveFocus()
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: opacity > 0
                    opacity: root.addingList || root.renamingListId !== "" ? 1 : 0
                    spacing: Tokens.spacing.small

                    Behavior on opacity {
                        Anim {
                            type: Anim.FastEffects
                        }
                    }

                    StyledTextField {
                        id: listField

                        Layout.fillWidth: true
                        placeholderText: root.renamingListId !== "" ? Tr.tr("New name") : Tr.tr("List name")

                        onAccepted: {
                            if (root.renamingListId !== "") {
                                Todo.renameList(root.renamingListId, text);
                            } else if (text.trim()) {
                                root.selectedListId = Todo.addList(text);
                            }
                            text = "";
                            root.addingList = false;
                            root.renamingListId = "";
                        }
                    }

                    IconButton {
                        icon: "close"
                        type: IconButton.Text
                        isRound: true
                        font: Tokens.font.icon.small

                        onClicked: {
                            listField.text = "";
                            root.addingList = false;
                            root.renamingListId = "";
                        }
                    }
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: 2
            radius: 1
            color: Colours.palette.m3outlineVariant
        }

        // A done task sits struck through at the bottom until cleared by hand, deleted one at a
        // time, or swept away by the auto-clear setting. Deleting the list is only offered for
        // non-default lists.
        //
        // Under the header rather than in it, and a flow rather than a row: these two labels are
        // the widest things in the panel, and in a layout a button that cannot stretch makes its
        // own width a floor the whole column has to honour. Beside the ring they did not fit, so
        // every row in the column - the tasks, the add field - was laid out past the panel's
        // right edge and clipped there, and the ring lost its right side. Down here they have the
        // panel's full width, and a flow sets no floor: on a narrower panel still, the second
        // wraps under the first instead of pushing everything out of the panel
        // NOTE(fork): what can be done to the list on show, as small tonal pills: rename it, clear
        // what is done in it (with how many that is), and - for any but the default list - delete it,
        // in the error colours. Lists are moved by holding a tab and dragging it
        Flow {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            ListAction {
                icon: "edit"
                text: Tr.tr("Rename")
                onClicked: root.startRename(root.selectedListId)
            }

            ListAction {
                readonly property int count: root.currentTasks.filter(t => t.done).length

                visible: count > 0
                icon: "done_all"
                text: Tr.tr("Clear %1 done").arg(count)
                onClicked: Todo.clearCompleted(root.selectedListId)
            }

            ListAction {
                visible: root.selectedListId !== Todo.defaultListId
                icon: "delete"
                text: Tr.tr("Delete list")
                inactiveColour: Colours.palette.m3errorContainer
                inactiveOnColour: Colours.palette.m3onErrorContainer

                onClicked: {
                    root.renamingListId = "";
                    Todo.removeList(root.selectedListId);
                    root.selectedListId = Todo.defaultListId;
                }
            }
        }

        VerticalFadeFlickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 40
            contentHeight: taskList.implicitHeight
            clip: true

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: Tokens.padding.large
                visible: root.currentTasks.length === 0
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("Nothing here yet")
                color: Colours.palette.m3outline
            }

            // NOTE(fork): each row places itself from where it is in the list and glides there, so
            // completing a task carries it to its spot at the bottom. This was a Column, but the
            // keyed model below moves rows rather than rebuilding them, and a Column keeps rows in
            // the order they were made, not the list's: ticking one off shuffled the rest
            Item {
                id: taskList

                readonly property real spacing: Tokens.spacing.small
                // Where each row goes, by task id: the rows before it in the list's own order,
                // stacked. Worked out here in one go from `currentTasks` and the heights the rows
                // report, rather than by each row looking up the ones above it, which during a move
                // could find the wrong row and leave rows overlapping or gapped
                property var heights: ({})
                property var offsets: ({})
                property real total

                function relayout(): void {
                    // NOTE(fork): measured afresh from the rows themselves, not only from the heights
                    // they last reported: a long task that wrapped after it reported (the sidebar
                    // settling its width as it opens) kept its one-line height, and the task under it
                    // was drawn over its second and later lines
                    const live = {};
                    for (let i = 0; i < taskRepeater.count; i++) {
                        const it = taskRepeater.itemAt(i);
                        if (it?.modelData)
                            live[it.modelData.id] = it.implicitHeight;
                    }
                    const o = {};
                    let y = 0;
                    for (const t of root.currentTasks) {
                        o[t.id] = y;
                        y += (live[t.id] ?? taskList.heights[t.id] ?? 0) + taskList.spacing;
                    }
                    taskList.offsets = o;
                    taskList.total = Math.max(0, y - taskList.spacing);
                }

                function setHeight(id: string, h: real): void {
                    if (taskList.heights[id] === h)
                        return;
                    const next = Object.assign({}, taskList.heights);
                    next[id] = h;
                    taskList.heights = next;
                    taskList.relayout();
                }

                anchors.left: parent.left
                anchors.right: parent.right
                implicitHeight: taskList.total
                // A new width rewraps the tasks, so they are placed again once it has settled
                onWidthChanged: Qt.callLater(taskList.relayout)
                onVisibleChanged: Qt.callLater(taskList.relayout)

                // NOTE(fork): which list the rows are of, to tell a switch from an edit
                property string shownListId: root.selectedListId
                // The order the rows were last in, and whether they are moving to a new one now:
                // the only time a row slides to its place
                property string order: ""
                property bool reordering

                Timer {
                    id: reorderSettle

                    interval: 700
                    onTriggered: taskList.reordering = false
                }

                Connections {
                    function onCurrentTasksChanged(): void {
                        // Another list is a new set of rows, placed at their size at once. Animated
                        // like an edit, each new row grew from short to its full height over half a
                        // second, and the rows under it - placed by those part-grown heights - sat
                        // over one another until it finished
                        const order = root.currentTasks.map(t => t.id).join(",");
                        if (taskList.shownListId !== root.selectedListId) {
                            taskList.shownListId = root.selectedListId;
                            rowsSettle.stop();
                            root.animateRows = false;
                            taskList.reordering = false;
                        } else {
                            root.rowsChanging();
                            if (order !== taskList.order) {
                                taskList.reordering = true;
                                reorderSettle.restart();
                            }
                        }
                        taskList.order = order;
                        taskList.relayout();
                    }

                    target: root
                }

                // A deleted task just disappears; the others glide into its old spot
                //
                // NOTE(fork): a row's fade-in is the row's own animation. It was an `add` transition
                // on the old Column, which cancelled it when the list changed again under it and
                // left the row parked at half opacity; a value source always lands on its end value
                Repeater {
                    id: taskRepeater

                    // Keyed by id, so an unrelated task changing (done, deadline, ...) doesn't
                    // destroy and recreate every other row's delegate - that churn is what left
                    // a freshly (re)created row's layer stuck on its first, pre-blend paint
                    // (looking flat and grey) until something else forced it to repaint
                    model: ScriptModel {
                        values: root.currentTasks
                        objectProp: "id"
                    }

                    // NOTE(fork): each task a pill of its own, tinted in turn with the scheme's primary,
                    // a neutral and its tertiary (from the task's id, so ticking one off does not
                    // repaint the rest), its circle in the same colour. Overdue tints with the error
                    // colour; done fades back to plain. These were rows joined into one surface
                    StyledRect {
                        id: rowBg

                        required property var modelData
                        required property int index
                        readonly property color accent: {
                            if (rowBg.modelData.done)
                                return Colours.palette.m3outline;
                            if (root.isOverdue(rowBg.modelData))
                                return Colours.palette.m3error;
                            let h = 0;
                            for (const c of String(rowBg.modelData.id))
                                h = (h * 31 + c.charCodeAt(0)) % 997;
                            return [Colours.palette.m3primary, Colours.palette.m3onSurfaceVariant, Colours.palette.m3tertiary][h % 3];
                        }
                        // Pill ends while the task is one line; a wrapped one or one with its editor
                        // open keeps them from going lopsided
                        readonly property real pillRadius: Math.min(rowBg.height / 2, Tokens.rounding.extraLarge)
                        // Glides only once it has been placed, so rows don't fly in from the top
                        property bool placed

                        y: taskList.offsets[rowBg.modelData.id] ?? 0
                        width: taskList.width
                        height: implicitHeight
                        implicitHeight: row.implicitHeight + Tokens.padding.medium * 2

                        Component.onCompleted: {
                            taskList.setHeight(rowBg.modelData.id, rowBg.implicitHeight);
                            Qt.callLater(() => rowBg.placed = true);
                        }

                        onImplicitHeightChanged: {
                            taskList.setHeight(rowBg.modelData.id, rowBg.implicitHeight);
                            Qt.callLater(taskList.relayout);
                        }

                        color: Qt.tint(Colours.palette.m3surfaceContainerHigh, Qt.alpha(rowBg.accent, rowBg.modelData.done ? 0.04 : 0.26))
                        clip: true
                        // Without this the translucent fill blends twice (itself over whatever's
                        // behind it, then that result blended again) until something forces a
                        // repaint, which is what left rows looking darker/greyed out until the
                        // list changed again - see ContentWindow.qml for the same fix elsewhere
                        layer.enabled: true
                        radius: rowBg.pillRadius

                        Behavior on color {
                            CAnim {}
                        }

                        // Shows the ⋯ while the pointer is on the task
                        HoverHandler {
                            id: rowHover
                        }

                        // NOTE(fork): slides only when the list's order changed (a task ticked off going
                        // to the done ones, one added). A row growing or shrinking above moves this one
                        // in step with it instead, frame for frame: sliding there too chained one
                        // animation after another, so the rows below trailed behind a task opening and
                        // sat under it, and one switched off part way stopped short and left a gap
                        Behavior on y {
                            enabled: rowBg.placed && taskList.reordering

                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }

                        // The row fades itself in rather than the list fading it: a value source
                        // runs to its end whatever the list does meanwhile
                        Anim on opacity {
                            from: 0
                            to: 1
                            type: Anim.FastEffects
                        }

                        // NOTE(fork): the row's own height is not animated: what opens inside it (the
                        // actions, Schedule, Details) unfolds itself (see Reveal below), so the row and the
                        // rows under it follow that exactly rather than chasing it

                        ColumnLayout {
                            id: row

                            property var modelData: rowBg.modelData
                            // The action strip shows for the task whose ⋯ was pressed, and stays while
                            // one of its editors is open
                            readonly property bool actionsOpen: root.actionsId === modelData.id || root.schedulingId === modelData.id || root.detailsId === modelData.id

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Tokens.padding.medium
                            anchors.leftMargin: Tokens.padding.large
                            anchors.rightMargin: Tokens.padding.large
                            spacing: 0

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            IconButton {
                                id: doneBtn

                                Layout.alignment: Qt.AlignTop
                                icon: row.modelData.done ? "check_circle" : "radio_button_unchecked"
                                type: IconButton.Text
                                isRound: true
                                font: Tokens.font.icon.medium
                                inactiveOnColour: row.modelData.done ? Colours.palette.m3primary : rowBg.accent

                                onClicked: {
                                    Todo.toggleDone(row.modelData.id);
                                    checkPop.restart();
                                }

                                // A little pop when the task is checked off or restored, rather than
                                // the icon just swapping instantly
                                SequentialAnimation {
                                    id: checkPop

                                    Anim {
                                        target: doneBtn.label
                                        property: "scale"
                                        to: 1.35
                                        type: Anim.FastSpatial
                                    }

                                    Anim {
                                        target: doneBtn.label
                                        property: "scale"
                                        to: 1
                                        type: Anim.FastSpatial
                                    }
                                }
                            }

                            ColumnLayout {
                                // Top-aligned, with the first line centred on the checkbox, so a
                                // one-line task sits level with its circle instead of below it
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: Math.max(0, (doneBtn.implicitHeight - titleMetrics.height) / 2)
                                // The same below, so a task that wraps has as much room under its
                                // last line as over its first
                                Layout.bottomMargin: Layout.topMargin
                                spacing: Tokens.spacing.extraSmall / 2

                                FontMetrics {
                                    id: titleMetrics

                                    font: Tokens.font.body.medium
                                }

                                Loader {
                                    Layout.fillWidth: true
                                    active: root.editingId === row.modelData.id
                                    visible: active
                                    opacity: active ? 1 : 0

                                    sourceComponent: StyledTextField {
                                        text: row.modelData.text

                                        Component.onCompleted: {
                                            forceActiveFocus();
                                            selectAll();
                                        }

                                        onAccepted: {
                                            Todo.editTask(row.modelData.id, {
                                                text
                                            });
                                            root.editingId = "";
                                        }

                                        onActiveFocusChanged: {
                                            if (!activeFocus)
                                                root.editingId = "";
                                        }
                                    }

                                    Behavior on opacity {
                                        Anim {
                                            type: Anim.FastEffects
                                        }
                                    }
                                }

                                // The point of this whole feature: the task's text wraps onto
                                // further lines instead of being cut off after one
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: root.editingId !== row.modelData.id
                                    text: row.modelData.text
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText

                                    // A done task is struck through, which needs building a new font value
                                    // rather than setting both a whole font and one of its sub-properties
                                    font: Qt.font({
                                        family: Tokens.font.body.medium.family,
                                        pointSize: Tokens.font.body.medium.pointSize,
                                        weight: Tokens.font.body.medium.weight,
                                        strikeout: row.modelData.done
                                    })

                                    color: row.modelData.done ? Colours.palette.m3outline : Colours.palette.m3onSurface

                                    Behavior on color {
                                        CAnim {}
                                    }

                                    TapHandler {
                                        onTapped: {
                                            root.schedulingId = "";
                                            root.detailsId = "";
                                            root.editingId = row.modelData.id;
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: row.modelData.deadline !== ""
                                    spacing: Tokens.spacing.small

                                    MaterialIcon {
                                        text: "event"
                                        color: root.isOverdue(row.modelData) ? Colours.palette.m3error : Colours.palette.m3outline
                                        fontStyle: Tokens.font.icon.small
                                    }

                                    StyledText {
                                        text: root.formatDate(row.modelData.deadline)
                                        color: root.isOverdue(row.modelData) ? Colours.palette.m3error : Colours.palette.m3outline
                                        font: Tokens.font.label.small
                                    }
                                }

                                // Every reminder gets its own line: there can be more than one
                                Repeater {
                                    model: row.modelData.reminders

                                    RowLayout {
                                        id: reminderRow

                                        required property var modelData

                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small

                                        MaterialIcon {
                                            text: "notifications"
                                            color: Colours.palette.m3outline
                                            fontStyle: Tokens.font.icon.small
                                        }

                                        StyledText {
                                            text: root.formatDate(reminderRow.modelData.at)
                                            color: Colours.palette.m3outline
                                            font: Tokens.font.label.small
                                        }
                                    }
                                }

                                // NOTE(fork): the task's description, a few lines of it at most here;
                                // the details editor has the whole thing
                                StyledText {
                                    Layout.fillWidth: true
                                    visible: (row.modelData.notes ?? "") !== "" && root.detailsId !== row.modelData.id
                                    text: row.modelData.notes ?? ""
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.body.small
                                }

                                // Subtasks, ticked off right here without opening anything
                                Repeater {
                                    model: root.detailsId === row.modelData.id ? [] : row.modelData.subtasks ?? []

                                    RowLayout {
                                        id: subRow

                                        required property var modelData

                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.extraSmall

                                        IconButton {
                                            icon: subRow.modelData.done ? "check_box" : "check_box_outline_blank"
                                            type: IconButton.Text
                                            isRound: true
                                            padding: Tokens.padding.extraSmall
                                            font: Tokens.font.icon.small
                                            inactiveOnColour: subRow.modelData.done ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                            onClicked: Todo.toggleSubtask(row.modelData.id, subRow.modelData.id)
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: subRow.modelData.text
                                            wrapMode: Text.Wrap
                                            textFormat: Text.PlainText
                                            color: subRow.modelData.done || row.modelData.done ? Colours.palette.m3outline : Colours.palette.m3onSurface
                                            font: Qt.font({
                                                family: Tokens.font.body.small.family,
                                                pointSize: Tokens.font.body.small.pointSize,
                                                weight: Tokens.font.body.small.weight,
                                                strikeout: subRow.modelData.done
                                            })
                                        }
                                    }
                                }
                            }

                            // NOTE(fork): one small button opens the task's actions underneath. They
                            // were a column of three buttons down every row, which made each row three
                            // buttons tall and took width from the text
                            IconButton {
                                id: moreBtn

                                // Level with the circle and the title's first line: it is smaller
                                // than the circle, and pinned to the top it sat above both
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: Math.max(0, (doneBtn.implicitHeight - moreBtn.implicitHeight) / 2)
                                icon: "more_horiz"
                                type: IconButton.Text
                                isRound: true
                                font: Tokens.font.icon.small
                                inactiveOnColour: row.actionsOpen ? Colours.palette.m3primary : Colours.palette.m3outline
                                // Out of the way until the pointer is on the task, like the reference's
                                // plain rows; kept while its actions are open
                                opacity: rowHover.hovered || row.actionsOpen ? 1 : 0
                                enabled: opacity > 0
                                onClicked: {
                                    if (row.actionsOpen) {
                                        root.actionsId = "";
                                        root.schedulingId = "";
                                        root.detailsId = "";
                                    } else {
                                        root.actionsId = row.modelData.id;
                                    }
                                }

                                Behavior on opacity {
                                    Anim {
                                        type: Anim.FastEffects
                                    }
                                }
                            }

                            // NOTE(fork): done with it, straight from the row
                            IconButton {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: Math.max(0, (doneBtn.implicitHeight - implicitHeight) / 2)
                                icon: "close"
                                type: IconButton.Text
                                isRound: true
                                font: Tokens.font.icon.small
                                inactiveOnColour: Colours.palette.m3onSurface
                                onClicked: Todo.removeTask(row.modelData.id)
                            }
                        }

                        Reveal {
                            shown: row.actionsOpen
                            Layout.leftMargin: doneBtn.implicitWidth + Tokens.spacing.small

                        RowLayout {
                            width: parent.width
                            spacing: Tokens.spacing.small

                            IconTextButton {
                                icon: "schedule"
                                text: Tr.tr("Schedule")
                                type: root.schedulingId === row.modelData.id ? TextButton.Filled : TextButton.Tonal
                                onClicked: {
                                    root.detailsId = "";
                                    root.schedulingId = root.schedulingId === row.modelData.id ? "" : row.modelData.id;
                                }
                            }

                            IconTextButton {
                                icon: "edit_note"
                                text: Tr.tr("Details")
                                type: root.detailsId === row.modelData.id ? TextButton.Filled : TextButton.Tonal
                                onClicked: {
                                    root.schedulingId = "";
                                    root.detailsId = root.detailsId === row.modelData.id ? "" : row.modelData.id;
                                }
                            }

                            // Keeps the two together on the left of the full-width strip
                            Item {
                                Layout.fillWidth: true
                            }
                        }
                        }

                        // NOTE(fork): the description and the subtask checklist, laid out under the title
                        // (lined up with it rather than the checkbox) as a plain multi-line note and a
                        // checklist, instead of a stack of outlined fields
                        Reveal {
                            shown: root.detailsId === row.modelData.id
                            Layout.leftMargin: doneBtn.implicitWidth + Tokens.spacing.small

                        Loader {
                            width: parent.width
                            active: parent.loaded
                            // A Loader only sizes what it loads to itself once told to: left to its
                            // natural width, the date picker ran off the task's right edge
                            onLoaded: item.width = Qt.binding(() => width)

                            sourceComponent: ColumnLayout {
                                id: details

                                function commitNotes(): void {
                                    const text = notesEdit.text.trim();
                                    if (text !== (row.modelData.notes ?? ""))
                                        Todo.editTask(row.modelData.id, {
                                            notes: text
                                        });
                                }

                                spacing: Tokens.spacing.small

                                StyledText {
                                    text: Tr.tr("Description")
                                    color: Colours.palette.m3primary
                                    font: Tokens.font.label.medium
                                }

                                StyledRect {
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(notesEdit.implicitHeight, 56) + Tokens.padding.medium * 2
                                    radius: Tokens.rounding.medium
                                    color: Colours.palette.m3surfaceContainerHighest
                                    border.width: notesEdit.activeFocus ? 1 : 0
                                    border.color: Colours.palette.m3primary

                                    TextEdit {
                                        id: notesEdit

                                        anchors.fill: parent
                                        anchors.margins: Tokens.padding.medium
                                        text: row.modelData.notes ?? ""
                                        wrapMode: TextEdit.Wrap
                                        selectByMouse: true
                                        color: Colours.palette.m3onSurface
                                        selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                                        selectedTextColor: Colours.palette.m3onSurface
                                        font: Tokens.font.body.small

                                        Component.onCompleted: {
                                            forceActiveFocus();
                                            cursorPosition = length;
                                        }
                                        onActiveFocusChanged: {
                                            if (!activeFocus)
                                                details.commitNotes();
                                        }
                                        Keys.onEscapePressed: root.detailsId = ""

                                        StyledText {
                                            visible: notesEdit.text === "" && !notesEdit.preeditText
                                            text: Tr.tr("Add some detail…")
                                            color: Colours.palette.m3outline
                                            font: notesEdit.font
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: Tokens.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Tr.tr("Subtasks")
                                        color: Colours.palette.m3primary
                                        font: Tokens.font.label.medium
                                    }

                                    StyledText {
                                        readonly property var subs: row.modelData.subtasks ?? []

                                        visible: subs.length > 0
                                        text: `${subs.filter(s => s.done).length}/${subs.length}`
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.label.small
                                    }
                                }

                                Repeater {
                                    model: row.modelData.subtasks ?? []

                                    RowLayout {
                                        id: subEditRow

                                        required property var modelData

                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.extraSmall

                                        IconButton {
                                            icon: subEditRow.modelData.done ? "check_box" : "check_box_outline_blank"
                                            type: IconButton.Text
                                            isRound: true
                                            font: Tokens.font.icon.small
                                            inactiveOnColour: subEditRow.modelData.done ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                            onClicked: Todo.toggleSubtask(row.modelData.id, subEditRow.modelData.id)
                                        }

                                        TextInput {
                                            Layout.fillWidth: true
                                            text: subEditRow.modelData.text
                                            selectByMouse: true
                                            clip: true
                                            color: subEditRow.modelData.done ? Colours.palette.m3outline : Colours.palette.m3onSurface
                                            selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                                            font: Tokens.font.body.small

                                            onEditingFinished: {
                                                if (text.trim() && text.trim() !== subEditRow.modelData.text)
                                                    Todo.editSubtask(row.modelData.id, subEditRow.modelData.id, {
                                                        text: text.trim()
                                                    });
                                            }
                                        }

                                        IconButton {
                                            icon: "close"
                                            type: IconButton.Text
                                            isRound: true
                                            font: Tokens.font.icon.small
                                            inactiveOnColour: Colours.palette.m3outline
                                            onClicked: Todo.removeSubtask(row.modelData.id, subEditRow.modelData.id)
                                        }
                                    }
                                }

                                // Adding one: a quiet line in the same style, staying open for the next
                                StyledRect {
                                    Layout.fillWidth: true
                                    implicitHeight: addSubRow.implicitHeight + Tokens.padding.small * 2
                                    radius: Tokens.rounding.full
                                    color: Colours.palette.m3surfaceContainerHighest

                                    RowLayout {
                                        id: addSubRow

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: Tokens.padding.medium
                                        anchors.rightMargin: Tokens.padding.medium
                                        spacing: Tokens.spacing.small

                                        MaterialIcon {
                                            text: "add"
                                            color: Colours.palette.m3onSurfaceVariant
                                            fontStyle: Tokens.font.icon.small
                                        }

                                        TextInput {
                                            id: addSub

                                            Layout.fillWidth: true
                                            selectByMouse: true
                                            clip: true
                                            color: Colours.palette.m3onSurface
                                            selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                                            font: Tokens.font.body.small

                                            onAccepted: {
                                                if (text.trim()) {
                                                    Todo.addSubtask(row.modelData.id, text);
                                                    text = "";
                                                }
                                            }

                                            StyledText {
                                                visible: addSub.text === "" && !addSub.preeditText
                                                text: Tr.tr("Add a subtask")
                                                color: Colours.palette.m3outline
                                                font: addSub.font
                                            }
                                        }
                                    }
                                }

                                TextButton {
                                    Layout.alignment: Qt.AlignRight
                                    type: TextButton.Text
                                    text: Tr.tr("Done")
                                    onClicked: {
                                        details.commitNotes();
                                        root.detailsId = "";
                                        root.actionsId = "";
                                    }
                                }
                            }

                        }
                        }

                        Reveal {
                            shown: root.schedulingId === row.modelData.id
                            Layout.leftMargin: doneBtn.implicitWidth + Tokens.spacing.small

                        Loader {
                            width: parent.width
                            active: parent.loaded
                            // A Loader only sizes what it loads to itself once told to: left to its
                            // natural width, the date picker ran off the task's right edge
                            onLoaded: item.width = Qt.binding(() => width)

                            sourceComponent: ColumnLayout {
                                id: editor

                                // "" nothing open, "deadline" the deadline picker, "new" a new
                                // reminder's picker
                                property string editingField: ""

                                spacing: Tokens.spacing.small

                                // Deadline
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Tokens.spacing.small

                                    TextButton {
                                        type: TextButton.Text
                                        text: row.modelData.deadline ? Tr.tr("Deadline: %1").arg(root.formatDate(row.modelData.deadline)) : Tr.tr("Set a deadline")
                                        onClicked: editor.editingField = editor.editingField === "deadline" ? "" : "deadline"
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                    }

                                    IconButton {
                                        visible: row.modelData.deadline !== ""
                                        icon: "close"
                                        type: IconButton.Text
                                        isRound: true
                                        font: Tokens.font.icon.small

                                        onClicked: Todo.editTask(row.modelData.id, {
                                            deadline: ""
                                        })
                                    }
                                }

                                Reveal {
                                    shown: editor.editingField === "deadline"

                                Loader {
                                    width: parent.width
                                    active: parent.loaded

                                    sourceComponent: ColumnLayout {
                                        // Loader doesn't resize a loaded item to its own width by itself - without
                                        // this, the picker (and the button below it) just take their natural
                                        // width, which can run past the card's edge rather than wrapping to fit it
                                        width: parent.width
                                        spacing: Tokens.spacing.small

                                        DatePicker {
                                            id: deadlinePicker

                                            Layout.fillWidth: true
                                            initial: row.modelData.deadline ? new Date(row.modelData.deadline) : new Date()
                                        }

                                        TextButton {
                                            Layout.alignment: Qt.AlignRight
                                            type: TextButton.Filled
                                            text: Tr.tr("Set deadline")

                                            onClicked: {
                                                Todo.editTask(row.modelData.id, {
                                                    deadline: deadlinePicker.value.toISOString()
                                                });
                                                editor.editingField = "";
                                            }
                                        }
                                    }

                                }
                                }

                                // Reminders: any number of them, each its own alarm
                                Repeater {
                                    model: row.modelData.reminders

                                    RowLayout {
                                        id: reminderEditRow

                                        required property var modelData
                                        required property int index

                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small

                                        MaterialIcon {
                                            text: "notifications"
                                            color: Colours.palette.m3outline
                                            fontStyle: Tokens.font.icon.small
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: root.formatDate(reminderEditRow.modelData.at)
                                            color: Colours.palette.m3onSurface
                                            font: Tokens.font.label.small
                                        }

                                        IconButton {
                                            icon: "close"
                                            type: IconButton.Text
                                            isRound: true
                                            font: Tokens.font.icon.small
                                            onClicked: Todo.removeReminder(row.modelData.id, reminderEditRow.index)
                                        }
                                    }
                                }

                                // NOTE(fork): with no deadline there is only a custom time to pick, so the
                                // picker opens straight away; with one, the quick choices unfold here as
                                // chips. They were a menu popped out over the task below, which for a task
                                // with no deadline held the one item
                                TextButton {
                                    Layout.alignment: Qt.AlignLeft
                                    type: TextButton.Text
                                    text: Tr.tr("Add reminder")
                                    onClicked: {
                                        const want = row.modelData.deadline ? "reminder" : "new";
                                        editor.editingField = editor.editingField === want ? "" : want;
                                    }
                                }

                                Reveal {
                                    shown: editor.editingField === "reminder"

                                    ColumnLayout {
                                        width: parent.width
                                        spacing: Tokens.spacing.small

                                    StyledText {
                                        Layout.leftMargin: Tokens.padding.small
                                        text: Tr.tr("Remind me before")
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.label.small
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small

                                        Repeater {
                                            model: [
                                                {
                                                    text: Tr.tr("At the deadline"),
                                                    value: 0
                                                },
                                                ...root.reminderOffsets().map(p => ({
                                                            text: p.short,
                                                            value: p.ms
                                                        })),
                                                {
                                                    text: Tr.tr("Custom time…"),
                                                    value: -1
                                                }
                                            ]

                                            TextButton {
                                                required property var modelData

                                                type: TextButton.Tonal
                                                text: modelData.text
                                                onClicked: {
                                                    if (modelData.value === -1) {
                                                        editor.editingField = "new";
                                                        return;
                                                    }
                                                    const at = new Date(Date.parse(row.modelData.deadline) - modelData.value);
                                                    Todo.addReminder(row.modelData.id, at.toISOString());
                                                    editor.editingField = "";
                                                }
                                            }
                                        }
                                    }
                                    }
                                }

                                Reveal {
                                    shown: editor.editingField === "new"

                                Loader {
                                    width: parent.width
                                    active: parent.loaded

                                    sourceComponent: ColumnLayout {
                                        // Loader doesn't resize a loaded item to its own width by itself - without
                                        // this, the picker (and the button below it) just take their natural
                                        // width, which can run past the card's edge rather than wrapping to fit it
                                        width: parent.width
                                        spacing: Tokens.spacing.small

                                        DatePicker {
                                            id: newReminderPicker

                                            Layout.fillWidth: true
                                            initial: row.modelData.deadline ? new Date(row.modelData.deadline) : new Date()
                                        }

                                        TextButton {
                                            Layout.alignment: Qt.AlignRight
                                            type: TextButton.Filled
                                            text: Tr.tr("Add reminder")

                                            onClicked: {
                                                Todo.addReminder(row.modelData.id, newReminderPicker.value.toISOString());
                                                editor.editingField = "";
                                            }
                                        }
                                    }

                                }
                                }
                            }

                        }
                        }
                    }
                }
            }
        }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledTextField {
                id: addField

                Layout.fillWidth: true
                leadingIcon: "add"
                placeholderText: Tr.tr("Add a task")

                onAccepted: {
                    if (text.trim()) {
                        Todo.addTask(text, root.selectedListId);
                        text = "";
                    }
                }
            }
        }
    }

    // NOTE(fork): a part of a task that opens under it (its actions, Schedule, Details): it unfolds
    // to its height as it fades and drops in, and folds away again the same way before what is in
    // it goes, rather than appearing and vanishing at full size. Its content is kept made while it
    // folds away, and made again when it next opens
    component Reveal: Item {
        id: reveal

        property bool shown
        // How far open, 0-1
        property real amount: shown ? 1 : 0
        readonly property bool loaded: reveal.shown || reveal.amount > 0
        readonly property real gap: Tokens.spacing.small

        Layout.fillWidth: true
        implicitHeight: ((reveal.children[0]?.implicitHeight ?? 0) + reveal.gap) * reveal.amount
        visible: reveal.loaded
        clip: true

        Behavior on amount {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        // The content, below the gap and dropping into place
        onChildrenChanged: {
            const c = reveal.children[0];
            if (c) {
                c.y = Qt.binding(() => reveal.gap - (1 - reveal.amount) * Tokens.spacing.large);
                c.opacity = Qt.binding(() => Math.max(0, reveal.amount * 1.6 - 0.6));
            }
        }
    }

    component ListAction: IconTextButton {
        type: TextButton.Tonal
        isRound: true
        font: Tokens.font.label.medium
        horizontalPadding: Tokens.padding.smaller ?? Tokens.padding.small
        verticalPadding: Tokens.padding.extraSmall
        spacing: Tokens.spacing.extraSmall
        inactiveColour: Colours.tPalette.m3surfaceContainerHigh
        inactiveOnColour: Colours.palette.m3onSurfaceVariant
    }
}
