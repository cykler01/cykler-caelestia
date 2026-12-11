pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): the snow plugin (Nexus -> Plugins). Flakes fall over the wallpaper, land on the top
// edges of the desktop widgets and of windows and build up there, and pile up along the bottom of
// the screen.
//
// Where it lives decides what the flakes pass behind. Normally it is in the background surface,
// under the clock, the cards and every window, so a flake that misses something falls behind it.
// The snow resting on things has to be drawn over them instead: on the cards it goes into
// `capLayer` (above the widget stack), on windows into `windowCapLayer` (the festive layer above
// windows, see Festive.qml), and so do the clumps knocked off them. With "fall in front of windows"
// on, the whole thing moves into the festive layer instead.
//
// Only the nearer half of the flakes (by depth) land on anything; the far ones carry on behind,
// which is what gives the fall some depth.
//
// The piles are height maps: one value per few pixels across each ledge, raised where a flake lands,
// let slide sideways wherever a slope gets steeper than snow will hold, and melting slowly the whole
// time. Wherever a window above covers a ledge, nothing lands and nothing is drawn.
//
// The snow on a window moves with it and has weight. Jerk a window sideways and the snow slides the
// other way and spills off the end; flick it up and stop, or pull it down faster than things fall,
// and the snow comes away. Close it, resize it or send it elsewhere and everything on it falls. What
// comes off falls as clumps under gravity, and lands on whatever is below.
Item {
    id: root

    required property ShellScreen screen
    // Above the widget cards; the snow resting on them is drawn here
    property Item capLayer: null
    // Above the windows; the snow resting on them, and the clumps, are drawn here. Null keeps snow
    // off windows
    property Item windowCapLayer: null
    // The widget ledges to settle on, [{ key, x, y, w }] in this item's coordinates. Null keeps
    // the last ones, so the snow survives the widgets being unloaded behind windows
    property var ledgeSource: null
    // Hides the snow on the widgets and stops anything landing there (rearranging, widgets off)
    property bool ledgesHidden: false
    // The widgets' own fade, which the snow on them follows
    property real ledgeOpacity: 1
    // The cards' corner radius: nothing settles on the curve of a corner
    property real ledgeRadius: 0
    // Space the bar takes along the bottom; the ground pile sits on top of it
    property real floorInset: 0
    // Off, the flakes are hidden and stop where they are
    property bool running: true
    // Where the pointer is, in this item's coordinates, while it is over the desktop. Moving it
    // through a pile brushes the snow off, and the flakes swirl away from it
    property bool pointerActive: false
    property point pointer

    readonly property var cfg: GlobalConfig.plugins.snow
    readonly property int amount: Math.max(0, Math.min(600, cfg.amount))
    readonly property real speed: Math.max(0.1, Math.min(4, cfg.speed))
    readonly property real wind: Math.max(-1, Math.min(1, cfg.wind))
    readonly property bool settle: cfg.settle
    readonly property bool ground: cfg.ground
    readonly property bool onWindows: cfg.windows && windowCapLayer !== null

    // Pile geometry, in pixels
    readonly property real cell: 3
    // Tallest a drift can get; most of a ledge stays well under it (see makeMap)
    readonly property real capMax: 10
    readonly property real groundMax: 16
    // How far the snow on a ledge hangs over its edge
    readonly property real lip: 3
    // Steepest step between neighbouring cells before snow slides off it
    readonly property real repose: cell * 1.1
    // How much of a flake's size it adds where it lands
    readonly property real capGain: 0.45
    readonly property real groundGain: 0.1
    // Snow melts away slowly the whole time it falls, so a pile settles at a thin, steady layer
    // instead of growing until it reaches its cap: about this many seconds to lose two thirds of it
    readonly property real meltTime: 180
    // How quickly settled snow sinks, in pixels a second (more in the dips, less on the crests)
    readonly property real sinkRate: 0.04

    // Clumps: how hard they fall (px/s²), and how many can be in the air at once
    readonly property real gravity: 1500
    readonly property int clumpCount: 220
    // A sideways change of speed (px/s) smaller than this doesn't shift the snow - it grips
    readonly property real grip: 220
    // How far the snow slides for each px/s the window changes speed by, in cells
    readonly property real slide: 0.012

    // Which piles have a canvas. Only replaced when a ledge comes or goes; moving one just moves
    // its canvas
    property var widgetKeys: []
    property var windowKeys: []

    // Simulation state. Plain JS, mutated in place every frame, so none of it is bound to
    property var flakes: []
    property var dots: []
    property var clumps: []
    property var clumpDots: []
    property int clumpCursor: 0
    property var caps: ({})
    property var activeCaps: []
    property var groundMap: null
    property var lastWidgetSource: []
    property real time: 0
    property real paintClock: 0
    property real meltClock: 0
    property real meltClockLast: 0
    property point lastPointer
    property bool hadPointer: false

    readonly property real floorY: height - floorInset

    readonly property bool simulating: root.running && !windowSource.fullscreen && root.visible && root.width > 0
    // On battery or in power saver the fall steps 30 times a second, and 60 otherwise
    readonly property bool throttled: PowerSaving.onBattery || PowerSaving.powerSaver
    // NOTE(fork): the Smooth setting, for recording: a step every frame, battery or not
    readonly property bool smooth: GlobalConfig.plugins.snow.smooth

    // ---------- Piles ----------

    function makeMap(x: real, y: real, w: real, maxH: real, inset: real, taper: real): var {
        const span = Math.max(0, w - inset * 2);
        const n = Math.max(2, Math.floor(span / cell) + 1);
        // The ledge's drift shape: a few soft hills of different sizes over a low base, so the
        // snow builds into mounds and dips rather than an even strip. Snow lands more readily and
        // stacks higher where the shape is high (see deposit)
        const len = (n - 1) * cell;
        const hills = [];
        const count = 1 + Math.round(len / 140 + Math.random());
        for (let k = 0; k < count; k++)
            hills.push({
                c: Math.random() * len,
                w: 16 + Math.random() * 22,
                a: 0.55 + Math.random() * 0.45
            });
        const profile = new Array(n);
        const max = new Array(n);
        for (let i = 0; i < n; i++) {
            const x = i * cell;
            let p = 0.08;
            for (const hill of hills) {
                const t = (x - hill.c) / hill.w;
                p += hill.a * Math.exp(-t * t);
            }
            p = Math.min(1, p) * (0.92 + Math.random() * 0.08);
            profile[i] = p;
            const d = Math.min(i, n - 1 - i) * cell;
            const k = taper > 0 ? Math.min(1, d / taper) : 1;
            // Smoothstep into the ends, where the ledge curves away
            max[i] = maxH * k * k * (3 - 2 * k) * p;
        }
        return {
            lx: x,
            w: w,
            x0: x + inset,
            x1: x + inset + (n - 1) * cell,
            y: y,
            n: n,
            h: new Array(n).fill(0),
            max: max,
            profile: profile,
            blocked: [],
            blockedSig: "",
            mask: new Array(n).fill(false),
            dirty: false,
            canvas: null,
            vx: 0,
            vy: 0,
            t: Date.now(),
            slip: 0
        };
    }

    function setBlocked(map: var, ranges: var): void {
        const sig = JSON.stringify(ranges);
        if (sig === map.blockedSig)
            return;
        map.blockedSig = sig;
        map.blocked = ranges;
        for (let i = 0; i < map.n; i++) {
            const x = map.x0 + i * cell;
            map.mask[i] = ranges.some(r => x >= r[0] - 2 && x <= r[1] + 2);
        }
        map.dirty = true;
    }

    function surfaceAt(map: var, x: real): real {
        const i = Math.round((x - map.x0) / cell);
        if (i < 0 || i >= map.n || map.mask[i])
            return NaN;
        return map.y - map.h[i];
    }

    function deposit(map: var, x: real, amt: real): void {
        const h = map.h;
        const max = map.max;
        const n = map.n;
        const i = Math.round((x - map.x0) / cell);
        // Spread over a soft bump rather than one cell, so the snow builds into a layer, not beads,
        // and more of it where the ledge's drift shape is high
        for (let k = -6; k <= 6; k++) {
            const j = i + k;
            if (j >= 0 && j < n)
                h[j] = Math.min(max[j], h[j] + amt * (0.35 + map.profile[j]) * Math.exp(-(k * k) / 10));
        }

        // Anything steeper than snow holds slides down to its lower neighbour, as far as that has room
        for (let pass = 0; pass < 2; pass++) {
            const from = Math.max(0, i - 10);
            const to = Math.min(n - 2, i + 10);
            for (let j = from; j <= to; j++) {
                const d = h[j] - h[j + 1];
                if (Math.abs(d) <= repose)
                    continue;
                const hi = d > 0 ? j : j + 1;
                const lo = d > 0 ? j + 1 : j;
                const move = Math.min((Math.abs(d) - repose) / 2, max[lo] - h[lo]);
                if (move > 0) {
                    h[hi] -= move;
                    h[lo] += move;
                }
            }
        }

        map.dirty = true;
    }

    function syncCanvas(map: var): void {
        const c = map.canvas;
        if (!c)
            return;
        c.x = map.lx;
        c.y = map.y - capMax - 4;
        c.width = map.w;
    }

    function translate(map: var, dx: real, dy: real): void {
        map.lx += dx;
        map.x0 += dx;
        map.x1 += dx;
        map.y += dy;
        syncCanvas(map);
    }

    // ---------- Clumps ----------

    function throwClump(x: real, y: real, vx: real, vy: real, size: real, from: var, grace: real): void {
        const i = clumpCursor % clumpCount;
        clumpCursor++;
        const c = clumps[i];
        const dot = clumpDots[i];
        if (!c || !dot)
            return;
        c.on = true;
        c.x = x - size / 2 + (Math.random() - 0.5) * cell * 2;
        c.y = y - size - Math.random() * 4;
        // Never quite the same way twice, so a spill reads as a spray rather than a row
        // A window jerked across the screen can be doing thousands of px/s for a moment, which would
        // have its snow off the screen before it was ever seen, so what it keeps of that is capped
        const cvx = Math.max(-650, Math.min(650, vx * 0.6));
        const cvy = Math.max(-700, Math.min(400, vy * 0.6));
        c.vx = cvx * (0.7 + Math.random() * 0.6) + (Math.random() - 0.5) * 160;
        c.vy = cvy * (0.7 + Math.random() * 0.6) - 40 - Math.random() * 180;
        c.size = size;
        c.from = from;
        // Not landing back on the ledge it came off until it has had a moment to leave it
        c.grace = grace ?? 0.15;
        dot.width = size;
        dot.height = size;
        dot.x = c.x;
        dot.y = c.y;
        dot.visible = true;
    }

    // Takes `frac` of the snow from cells [from, to] and throws it as clumps with velocity (vx, vy)
    function lift(map: var, from: int, to: int, frac: real, vx: real, vy: real): void {
        const stride = Math.max(2, Math.ceil(map.n / 110));
        let changed = false;
        for (let i = Math.max(0, from); i <= Math.min(map.n - 1, to); i++) {
            const take = map.h[i] * frac;
            if (take <= 0.05)
                continue;
            map.h[i] -= take;
            changed = true;
            if (i % stride === 0 && !map.mask[i] && take > 0.15) {
                const size = Math.min(9, 2.5 + take * 1.1 + Math.random() * 1.5);
                throwClump(map.x0 + i * cell, map.y - map.h[i], vx, vy, size, map);
            }
        }
        if (changed)
            map.dirty = true;
    }

    // Everything on a ledge falls off where it is
    function shedAll(map: var): void {
        lift(map, 0, map.n - 1, 1, 0, 0);
    }

    // The window under `map` changed speed by (dvx, dvy) over dt seconds; it was moving at
    // (ovx, ovy) before. The snow keeps the old speed for as long as it can
    function jolt(map: var, dvx: real, dvy: real, ovx: real, ovy: real, dt: real): void {
        // Sideways: past the grip, the pile slides back relative to the window and spills off the
        // trailing end, still going the speed the window was
        if (Math.abs(dvx) > grip) {
            map.slip += -(Math.abs(dvx) - grip) * Math.sign(dvx) * slide;
            const shift = Math.trunc(map.slip);
            if (shift !== 0) {
                map.slip -= shift;
                shiftPile(map, shift, ovx, ovy);
            }
        }

        // Up and down: snow only stays on while the window pushes it, so whenever the window drops
        // away faster than gravity (or stops dead on its way up) it comes off, keeping its speed
        const ay = dvy / Math.max(0.008, dt);
        if (ay > gravity * 1.5) {
            const frac = Math.min(0.9, (ay - gravity * 1.5) / (gravity * 8));
            lift(map, 0, map.n - 1, frac, ovx * 0.8, Math.min(ovy, 0) - 80);
        }
    }

    function shiftPile(map: var, shift: int, ovx: real, ovy: real): void {
        const n = map.n;
        const h = map.h;
        const k = Math.min(n, Math.abs(shift));
        const vx = ovx * 0.85 + Math.sign(shift) * 60;
        if (shift > 0) {
            // Off the right-hand end
            for (let i = n - k; i < n; i++)
                spill(map, i, vx, ovy);
            for (let i = n - 1; i >= k; i--)
                h[i] = Math.min(map.max[i], h[i - k]);
            for (let i = 0; i < k; i++)
                h[i] = 0;
        } else {
            for (let i = 0; i < k; i++)
                spill(map, i, vx, ovy);
            for (let i = 0; i < n - k; i++)
                h[i] = Math.min(map.max[i], h[i + k]);
            for (let i = n - k; i < n; i++)
                h[i] = 0;
        }
        map.dirty = true;
    }

    function spill(map: var, i: int, vx: real, vy: real): void {
        const h = map.h[i];
        // Every other cell or so, so it comes off in lumps rather than a stream
        if (h > 0.2 && !map.mask[i] && Math.random() < 0.55)
            throwClump(map.x0 + i * cell, map.y - h * 0.5, vx, Math.min(vy, 0) - 30, Math.min(8, 2.5 + h * 0.8), map);
    }

    // ---------- Ledges ----------

    // Every x-range of a ledge that a window stacked above it covers, near enough its top edge to
    // hide the snow on it. Widgets (z -1) are under every window
    function coverFor(lx: real, ly: real, lw: real, lz: int, wins: var): var {
        const out = [];
        for (const b of wins) {
            if (b.z <= lz)
                continue;
            if (b.x >= lx + lw || b.x + b.w <= lx)
                continue;
            if (b.y > ly + 2 || b.y + b.h < ly - capMax - 4)
                continue;
            out.push([Math.max(b.x, lx), Math.min(b.x + b.w, lx + lw)]);
        }
        return out;
    }

    function currentWindows(): var {
        return onWindows ? windowSource.windows.filter(w => w.w >= 80 && w.y > -capMax) : [];
    }

    function updateWindows(): void {
        const wins = currentWindows();
        const now = Date.now();
        const keys = [];

        for (const w of wins) {
            let map = caps[w.key];
            if (map && map.kind === "window" && Math.abs(map.w - w.w) > 1) {
                // Resized: everything on it falls off
                shedAll(map);
                map = null;
            }

            if (!map) {
                const r = WindowSettings.rounding;
                map = makeMap(w.x, w.y, w.w, capMax, r * 0.8, r * 0.9);
                map.kind = "window";
                caps[w.key] = map;
            } else if (map.lx !== w.x || map.y !== w.y) {
                const dx = w.x - map.lx;
                const dy = w.y - map.y;
                const dt = Math.max(0.008, (now - map.t) / 1000);
                if (Math.hypot(dx, dy) > 500 || dt > 0.5) {
                    // Jumped rather than moved (a keybind, a layout change): treat it as picked up
                    // and put down somewhere else
                    if (Math.hypot(dx, dy) > 500)
                        shedAll(map);
                    map.vx = 0;
                    map.vy = 0;
                } else {
                    const vx = dx / dt;
                    const vy = dy / dt;
                    jolt(map, vx - map.vx, vy - map.vy, map.vx, map.vy, dt);
                    map.vx = vx;
                    map.vy = vy;
                }
                translate(map, dx, dy);
            }
            map.t = now;
            map.z = w.z;
            setBlocked(map, coverFor(map.lx, map.y, map.w, w.z, wins));
            keys.push(w.key);
        }

        // A window that has gone altogether drops its snow; one on another workspace keeps it
        for (const key in caps) {
            const map = caps[key];
            if (map.kind !== "window" || keys.includes(key))
                continue;
            if (!windowSource.existing[key]) {
                if (map.canvas)
                    shedAll(map);
                delete caps[key];
            }
        }

        for (const key of widgetKeys) {
            const map = caps[key];
            if (map)
                setBlocked(map, coverFor(map.lx, map.y, map.w, -1, wins));
        }

        if (JSON.stringify(keys) !== JSON.stringify(windowKeys))
            windowKeys = keys;
        refreshActive();
    }

    function updateWidgets(): void {
        const wins = currentWindows();
        const keys = [];
        for (const l of lastWidgetSource) {
            let map = caps[l.key];
            if (!map) {
                // Starting where the card's top is flat: any nearer the edge and the corner has
                // already curved away under it, leaving the end of the pile poking out in mid-air
                map = makeMap(l.x, l.y, l.w, capMax, ledgeRadius * 0.8, ledgeRadius * 0.9);
                map.kind = "widget";
                caps[l.key] = map;
            }
            setBlocked(map, coverFor(map.lx, map.y, map.w, -1, wins));
            keys.push(l.key);
        }

        // A widget that moved has a new key; the old one's snow goes with it
        for (const key in caps) {
            if (caps[key].kind === "widget" && !keys.includes(key))
                delete caps[key];
        }

        if (JSON.stringify(keys) !== JSON.stringify(widgetKeys))
            widgetKeys = keys;
        refreshActive();
    }

    function refreshActive(): void {
        activeCaps = [...widgetKeys, ...windowKeys].map(k => caps[k]).filter(m => !!m);
    }

    // ---------- Drawing ----------

    // Draws a pile with its base along `base` in the canvas. A lip droops it over the edge it sits on
    function paintPile(ctx: var, map: var, base: real, offsetX: real, lip: real, canvasH: real): void {
        ctx.reset();

        // A dusting thinner than this isn't drawn at all, and every patch is drawn on its own with
        // its ends down at the ledge, so a ledge with little snow on it shows a few soft drifts
        // rather than a white line along its whole length
        const dust = 0.6;
        const n = map.n;
        const h = new Array(n);
        for (let i = 0; i < n; i++)
            h[i] = map.mask[i] ? 0 : Math.max(0, map.h[i] - dust);

        const px = i => map.x0 - offsetX + i * cell;
        const runs = [];
        for (let i = 0; i < n; i++) {
            if (h[i] <= 0)
                continue;
            let e = i;
            while (e + 1 < n && h[e + 1] > 0)
                e++;
            runs.push([Math.max(0, i - 1), Math.min(n - 1, e + 1)]);
            i = e;
        }
        if (runs.length === 0)
            return;

        // The top of a run as one soft curve through its cells
        const topPath = (a, b) => {
            for (let i = a + 1; i <= b; i++) {
                const mx = (px(i - 1) + px(i)) / 2;
                const my = base - (h[i - 1] + h[i]) / 2;
                ctx.quadraticCurveTo(px(i - 1), base - h[i - 1], mx, my);
            }
            ctx.lineTo(px(b), base - h[b]);
        };

        const grad = ctx.createLinearGradient(0, base - capMax, 0, base + lip);
        grad.addColorStop(0, "#ffffff");
        grad.addColorStop(0.55, "#eef3fa");
        grad.addColorStop(1, "#c9d6ea");

        ctx.beginPath();
        for (const [a, b] of runs) {
            ctx.moveTo(px(a), base);
            ctx.lineTo(px(a), base - h[a]);
            topPath(a, b);
            ctx.lineTo(px(b), base);
            if (lip > 0) {
                for (let i = b; i >= a; i--)
                    ctx.lineTo(px(i), base + Math.min(lip, h[i] * 0.35));
            }
            ctx.closePath();
        }
        ctx.shadowColor = Qt.rgba(0, 0, 0, 0.28);
        ctx.shadowBlur = 5;
        ctx.shadowOffsetY = 1;
        ctx.fillStyle = grad;
        ctx.fill();

        // A bright edge along the top of each drift, so the hills catch the light
        ctx.shadowColor = "transparent";
        ctx.beginPath();
        for (const [a, b] of runs) {
            ctx.moveTo(px(a), base - h[a]);
            topPath(a, b);
        }
        ctx.lineWidth = 1.2;
        ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.95);
        ctx.stroke();

        // Whatever a window above covers is cut back out
        for (const r of map.blocked)
            ctx.clearRect(r[0] - offsetX - 2, 0, r[1] - r[0] + 4, canvasH);
    }

    // ---------- Flakes ----------

    function spawn(f: var, anywhere: bool): void {
        const w = width;
        f.depth = Math.random();
        f.size = 2.2 + f.depth * 4.5 + Math.random() * 0.8;
        f.vy = (35 + f.depth * 75) * (0.85 + Math.random() * 0.3);
        f.phase = Math.random() * Math.PI * 2;
        f.freq = 0.4 + Math.random() * 1.1;
        f.sway = (6 + Math.random() * 18) * (0.5 + f.depth);
        // Upwind of the screen as well as over it, so a strong wind doesn't leave one side bare
        f.x = -w * 0.15 + Math.random() * w * 1.3 - wind * w * 0.15;
        f.y = anywhere ? -Math.random() * height : -f.size - Math.random() * 60;
    }

    function applyLook(dot: Item, f: var): void {
        dot.width = f.size;
        dot.height = f.size;
        dot.opacity = 0.45 + f.depth * 0.5;
    }

    function syncFlakes(): void {
        // The size isn't known yet while the loader is still building this, and flakes placed then
        // would all start at x 0 and fall as one column down the left edge
        if (width <= 0 || height <= 0)
            return;
        const next = flakes.slice(0, amount);
        for (let i = next.length; i < amount; i++) {
            const f = {};
            spawn(f, true);
            next.push(f);
        }
        flakes = next;
        for (let i = 0; i < amount; i++) {
            if (dots[i])
                applyLook(dots[i], flakes[i]);
        }
    }

    function resetGround(): void {
        groundMap = width > 0 ? makeMap(0, floorY, width, groundMax, 0, 24) : null;
    }

    // What something falling from prevBottom to bottom at x lands on, if anything
    function landing(cx: real, prevBottom: real, bottom: real, skip: var, widgetsOk: bool): var {
        const maps = activeCaps;
        for (let m = 0; m < maps.length; m++) {
            const map = maps[m];
            if (map === skip || cx < map.x0 || cx > map.x1)
                continue;
            if (map.kind === "widget" && !widgetsOk)
                continue;
            const s = surfaceAt(map, cx);
            if (!isNaN(s) && prevBottom <= s + 1 && bottom >= s)
                return map;
        }
        return null;
    }

    // The pointer as a brush. It sweeps snow off any pile it passes through, flicking it the way it
    // was going, and pushes falling flakes aside. Only while it moves: resting it on a pile leaves
    // the pile alone
    function brush(dt: real): void {
        if (!pointerActive) {
            hadPointer = false;
            return;
        }
        const px = pointer.x;
        const py = pointer.y;
        if (!hadPointer) {
            hadPointer = true;
            lastPointer = Qt.point(px, py);
            return;
        }

        const dx = px - lastPointer.x;
        const dy = py - lastPointer.y;
        lastPointer = Qt.point(px, py);
        const moved = Math.hypot(dx, dy);
        if (moved < 0.5)
            return;

        const pvx = dx / Math.max(0.008, dt);
        const pvy = dy / Math.max(0.008, dt);
        const radius = 16;
        const widgetsOk = settle && !ledgesHidden && ledgeOpacity > 0.9;

        const maps = [...activeCaps];
        if (ground && groundMap)
            maps.push(groundMap);
        for (const map of maps) {
            if (map.kind === "widget" && !widgetsOk)
                continue;
            if (px < map.x0 - radius || px > map.x1 + radius)
                continue;
            // Through the pile itself or just above it
            const top = map.y - map.max.reduce((a, b) => Math.max(a, b), 0) - 8;
            // The top row of widgets sits under the shell's border, which takes the pointer there,
            // so a sweep across the top of a card counts as well as one through the snow itself
            const reach = map.kind === "widget" ? 32 : 6;
            if (py < top || py > map.y + reach)
                continue;

            // Along the whole stroke since the last frame, so a quick swipe doesn't skip cells
            const from = Math.floor((Math.min(px, px - dx) - radius - map.x0) / cell);
            const to = Math.ceil((Math.max(px, px - dx) + radius - map.x0) / cell);
            // Always some way off sideways, the way the pointer went, so it clears the pile rather
            // than falling straight back on it
            const dir = dx >= 0 ? 1 : -1;
            const throwX = dir * Math.max(160, Math.min(500, Math.abs(pvx) * 0.5));
            const throwY = Math.min(-120, Math.max(-500, pvy * 0.4 - 160));
            const stride = 2;
            let changed = false;
            for (let i = Math.max(0, from); i <= Math.min(map.n - 1, to); i++) {
                const take = map.h[i];
                if (take <= 0.05 || map.mask[i])
                    continue;
                map.h[i] = 0;
                changed = true;
                if (i % stride === 0 && take > 0.15)
                    throwClump(map.x0 + i * cell, map.y - take, throwX, throwY, Math.min(8, 2.5 + take * 0.7 + Math.random()), map, 2);
            }
            if (changed)
                map.dirty = true;
        }

        // Flakes near the pointer are pushed out of its way
        const reach = 60;
        for (let i = 0; i < flakes.length; i++) {
            const f = flakes[i];
            const fx = f.x + f.size / 2 - px;
            const fy = f.y + f.size / 2 - py;
            const d2 = fx * fx + fy * fy;
            if (d2 > reach * reach)
                continue;
            const d = Math.max(4, Math.sqrt(d2));
            const push = (1 - d / reach) * Math.min(1, moved / 6);
            f.x += (fx / d) * push * 14 + dx * push * 0.6;
            f.y += (fy / d) * push * 6 + dy * push * 0.3;
        }
    }

    function step(dt: real): void {
        time += dt;

        const w = width;
        const h = height;
        // A slow, uneven gust on top of the set wind, so the fall never looks mechanical
        const gust = (Math.sin(time * 0.11) * 0.6 + Math.sin(time * 0.29 + 1.3) * 0.4) * 18;
        const windV = wind * 90 + gust;
        const widgetsOk = settle && !ledgesHidden && ledgeOpacity > 0.9;
        const landGround = ground && groundMap;
        const now = Date.now();

        // A window that has stopped sends no more readings, so it is noticed here: the snow on it
        // gets the jolt of it stopping
        for (const map of activeCaps) {
            if (map.kind === "window" && (map.vx !== 0 || map.vy !== 0) && now - map.t > 90) {
                jolt(map, -map.vx, -map.vy, map.vx, map.vy, (now - map.t) / 1000);
                map.vx = 0;
                map.vy = 0;
                // Back from wherever it was carried on to, onto the window where it stopped
                syncCanvas(map);
            }
        }

        brush(dt);

        // Between readings a moving window's snow carries on at the window's last speed, so it keeps
        // up with a drag instead of stepping after it
        for (const map of activeCaps) {
            if (map.kind === "window" && map.canvas && (map.vx !== 0 || map.vy !== 0)) {
                const age = Math.min(0.05, (now - map.t) / 1000);
                map.canvas.x = map.lx + map.vx * age;
                map.canvas.y = map.y - capMax - 4 + map.vy * age;
            }
        }

        for (let i = 0; i < flakes.length; i++) {
            const f = flakes[i];
            const dot = dots[i];
            if (!dot)
                continue;

            const prevBottom = f.y + f.size;
            f.x += (windV * (0.4 + 0.6 * f.depth) + Math.sin(f.phase + time * f.freq) * f.sway) * dt;
            f.y += f.vy * speed * dt;

            const bottom = f.y + f.size;
            const cx = f.x + f.size / 2;
            let done = false;

            if (f.depth > 0.45) {
                const map = landing(cx, prevBottom, bottom, null, widgetsOk);
                if (map) {
                    deposit(map, cx, f.size * capGain * (0.6 + Math.random() * 0.8));
                    done = true;
                }
            }

            if (!done && landGround) {
                const s = surfaceAt(groundMap, cx);
                if (!isNaN(s) && bottom >= s) {
                    deposit(groundMap, cx, f.size * groundGain * (0.6 + Math.random() * 0.8));
                    done = true;
                }
            }

            if (!done && f.y > h)
                done = true;

            if (done) {
                spawn(f, false);
                applyLook(dot, f);
            } else if (f.x < -w * 0.2) {
                f.x += w * 1.4;
            } else if (f.x > w * 1.2) {
                f.x -= w * 1.4;
            }

            dot.x = f.x;
            dot.y = f.y;
        }

        // Clumps fall properly, accelerating, and land on whatever is under them
        for (let i = 0; i < clumps.length; i++) {
            const c = clumps[i];
            if (!c.on)
                continue;
            const dot = clumpDots[i];

            const prevBottom = c.y + c.size;
            c.vy = Math.min(900, c.vy + gravity * dt);
            c.vx *= Math.exp(-dt * 1.2);
            c.x += (c.vx + windV * 0.3) * dt;
            c.y += c.vy * dt;
            c.grace -= dt;

            const bottom = c.y + c.size;
            const cx = c.x + c.size / 2;
            let done = false;

            if (c.vy > 0) {
                const map = landing(cx, prevBottom, bottom, c.grace > 0 ? c.from : null, widgetsOk);
                if (map) {
                    deposit(map, cx, c.size * 0.45);
                    done = true;
                } else if (landGround) {
                    const s = surfaceAt(groundMap, cx);
                    if (!isNaN(s) && bottom >= s) {
                        deposit(groundMap, cx, c.size * 0.25);
                        done = true;
                    }
                }
            }

            if (done || c.y > h + 20 || c.x < -50 || c.x > w + 50) {
                c.on = false;
                if (dot)
                    dot.visible = false;
            } else if (dot) {
                dot.x = c.x;
                dot.y = c.y;
            }
        }

        meltClock += dt;
        if (meltClock >= 1) {
            const keep = Math.exp(-meltClock / meltTime);
            meltClockLast = meltClock;
            meltClock = 0;
            for (const map of [...activeCaps, groundMap]) {
                if (!map)
                    continue;
                let any = false;
                // Old snow also sinks, settling steadily lower. It goes fastest in the dips between
                // the drifts and slowest on their crests, so a ledge left a long time ends up with a
                // few mounds on it rather than filling up into one even bar
                const prof = map.profile;
                for (let j = 0; j < map.n; j++) {
                    if (map.h[j] > 0.05) {
                        const sink = sinkRate * meltClockLast * (prof ? 0.05 + 2.2 * Math.pow(1 - Math.min(1, prof[j]), 1.5) : 1);
                        map.h[j] = Math.max(0, map.h[j] * keep - sink);
                        any = true;
                    }
                }
                if (any)
                    map.dirty = true;
            }
        }

        // Piles are repainted at most 20 times a second; that is plenty even while being thrown about
        paintClock += dt;
        if (paintClock >= 0.05) {
            paintClock = 0;
            for (const map of activeCaps) {
                if (map.dirty && map.canvas) {
                    map.dirty = false;
                    map.canvas.requestPaint();
                }
            }
            if (groundMap?.dirty && groundCanvas.visible) {
                groundMap.dirty = false;
                groundCanvas.requestPaint();
            }
        }
    }

    onAmountChanged: syncFlakes()
    onLedgeSourceChanged: {
        if (ledgeSource) {
            lastWidgetSource = ledgeSource;
            updateWidgets();
        }
    }
    onOnWindowsChanged: updateWindows()
    onWidthChanged: {
        resetGround();
        if (flakes.length === 0)
            syncFlakes();
    }
    onHeightChanged: {
        if (flakes.length === 0)
            syncFlakes();
    }
    onFloorYChanged: {
        if (groundMap)
            groundMap.y = floorY;
    }

    Component.onCompleted: {
        if (ledgeSource)
            lastWidgetSource = ledgeSource;
        const cl = [];
        for (let i = 0; i < clumpCount; i++)
            cl.push({
                on: false
            });
        clumps = cl;
        resetGround();
        syncFlakes();
        updateWidgets();
        updateWindows();
    }

    WindowLedges {
        id: windowSource

        screen: root.screen
        active: root.onWindows
        onSampled: root.updateWindows()
    }

    FrameAnimation {
        running: root.simulating && root.smooth
        onTriggered: root.step(Math.min(0.05, frameTime))
    }

    // NOTE(fork): always a timer, never every frame. A frame-driven animation keeps the whole
    // background surface - wallpaper, blurred cards and all - redrawing at the screen's refresh rate,
    // 120 a second on this panel, which cost the shell about a third of a core for some small white
    // dots. Flakes drift slowly enough that 60 steps a second looks no different
    Timer {
        property real last

        interval: root.throttled ? 33 : 16
        repeat: true
        running: root.simulating && !root.smooth
        onRunningChanged: last = Date.now()
        onTriggered: {
            const now = Date.now();
            const dt = Math.min(0.05, (now - last) / 1000);
            last = now;
            root.step(dt);
        }
    }

    // The flakes
    Item {
        anchors.fill: parent
        opacity: root.running && !windowSource.fullscreen ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Repeater {
            model: root.amount

            onItemAdded: (index, item) => {
                root.dots[index] = item;
                if (root.flakes[index])
                    root.applyLook(item, root.flakes[index]);
            }
            onItemRemoved: (index, item) => {
                if (root.dots[index] === item)
                    root.dots[index] = null;
            }

            Rectangle {
                x: -10
                y: -10
                radius: width / 2
                color: "white"
            }
        }
    }

    // The ground pile, along the bottom just above the bar
    Canvas {
        id: groundCanvas

        visible: root.ground
        x: 0
        y: root.floorY - height
        width: root.width
        height: root.groundMax + 4

        onPaint: {
            if (root.groundMap)
                root.paintPile(getContext("2d"), root.groundMap, height, root.groundMap.lx, 0, height);
        }
    }

    // The snow resting on the cards, drawn over them
    Item {
        property real shown: root.ledgesHidden || !root.settle ? 0 : 1

        parent: root.capLayer
        anchors.fill: parent
        opacity: shown * root.ledgeOpacity
        visible: !!root.capLayer && opacity > 0

        Behavior on shown {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Repeater {
            model: root.capLayer ? root.widgetKeys : []

            Pile {}
        }
    }

    // The snow resting on windows, and the clumps knocked off anything, drawn over the windows
    Item {
        parent: root.windowCapLayer ?? root.capLayer ?? root
        anchors.fill: parent
        visible: !windowSource.fullscreen

        Repeater {
            model: root.onWindows ? root.windowKeys : []

            Pile {}
        }

        Repeater {
            model: root.clumpCount

            onItemAdded: (index, item) => root.clumpDots[index] = item
            onItemRemoved: (index, item) => {
                if (root.clumpDots[index] === item)
                    root.clumpDots[index] = null;
            }

            Rectangle {
                visible: false
                radius: width / 2
                color: "#f6f9ff"
                border.width: 0.5
                border.color: "#d7e1ee"
            }
        }
    }

    component Pile: Canvas {
        id: pile

        required property string modelData
        property var map: null

        height: root.capMax + 4 + root.lip + 2

        Component.onCompleted: {
            map = root.caps[modelData] ?? null;
            if (map) {
                map.canvas = pile;
                root.syncCanvas(map);
                requestPaint();
            }
        }
        Component.onDestruction: {
            if (map?.canvas === pile)
                map.canvas = null;
        }

        onPaint: {
            if (map)
                root.paintPile(getContext("2d"), map, root.capMax + 4, map.lx, root.lip, height);
        }
    }
}
