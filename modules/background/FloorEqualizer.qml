pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services
import qs.modules.background.widgets

// NOTE(fork): the floor equalizer - a large spectrum spanning the bottom edge of the screen,
// where the wallpaper visualiser spreads across the wallpaper itself. Levels are sampled from
// cava every frame, and each bar eases towards them in step() rather than through a Behavior,
// which restarted its whole animation on every reading and lagged the music.
//
// Config.background.floorEqualizer.position hangs it from the top instead ("ceiling"), and
// .style swaps the bars for the wallpaper visualiser's wave ("wave") or just its outline
// ("line"), mirrored top to bottom on the ceiling so the crests point down into the screen.
// .bars sets its own density, .barShape squares the bars off and .colour paints it in the
// theme, a gradient or the full hue wheel ("chroma")
Item {
    id: root

    // The screen it spans, for its default height. Optional: the lock screen's floor equalizer
    // element sets the height itself (modules/lock/canvas)
    property ShellScreen screen

    // Its settings, from Config.background.floorEqualizer unless whoever creates it hands over its
    // own, as the lock screen's equalizer element does from its options
    property string positionSetting: Config.background.floorEqualizer.position ?? "floor"
    property string styleSetting: Config.background.floorEqualizer.style ?? "bars"
    property string colourSetting: Config.background.floorEqualizer.colour ?? "theme"
    property string shapeSetting: Config.background.floorEqualizer.barShape ?? "rounded"
    property int barsSetting: Config.background.floorEqualizer.bars ?? 0
    property real amplitudeSetting: Config.background.floorEqualizer.amplitude ?? 1
    property real smoothnessSetting: Config.background.floorEqualizer.smoothness ?? 1
    property string responseSetting: Config.background.floorEqualizer.response ?? "linear"
    property bool autoHideSetting: Config.background.floorEqualizer.autoHide ?? true

    // Cava's band count, shared with every other visualiser
    readonly property int sourceCount: Math.max(1, GlobalConfig.services.visualiserBars)
    // How many it is drawn with: its own setting if it has one, resampled from cava's bands
    readonly property int barCount: {
        const own = root.barsSetting;
        return own > 0 ? Math.max(8, Math.min(240, own)) : root.sourceCount;
    }
    readonly property bool square: root.shapeSetting === "square"
    readonly property string colourMode: {
        const c = root.colourSetting;
        return c === "gradient" || c === "chroma" ? c : "theme";
    }
    // Where the hue wheel starts for chroma, turned a little every reading so the colours drift
    // along the spectrum (a full turn about every 20 seconds)
    property real hueShift: 0
    // Kept deliberately low so it reads as an accent along the bottom edge rather than a panel,
    // then scaled by the amplitude set in Nexus > Panels
    readonly property real amplitude: Math.max(0.5, Math.min(3, root.amplitudeSetting))
    // How slowly the levels are eased towards each reading, set in Nexus > Panels: 1 is the
    // original feel, 0 snaps straight to every reading
    readonly property real smoothness: Math.max(0, Math.min(2, root.smoothnessSetting))
    // How a level (0-1) maps to height, set in Nexus > Panels. The frequency side is already
    // logarithmic (cava spreads the bands over 50 Hz - 10 kHz on a log scale), so this is only
    // the loudness response
    readonly property string response: root.responseSetting
    property real maxBarHeight: Math.round(Math.max(56, (root.screen?.height ?? 1080) * 0.08) * root.amplitude)
    property var levels: []

    // NOTE(fork): whether anything has made a sound lately. Read off the levels themselves rather
    // than a media player's state, so any audio counts (a video in the browser, a game) and not
    // only music. Starts false so it fades in on the first sound rather than flashing up idle
    property bool hearing: false
    readonly property bool autoHide: root.autoHideSetting
    // A quiet room still reads a hair above zero, so anything at or under this counts as silence
    readonly property real silenceLevel: 0.02

    readonly property bool ceiling: root.positionSetting === "ceiling"
    readonly property string style: {
        const s = root.styleSetting;
        return s === "wave" || s === "line" ? s : "bars";
    }

    function shape(v: real): real {
        switch (root.response) {
        case "log":
            // Decibel-like: log10(1 + 9v) runs 0 -> 1 over 0 -> 1 but rises steeply early on
            return Math.log10(1 + 9 * v);
        case "sqrt":
            return Math.sqrt(v);
        case "exp":
            return v * v;
        }
        return v;
    }

    // The colour at a point across the spectrum (0 at the low end, 1 at the high end)
    function colourAt(t: real, alpha: real): color {
        if (root.colourMode === "chroma") {
            const h = (t * 0.85 + root.hueShift) % 1;
            return Qt.hsla(h, 0.75, Colours.light ? 0.5 : 0.68, alpha);
        }
        if (root.colourMode === "gradient") {
            const a = Colours.palette.m3primary;
            const b = Colours.palette.m3tertiary;
            return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, alpha);
        }
        return Qt.alpha(Colours.palette.m3primary, alpha);
    }

    // The level at a fractional band position, linearly between cava's two nearest bands
    function sample(values: var, pos: real): real {
        const i = Math.floor(pos);
        const f = pos - i;
        const a = values[i] ?? 0;
        const b = values[Math.min(root.sourceCount - 1, i + 1)] ?? a;
        return a + (b - a) * f;
    }

    function barGap(available: real): real {
        if (root.barCount <= 1)
            return 0;
        // A share of each bar's slot rather than a fixed token, so the bars stay chunky at a
        // hundred across a wide screen - the same reasoning as the visualiser card's barGap
        return Math.max(1, available / root.barCount * 0.25);
    }

    implicitHeight: root.maxBarHeight
    // Faded rather than hidden: the sampling below stops with visibility, and it is what notices
    // the sound coming back
    opacity: !root.autoHide || root.hearing ? 1 : 0

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    // Cava, and the PipeWire capture behind it, only runs while something references it
    ServiceRef {
        service: PowerSaving.pauseVisualisers ? null : Audio.cava
    }

    // Stepped every frame (capped to PowerSaving.visualiserFrameMs on battery) rather than from a timer at the
    // decorative rate: sampled at 30 a second, then eased over a few more of those ticks, the spectrum both
    // stepped visibly and trailed the music by a good tenth of a second
    FrameAnimation {
        property real pending: 0

        running: root.visible && !PowerSaving.pauseVisualisers

        onTriggered: {
            pending += frameTime;
            if (pending * 1000 < PowerSaving.visualiserFrameMs)
                return;
            const dt = Math.min(0.1, pending);
            pending = 0;
            root.step(dt);
        }
    }

    // The bars' eased heights. The wave styles ease the raw levels themselves (VisualiserWave)
    property var shown: []

    function step(dt: real): void {
        const values = Audio.cava.values;
        const n = root.barCount;
        // Spread across cava's bands, end to end. At the same count each lands on its own band
        const stretch = n > 1 ? (root.sourceCount - 1) / (n - 1) : 0;
        const next = new Array(n);
        let loudest = 0;
        let changed = root.levels.length !== n;
        for (let i = 0; i < n; i++) {
            const raw = Math.min(1, Math.max(0, root.sample(values, i * stretch)));
            // Silence is judged on the raw level, so the response curve can't change when it hides
            loudest = Math.max(loudest, raw);
            next[i] = Math.min(1, Math.max(0, root.shape(raw)));
            if (!changed && next[i] !== root.levels[i])
                changed = true;
        }
        if (changed)
            root.levels = next;

        if (root.style === "bars") {
            // Rates per second: quick to rise so a hit lands on the beat, slower to fall so it doesn't
            // flicker. The smoothness setting stretches both, and 0 (or animations off) snaps
            const snap = root.smoothness <= 0 || !PowerSaving.animations;
            const up = snap ? 1 : 1 - Math.exp(-dt * 40 / root.smoothness);
            const down = snap ? 1 : 1 - Math.exp(-dt * 14 / root.smoothness);
            const prev = root.shown;
            const eased = new Array(n);
            let moving = prev.length !== n;
            for (let i = 0; i < n; i++) {
                const p = prev[i] ?? 0;
                const t = next[i];
                const v = p + (t - p) * (t > p ? up : down);
                eased[i] = Math.abs(t - v) < 1e-3 ? t : v;
                if (!moving && eased[i] !== p)
                    moving = true;
            }
            if (moving)
                root.shown = eased;
        }

        if (root.colourMode === "chroma" && PowerSaving.animations)
            root.hueShift = (root.hueShift + dt / 20) % 1;

        if (loudest > root.silenceLevel) {
            root.hearing = true;
            silenceTimer.restart();
        }
    }

    // How long it has to stay quiet before it fades, so a gap between tracks or a quiet bar in a
    // song doesn't make it blink out
    Timer {
        id: silenceTimer

        interval: 2000
        onTriggered: root.hearing = false
    }

    RowLayout {
        anchors.fill: parent
        visible: root.style === "bars"
        spacing: root.barGap(parent.width)

        Repeater {
            model: root.barCount

            Item {
                required property int index

                Layout.fillWidth: true
                Layout.fillHeight: true

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    // Grown up from the floor, or down from the ceiling
                    anchors.bottom: root.ceiling ? undefined : parent.bottom
                    anchors.top: root.ceiling ? parent.top : undefined
                    width: parent.width
                    // A 2px floor keeps the row visible in a quiet room instead of collapsing
                    height: Math.max(2, parent.height * (root.shown[index] ?? 0))
                    radius: root.square ? 0 : Math.min(width / 2, height / 2)
                    color: root.colourAt(root.barCount > 1 ? index / (root.barCount - 1) : 0, 0.85)
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.style !== "bars"
        asynchronous: true

        sourceComponent: VisualiserWave {
            levels: root.levels
            barCount: root.barCount
            outlineOnly: root.style === "line"
            smoothing: root.smoothness
            // Coloured along the spectrum rather than in the theme's flat primary
            colourAt: root.colourMode === "theme" ? null : root.colourAt
            // Drawn floor-up, so flipped for the ceiling
            transform: Scale {
                origin.y: root.height / 2
                yScale: root.ceiling ? -1 : 1
            }
        }
    }
}
