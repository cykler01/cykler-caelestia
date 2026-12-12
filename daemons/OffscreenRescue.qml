import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.services

// NOTE(fork): brings floating windows back on screen after the layout of the monitors changes.
// Hyprland keeps a floating window at its absolute position when a config reload moves a monitor
// (a laptop panel put at 520x1440 under an external one, say) or a monitor goes away, so a window
// that was on the old spot ends up out in space with nothing showing it: still open, never seen.
// After a reload or a monitor change, any floating window with too little of itself on any monitor
// is moved onto the monitor its workspace is on, as near to where it was as fits
Scope {
    id: root

    function check(): void {
        if (!probe.running)
            probe.running = true;
    }

    function rescue(clients: var, monitors: var, workspaces: var): void {
        // Logical size: hyprctl gives monitors in pixels, windows in layout units
        const mons = monitors.filter(m => !m.disabled).map(m => {
            const turned = (m.transform ?? 0) % 2 === 1;
            const w = (turned ? m.height : m.width) / m.scale;
            const h = (turned ? m.width : m.height) / m.scale;
            const r = m.reserved ?? [0, 0, 0, 0];
            return {
                id: m.id,
                x: m.x,
                y: m.y,
                w,
                h,
                // The usable area, inside the bar and the frame
                ux: m.x + r[0],
                uy: m.y + r[1],
                uw: w - r[0] - r[2],
                uh: h - r[1] - r[3]
            };
        });
        if (mons.length === 0)
            return;

        const visible = c => {
            let best = 0;
            for (const m of mons) {
                const w = Math.min(c.at[0] + c.size[0], m.x + m.w) - Math.max(c.at[0], m.x);
                const h = Math.min(c.at[1] + c.size[1], m.y + m.h) - Math.max(c.at[1], m.y);
                if (w > 0 && h > 0)
                    best = Math.max(best, Math.min(w, h));
            }
            return best;
        };

        for (const c of clients) {
            if (!c.floating || !c.mapped || c.hidden || !c.at || !c.size)
                continue;
            // Parked on purpose (scratchpads, the minimised workspace) is none of this' business
            if ((c.workspace?.name ?? "").startsWith("special:") || c.workspace?.id < 0)
                continue;
            // A sliver can still be grabbed; this is for windows that can't
            if (visible(c) >= 48)
                continue;

            const ws = workspaces.find(w => w.id === c.workspace?.id);
            const mon = mons.find(m => m.id === (ws?.monitorID ?? c.monitor)) ?? mons[0];
            const w = Math.min(c.size[0], mon.uw);
            const h = Math.min(c.size[1], mon.uh);
            const x = Math.round(Math.max(mon.ux, Math.min(c.at[0], mon.ux + mon.uw - w)));
            const y = Math.round(Math.max(mon.uy, Math.min(c.at[1], mon.uy + mon.uh - h)));
            console.info(`OffscreenRescue: moving ${c.class} from ${c.at} to ${x},${y}`);
            Hypr.dispatch(`hl.dsp.window.move({ x = ${x}, y = ${y}, window = "address:${c.address}" })`);
        }
    }

    Component.onCompleted: settle.restart()

    Process {
        id: probe

        command: ["sh", "-c", "hyprctl -j clients; printf '\\036'; hyprctl -j monitors; printf '\\036'; hyprctl -j workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const [clients, monitors, workspaces] = text.split("\x1e").map(part => JSON.parse(part));
                    root.rescue(clients, monitors, workspaces);
                } catch (e) {
                    console.warn("OffscreenRescue: could not read the layout:", e);
                }
            }
        }
    }

    // The monitors settle a moment after the event, and a reload sends several at once
    Timer {
        id: settle

        interval: 800
        onTriggered: root.check()
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n === "configreloaded" || n === "monitoradded" || n === "monitorremoved" || n === "monitoraddedv2" || n === "monitorremovedv2")
                settle.restart();
        }

        target: Hyprland
    }
}
