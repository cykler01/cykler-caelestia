import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// NOTE(fork): the windows on one screen's visible workspaces, as rectangles in that screen's
// coordinates and in stacking order, for the snow to settle on (see Snow.qml).
//
// Read from scripts/caelestia-window-geometry.py rather than from Quickshell's own window list.
// Hyprland sends no event while a window is dragged or while tiled windows slide into place, so
// that list only knows where a window was when it opened - which left snow hanging in mid-air where
// a window had been. The script asks Hyprland directly, quickly while anything is moving, and
// prints a line only when something changed.
//
// Hyprland doesn't say how windows are stacked, so it is worked out the way it usually stacks them:
// tiled windows at the bottom, floating ones over those with the most recently focused on top, and
// pinned ones over everything.
Item {
    id: root

    required property ShellScreen screen
    // Off, it reports no windows and the script isn't running
    property bool active

    // [{ key, x, y, w, h, z, floating }], bottom of the stack first
    property var windows: []
    // Every window that exists anywhere, so a window that has gone can be told from one that is
    // only on another workspace
    property var existing: ({})
    // When the last reading arrived, in ms (Date.now())
    property real sampledAt: 0
    property bool helperFullscreen: false

    readonly property var monitor: Hypr.monitorFor(screen)
    // Whether something on this screen is fullscreen, which hides everything the snow is drawn on
    readonly property bool fullscreen: active ? helperFullscreen : (monitor?.activeWorkspace?.toplevels?.values ?? []).some(t => (t.lastIpcObject?.fullscreen ?? 0) > 0)

    signal sampled

    function ingest(line: string): void {
        let d;
        try {
            d = JSON.parse(line);
        } catch (e) {
            return;
        }

        const shown = d.monitors?.[screen?.name] ?? [];
        const ox = screen?.x ?? 0;
        const oy = screen?.y ?? 0;
        const all = {};
        const list = [];
        for (const c of d.clients ?? []) {
            all[`win:${c.a}`] = true;
            if (c.m !== screen?.name || !shown.includes(c.ws))
                continue;
            list.push({
                key: `win:${c.a}`,
                x: c.x - ox,
                y: c.y - oy,
                w: c.w,
                h: c.h,
                floating: !!c.f,
                pinned: !!c.p,
                focus: c.o ?? 0
            });
        }
        list.sort((a, b) => (a.pinned - b.pinned) || (a.floating - b.floating) || (b.focus - a.focus));
        list.forEach((w, i) => w.z = i);

        helperFullscreen = (d.fs ?? []).some(ws => shown.includes(ws));
        existing = all;
        windows = list;
        sampledAt = Date.now();
        sampled();
    }

    onActiveChanged: {
        if (!active) {
            windows = [];
            sampled();
        }
    }

    Process {
        running: root.active
        stdinEnabled: true
        command: ["python3", Quickshell.shellPath("scripts/caelestia-window-geometry.py")]
        stdout: SplitParser {
            onRead: line => root.ingest(line)
        }
    }
}
