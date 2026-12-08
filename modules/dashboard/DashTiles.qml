pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.services

// NOTE(fork): every tile the dashboard's home grid can hold: what it is called, its icon, which
// group of the editor's tray it sits in, the size it is added at and the smallest it can be made.
// The grid itself is Config.dashboard.grid; see DashGrid.qml
Singleton {
    id: root

    readonly property var groups: [
        {
            id: "cards",
            name: Tr.tr("Cards"),
            icon: "dashboard"
        },
        {
            id: "toggles",
            name: Tr.tr("Quick toggles"),
            icon: "toggle_on"
        },
        {
            id: "sliders",
            name: Tr.tr("Sliders"),
            icon: "tune"
        },
        {
            id: "widgets",
            name: Tr.tr("Widgets"),
            icon: "widgets"
        }
    ]

    readonly property var cards: ({
            weather: {
                name: Tr.tr("Weather"),
                icon: "partly_cloudy_day",
                w: 4,
                h: 2,
                minW: 3,
                minH: 2
            },
            clock: {
                name: Tr.tr("Clock"),
                icon: "schedule",
                w: 2,
                h: 4,
                minW: 2,
                minH: 3
            },
            profile: {
                name: Tr.tr("Profile"),
                icon: "account_circle",
                w: 5,
                h: 2,
                minW: 4,
                minH: 2
            },
            calendar: {
                name: Tr.tr("Calendar"),
                icon: "calendar_month",
                w: 5,
                h: 4,
                minW: 4,
                minH: 4
            },
            events: {
                name: Tr.tr("Calendar events"),
                icon: "event",
                w: 4,
                h: 3,
                minW: 3,
                minH: 2
            },
            day: {
                name: Tr.tr("Day progress"),
                icon: "timelapse",
                w: 4,
                h: 3,
                minW: 3,
                minH: 2
            },
            resources: {
                name: Tr.tr("Resources"),
                icon: "monitoring",
                w: 2,
                h: 4,
                minW: 2,
                // A strip a row tall is enough for the gauges side by side
                minH: 1
            },
            media: {
                name: Tr.tr("Media"),
                icon: "music_note",
                w: 3,
                h: 6,
                minW: 3,
                minH: 4
            }
        })

    readonly property var widgets: ({
            bluetooth: {
                name: Tr.tr("Bluetooth"),
                icon: "bluetooth",
                w: 3,
                h: 2,
                minW: 2,
                minH: 2
            },
            activeApps: {
                name: Tr.tr("Active apps"),
                icon: "apps",
                w: 4,
                h: 1,
                minW: 3,
                minH: 1
            },
            shortcuts: {
                name: Tr.tr("Shortcuts"),
                icon: "grid_view",
                w: 2,
                h: 2,
                minW: 2,
                minH: 1
            }
        })

    readonly property var sliders: ({
            volume: {
                name: Tr.tr("Volume"),
                icon: "volume_up"
            },
            brightness: {
                name: Tr.tr("Brightness"),
                icon: "brightness_6"
            }
        })

    // Mirrors the C++ default in dashboardconfig.hpp, for resetting the layout
    readonly property var defaultLayout: [
        {
            id: "weather",
            x: 0,
            y: 0,
            w: 4,
            h: 2
        },
        {
            id: "profile",
            x: 4,
            y: 0,
            w: 5,
            h: 2
        },
        {
            id: "clock",
            x: 0,
            y: 2,
            w: 2,
            h: 4
        },
        {
            id: "calendar",
            x: 2,
            y: 2,
            w: 5,
            h: 4
        },
        {
            id: "resources",
            x: 7,
            y: 2,
            w: 2,
            h: 4
        },
        {
            id: "media",
            x: 9,
            y: 0,
            w: 3,
            h: 6
        }
    ]

    // Every id a tile can have, in the order the tray lists them
    readonly property var allIds: [...Object.keys(root.cards), ...QuickToggles.ids.map(t => `toggle:${t}`), ...Object.keys(root.sliders).map(s => `slider:${s}`), ...Object.keys(root.widgets)]

    function groupOf(id: string): string {
        if (id.startsWith("toggle:"))
            return "toggles";
        if (id.startsWith("slider:"))
            return "sliders";
        if (root.widgets[id])
            return "widgets";
        return "cards";
    }

    function known(id: string): bool {
        return root.allIds.includes(id);
    }

    // Name, icon and sizes for any tile id
    function info(id: string): var {
        if (id.startsWith("toggle:")) {
            const t = id.slice(7);
            return {
                name: QuickToggles.name(t),
                icon: QuickToggles.icon(t),
                w: 2,
                h: 1,
                minW: 1,
                minH: 1
            };
        }
        if (id.startsWith("slider:")) {
            const s = root.sliders[id.slice(7)];
            return {
                name: s?.name ?? id,
                icon: s?.icon ?? "tune",
                w: 4,
                h: 1,
                // Narrow enough to stand upright (DashGrid.qml's slider tile turns vertical)
                minW: 1,
                minH: 1
            };
        }
        return root.cards[id] ?? root.widgets[id] ?? {
            name: id,
            icon: "widgets",
            w: 2,
            h: 2,
            minW: 1,
            minH: 1
        };
    }

    // NOTE(fork): puts a tile in the first place on the home grid it fits, at its usual size or failing
    // that its smallest, top to bottom then left to right. The same as the dashboard's own tray does,
    // for the desk editor's drawer, which has no grid of its own to ask. False if there's no room
    function add(id: string): bool {
        const cols = Math.max(4, Config.dashboard.gridColumns);
        const rows = Math.max(2, Config.dashboard.gridRows);
        const taken = Config.dashboard.grid.values.map(e => ({
                    x: e.x,
                    y: e.y,
                    w: e.w,
                    h: e.h
                }));
        const free = (x, y, w, h) => !taken.some(a => x < a.x + a.w && a.x < x + w && y < a.y + a.h && a.y < y + h);
        const info = root.info(id);
        for (const size of [[info.w, info.h], [info.minW, info.minH]]) {
            const w = size[0];
            const h = size[1];
            for (let y = 0; y + h <= rows; y++)
                for (let x = 0; x + w <= cols; x++)
                    if (free(x, y, w, h)) {
                        GlobalConfig.dashboard.grid.insert({
                            id: id,
                            x: x,
                            y: y,
                            w: w,
                            h: h
                        });
                        return true;
                    }
        }
        return false;
    }

    function resetLayout(): void {
        const list = GlobalConfig.dashboard.grid;
        list.clear();
        for (const e of root.defaultLayout)
            list.insert(e);
        GlobalConfig.dashboard.gridColumns = 12;
        GlobalConfig.dashboard.gridRows = 6;
    }
}
