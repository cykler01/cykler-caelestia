pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.utils

// NOTE(fork): the to-do list. Started as a port of the fuzzel to-do list from the dotfiles (a
// flat list of task strings); now it is the store behind the to-do tab of the notification
// popout, so tasks are objects with a list, a done flag, an optional deadline and any number of
// reminders. The launcher no longer touches it - lists, editing and dates are all in the popout.
Singleton {
    id: root

    readonly property string storePath: `${Paths.data}/todo.json`
    readonly property string legacyPath: `${Paths.home}/.local/share/todo-fuzzel/todo.cache`
    readonly property string defaultListId: "default"

    // { id, name }
    property var lists: [{
            id: root.defaultListId,
            name: Tr.tr("Tasks")
        }]
    // { id, text, listId, done, doneAt, deadline, reminders }. doneAt is the epoch time the task
    // was checked off, or 0 while it is not done; the optional auto-clear uses it. deadline is an
    // ISO date-time string, or "" when not set. reminders is a list of { at, reminded }, each an
    // independent alarm; there can be any number of them, including none. notes is a free-text
    // description, "" when there is none. subtasks is a checklist of { id, text, done } under it.
    property var tasks: []
    // The list that was last on show, kept with the lists themselves so that closing the sidebar,
    // switching tabs or restarting the shell all come back to the one being worked on rather than
    // to the first one. Set by the to-do tab (modules/todopopout/Content.qml)
    property string lastListId: root.defaultListId
    property int revision
    property bool imported: false

    function uid(): string {
        return `${Date.now().toString(36)}${Math.floor(Math.random() * 1e6).toString(36)}`;
    }

    function save(): void {
        const data = JSON.stringify({
            version: 2,
            lists: root.lists,
            lastListId: root.lastListId,
            tasks: root.tasks
        });
        // Deferred so that writing right after a failed load (the file not existing yet)
        // is safe, like the other services that seed a state file
        Qt.callLater(() => storage.setText(data));
        root.revision++;
    }

    // Remembered for next time, but only worth writing the file for when it actually changed
    function selectList(id: string): void {
        if (!id || id === root.lastListId || !root.lists.some(l => l.id === id))
            return;

        root.lastListId = id;
        root.save();
    }

    function listName(listId: string): string {
        return root.lists.find(l => l.id === listId)?.name ?? Tr.tr("Tasks");
    }

    function addList(name: string): string {
        const trimmed = name.trim();
        if (!trimmed)
            return "";

        const id = root.uid();
        root.lists = [...root.lists, {
                id,
                name: trimmed
            }];
        root.save();
        return id;
    }

    function renameList(id: string, name: string): void {
        const trimmed = name.trim();
        if (!trimmed)
            return;

        root.lists = root.lists.map(l => l.id === id ? Object.assign({}, l, {
                    name: trimmed
                }) : l);
        root.save();
    }

    // NOTE(fork): puts a list at another place in the order, for dragging the tabs around
    function moveList(id: string, to: int): void {
        const from = root.lists.findIndex(l => l.id === id);
        if (from < 0)
            return;
        const target = Math.max(0, Math.min(root.lists.length - 1, to));
        if (target === from)
            return;
        const next = [...root.lists];
        next.splice(target, 0, next.splice(from, 1)[0]);
        root.lists = next;
        root.save();
    }

    // The default list can't be removed, so there is always somewhere for a task to live.
    // Its own tasks move to the default list rather than disappearing.
    function removeList(id: string): void {
        if (id === root.defaultListId)
            return;

        root.lists = root.lists.filter(l => l.id !== id);
        root.tasks = root.tasks.map(t => t.listId === id ? Object.assign({}, t, {
                    listId: root.defaultListId
                }) : t);
        // Nothing to come back to once it is gone
        if (root.lastListId === id)
            root.lastListId = root.defaultListId;
        root.save();
    }

    function addTask(text: string, listId: string): string {
        const trimmed = text.trim();
        if (!trimmed)
            return "";

        const id = root.uid();
        root.tasks = [...root.tasks, {
                id,
                text: trimmed,
                listId: listId || root.defaultListId,
                done: false,
                doneAt: 0,
                deadline: "",
                reminders: [],
                notes: "",
                subtasks: []
            }];
        root.save();
        return id;
    }

    // Merges whichever fields are given (text, listId, deadline, done) into the task. Reminders
    // are handled separately below, since they are a list rather than a single value.
    function editTask(id: string, fields: var): void {
        let changed = false;
        root.tasks = root.tasks.map(t => {
            if (t.id !== id)
                return t;

            changed = true;
            return Object.assign({}, t, fields);
        });

        if (changed)
            root.save();
    }

    // ---- Subtasks: a checklist under a task. Ticking them off doesn't tick the task off; that
    // stays the user's call, since the last step is often one the checklist doesn't name ----

    function addSubtask(id: string, text: string): void {
        const task = root.tasks.find(t => t.id === id);
        const trimmed = text.trim();
        if (!task || !trimmed)
            return;

        root.editTask(id, {
            subtasks: [...task.subtasks, {
                    id: root.uid(),
                    text: trimmed,
                    done: false
                }]
        });
    }

    function editSubtask(id: string, subId: string, fields: var): void {
        const task = root.tasks.find(t => t.id === id);
        if (!task)
            return;

        root.editTask(id, {
            subtasks: task.subtasks.map(s => s.id === subId ? Object.assign({}, s, fields) : s)
        });
    }

    function toggleSubtask(id: string, subId: string): void {
        const sub = root.tasks.find(t => t.id === id)?.subtasks.find(s => s.id === subId);
        if (sub)
            root.editSubtask(id, subId, {
                done: !sub.done
            });
    }

    function removeSubtask(id: string, subId: string): void {
        const task = root.tasks.find(t => t.id === id);
        if (!task)
            return;

        root.editTask(id, {
            subtasks: task.subtasks.filter(s => s.id !== subId)
        });
    }

    // Adds a reminder for this exact moment (an ISO string); a task can have any number
    function addReminder(id: string, at: string): void {
        root.editTask(id, {
            reminders: [...(root.tasks.find(t => t.id === id)?.reminders ?? []), {
                    at,
                    reminded: false
                }].sort((a, b) => a.at.localeCompare(b.at))
        });
    }

    function removeReminder(id: string, index: int): void {
        const task = root.tasks.find(t => t.id === id);
        if (!task)
            return;

        root.editTask(id, {
            reminders: task.reminders.filter((_, i) => i !== index)
        });
    }

    function toggleDone(id: string): void {
        const task = root.tasks.find(t => t.id === id);
        if (!task)
            return;

        const done = !task.done;
        root.editTask(id, {
            done,
            doneAt: done ? Date.now() : 0
        });
    }

    // The end of the week containing [timestamp]: weeks run Monday to Sunday, so a task done on
    // Sunday clears that night rather than a whole week later
    function endOfWeek(timestamp: number): number {
        const d = new Date(timestamp);
        const daysUntilSunday = (7 - d.getDay()) % 7;
        return new Date(d.getFullYear(), d.getMonth(), d.getDate() + daysUntilSunday + 1).getTime();
    }

    function isExpired(task: var, now: number): bool {
        if (!task.done || !task.doneAt)
            return false;

        switch (Config.sidebar.clearCompletedAfter) {
        case TodoClearAfter.FiveMinutes:
            return now - task.doneAt >= 5 * 60 * 1000;
        case TodoClearAfter.OneDay:
            return now - task.doneAt >= 24 * 60 * 60 * 1000;
        case TodoClearAfter.SevenDays:
            return now - task.doneAt >= 7 * 24 * 60 * 60 * 1000;
        case TodoClearAfter.EndOfWeek:
            return now >= root.endOfWeek(task.doneAt);
        default:
            return false;
        }
    }

    function clearExpired(): void {
        const now = Date.now();
        const next = root.tasks.filter(t => !root.isExpired(t, now));
        if (next.length === root.tasks.length)
            return;

        root.tasks = next;
        root.save();
    }

    function removeTask(id: string): void {
        const next = root.tasks.filter(t => t.id !== id);
        if (next.length === root.tasks.length)
            return;

        root.tasks = next;
        root.save();
    }

    // Clears a whole list's completed tasks by hand. The optional auto-clear above is the other
    // way a done task goes away without being deleted one at a time.
    function clearCompleted(listId: string): void {
        const next = root.tasks.filter(t => t.listId !== listId || !t.done);
        if (next.length === root.tasks.length)
            return;

        root.tasks = next;
        root.save();
    }

    // A task from disk into one every function above can rely on: reminders as a list, always
    // migrating an older single "reminder"/"reminded" pair into a one-entry list if there is one
    function normaliseTask(t: var): var {
        let reminders;
        if (Array.isArray(t.reminders))
            reminders = t.reminders.filter(r => r && typeof r.at === "string").map(r => ({
                        at: r.at,
                        reminded: !!r.reminded
                    }));
        else if (typeof t.reminder === "string" && t.reminder)
            reminders = [{
                    at: t.reminder,
                    reminded: !!t.reminded
                }];
        else
            reminders = [];

        // A task already done without a time (saved before auto-clear existed) starts its countdown
        // from now rather than never being cleared
        const done = !!t.done;

        return {
            id: typeof t.id === "string" && t.id ? t.id : root.uid(),
            text: t.text,
            listId: typeof t.listId === "string" && t.listId ? t.listId : root.defaultListId,
            done,
            doneAt: typeof t.doneAt === "number" && t.doneAt > 0 ? t.doneAt : (done ? Date.now() : 0),
            deadline: typeof t.deadline === "string" ? t.deadline : "",
            reminders,
            notes: typeof t.notes === "string" ? t.notes : "",
            subtasks: Array.isArray(t.subtasks) ? t.subtasks.filter(s => s && typeof s.text === "string" && s.text.length > 0).map(s => ({
                        id: typeof s.id === "string" && s.id ? s.id : root.uid(),
                        text: s.text,
                        done: !!s.done
                    })) : []
        };
    }

    function load(text: string): void {
        try {
            const data = JSON.parse(text);

            if (Array.isArray(data)) {
                // Pre-lists format: a flat array of task strings
                root.tasks = data.filter(t => typeof t === "string" && t.length > 0).map(t => root.normaliseTask({
                            text: t
                        }));
            } else if (data && typeof data === "object") {
                if (Array.isArray(data.lists) && data.lists.length > 0)
                    root.lists = data.lists;
                // A list that has since been deleted leaves the default one to open on
                if (typeof data.lastListId === "string" && root.lists.some(l => l.id === data.lastListId))
                    root.lastListId = data.lastListId;
                if (Array.isArray(data.tasks)) {
                    let adopted = false;
                    root.tasks = data.tasks.filter(t => t && typeof t.text === "string" && t.text.length > 0).map(t => {
                        const task = root.normaliseTask(t);
                        // Persist the completion time adopted for a done task saved before doneAt
                        // existed, so restarting the shell doesn't keep putting off its countdown
                        if (task.done && (typeof t.doneAt !== "number" || t.doneAt <= 0))
                            adopted = true;
                        return task;
                    });
                    if (adopted)
                        root.save();
                }
            }
        } catch (e) {
            console.warn(lc, `Unable to parse the to-do list: ${e}`);
        }

        root.revision++;
    }

    function importLegacy(text: string): void {
        if (root.imported)
            return;

        root.imported = true;
        const lines = text.split("\n").map(line => line.trim()).filter((line, index, lines) => line.length > 0 && lines.indexOf(line) === index);
        if (lines.length > 0) {
            root.tasks = lines.map(t => root.normaliseTask({
                        text: t
                    }));
            root.save();
        }
    }

    // A real notification rather than a toast: it lands in the actual notification dock and
    // stays there until dismissed, like any app's, instead of appearing and disappearing on its
    // own. Sent over the same org.freedesktop.Notifications interface the shell itself listens
    // on (that is what "notify-send" is), rather than anything special-cased for the to-do list.
    function notifyReminder(text: string): void {
        Quickshell.execDetached(["notify-send", "--app-name=To-do", "--urgency=normal", Tr.tr("Task reminder"), text]);
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.modules.launcher.todo"
        defaultLogLevel: LoggingCategory.Warning
    }

    FileView {
        id: storage

        printErrors: false
        path: root.storePath
        onLoaded: root.load(text())
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound)
                legacyImport.running = true;
            else
                console.warn(lc, `Unable to load the to-do list: ${err}`);
        }
    }

    Process {
        id: legacyImport

        command: ["cat", root.legacyPath]
        stdout: StdioCollector {
            id: legacyOutput

            onStreamFinished: root.importLegacy(text)
        }
        // Covered by the collector, but a missing cache file must still seed the list
        onExited: root.importLegacy(legacyOutput.text)
    }

    // Checks for due reminders. A shell that isn't running can't remind you, same as any other
    // in-shell timer (idle timeouts, battery warnings); there is no separate daemon for this.
    Timer {
        interval: 20000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const now = Date.now();
            let changed = false;

            for (const t of root.tasks) {
                if (t.done)
                    continue;

                for (const r of t.reminders) {
                    if (r.reminded)
                        continue;

                    const at = Date.parse(r.at);
                    if (!Number.isNaN(at) && at <= now) {
                        root.notifyReminder(t.text);
                        changed = true;
                        r.reminded = true;
                    }
                }
            }

            if (changed) {
                root.tasks = [...root.tasks];
                root.save();
            }
        }
    }

    // Sweeps away checked-off tasks once the sidebar's auto-clear time has passed, if it is set.
    // A short interval keeps a five minute setting close to five minutes without busy-waiting.
    Timer {
        interval: 15000
        running: Config.sidebar.clearCompletedAfter !== TodoClearAfter.Never
        repeat: true
        triggeredOnStart: true
        onTriggered: root.clearExpired()
    }
}
