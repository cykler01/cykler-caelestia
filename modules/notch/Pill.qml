import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services

// No background/border/shadow here - the shared blob group in
// modules/drawers/ContentWindow.qml (PanelBg { panel: panels.notch }) paints
// the fluid, deforming background behind this, same as every other drawer
// panel (dashboard, osd, popouts, etc.). This is just the foreground content.
Item {
    id: root

    // Set by the Wrapper: whether cava has a real level to draw yet (see cavaWarm there), and
    // whether what is playing is the in-shell player rather than an MPRIS one
    property bool cavaWarm
    property bool local
    // What to show: the playing track (cover, title, visualiser) and/or the clock
    property bool showMedia: true
    property bool showClock
    // NOTE(fork): the brief pill that comes down on a track change, where the name is the whole point
    // of it being there, so it is out even in the compact look. Set by the Wrapper.
    property bool trackChanged

    // NOTE(fork): which Dynamic Island activity has the notch, if any: "keylock", "privacy", "notif", or ""
    // for the standing content (clock, media). Set by the Wrapper from NotchIsland.
    property string activity

    // NOTE(fork): a side bubble put away from the bubble itself carries on running with only a
    // small mark here to say so. Pressing the mark brings the bubble back. Set by the Wrapper.
    property bool timerTucked
    property bool stopwatchTucked
    property bool downloadsTucked
    property bool recordingTucked

    readonly property string trackTitle: root.visibleText(root.local ? Music.title : Players.recentPlayer?.trackTitle ?? "")
    readonly property string trackArtist: root.visibleText(root.local ? Music.artist : Players.recentPlayer?.trackArtist ?? "")

    // NOTE(fork): a title can be nothing but blank "filler" characters (the Hangul filler, braille
    // blank, zero-width spaces and so on). They draw nothing but take up room, so a title of them
    // stretched the notch out to its widest around an empty gap. Dropped, with runs of spaces
    // squashed, so a blank title is an empty one
    function visibleText(s: string): string {
        return s.replace(/[ㅤᅟᅠﾠ⠀​-‏⁠-⁤﻿᠎­͏឴឵]/g, "").replace(/\s+/g, " ").trim();
    }

    // NOTE(fork): the activity last shown, kept while it fades out so the content is not pulled
    // out from under the fade, and so a switch straight from one activity to another has something
    // to cross from
    property string shownActivity: "keylock"
    // Whether the activity content is still worth having around: up as soon as there is one, and
    // held for the fade once there is not. The pill's size follows it for as long as it is held,
    // so the island collapses after the content has gone rather than during it.
    property bool activityHeld

    // NOTE(fork): the compact look (Config.notch.compact, on by default) - the cover art and the
    // visualiser either side of the clock, and no track title between them until the pill is hovered
    readonly property bool minimal: Config.notch.compact

    // NOTE(fork): whether the pointer is over the pill. Set by the Wrapper, which is the one that
    // watches for it (the pill only sees the pointer while there is a name to bring out - see
    // takesPointer there)
    property bool hovered

    // Whether the track's name is out: always in the wider layout, and in the compact one while the
    // pointer is over the pill or the pill has just come down for a new track (see trackChanged)
    readonly property bool showTrack: root.showMedia && (!root.minimal || root.hovered || root.trackChanged)

    // Eased 0..1 versions of the sections that grow in and out instead of snapping
    property real clockProg: showClock ? 1 : 0
    property real trackProg: root.showTrack ? 1 : 0
    property real mediaDivider: showClock && root.showTrack ? 1 : 0

    // Whether the visualiser moves at all: not while Power & battery has visualisers paused or animations off
    // Set by the wrapper: false for a standing pill on battery
    property bool allowLive: true

    // NOTE(fork): whether something is actually making sound right now. Nothing is moving the bars
    // when nothing is, so they are left resting as a flat row of dots - following cava down to its
    // silence instead made the visualiser look like it had gone away
    property bool playing

    readonly property bool live: allowLive && !PowerSaving.pauseVisualisers && PowerSaving.animations

    // What the bars show, refreshed at the shared decorative rate by the timer below. It used to be a binding on the
    // analyser's output, which re-ran the grouping (and allocated a list) on every one of its ~85 updates a second.
    property var spectrum: Array(barCount).fill(0.2)

    // Sitting inside the bar rather than hanging from it: smaller everything, one line, no date
    property bool compact

    // An activity never draws in the bar band - the Wrapper pulls the notch back out of it first
    // (see activityPop there) - so the compact layout only applies to the standing content
    readonly property bool tight: root.compact && !root.activityHeld

    readonly property int coverSize: tight ? Tokens.padding.large + 4 : Tokens.padding.extraLarge
    readonly property int hPad: tight ? Tokens.padding.medium : Tokens.padding.large
    readonly property int vPad: tight ? Tokens.padding.small : Tokens.padding.medium

    // What the pill is sized by: the activity while it has one, the standing content otherwise
    readonly property Item currentContent: root.activityHeld ? activityLoader : standing

    // Drives the placeholder pattern below; only ticks while that pattern is actually on screen
    property real placeholderPhase

    // The bars are drawn as one row across the full width of the visualiser box (see singleRow
    // below), so the count has to follow the size of the pill: more than this and they come out
    // narrower than the gaps between them
    readonly property int barCount: Math.max(3, Math.round(root.coverSize / 5))

    // Groups the shell's full-width spectrum down to the bars the pill has room for, taking the
    // peak of each group so a band sitting next to a loud one doesn't disappear
    function sampleSpectrum(values: var, count: int): var {
        const bars = [];
        if (!values || values.length === 0)
            return bars;

        const step = values.length / count;
        for (let i = 0; i < count; i++) {
            const start = Math.floor(i * step);
            const end = Math.max(start + 1, Math.floor((i + 1) * step));
            let peak = 0;
            for (let j = start; j < end && j < values.length; j++)
                peak = Math.max(peak, values[j]);
            bars.push(peak);
        }
        return bars;
    }

    // Stands in for the spectrum until cava has a level to report, so the first pill of a session
    // (where cava is starting cold and its autosensitivity takes about a second to ramp the bars
    // up from nothing) shows a moving equaliser rather than an empty box. Two detuned waves per
    // bar, under an envelope that lifts the middle bars, so it reads as a spectrum rather than a
    // row of pulsing dots. Runs 0.25 to 0.65, the height range the real bars hand over in, so the
    // swap does not read as a jump.
    function placeholderSpectrum(count: int): var {
        const bars = [];
        for (let i = 0; i < count; i++) {
            const envelope = 0.55 + 0.45 * (1 - Math.abs((i + 0.5) / count * 2 - 1));
            const wave = 0.5 + 0.32 * Math.sin(root.placeholderPhase * (1 + i * 0.19) + i * 1.7) + 0.18 * Math.sin(root.placeholderPhase * (2.2 + i * 0.11) + i * 0.7);
            bars.push(0.25 + 0.4 * envelope * wave);
        }
        return bars;
    }

    implicitWidth: currentContent.implicitWidth + hPad * 2

    implicitHeight: currentContent.implicitHeight + vPad * 2

    // An activity can be what brings the pill into being in the first place (the Wrapper only
    // loads it once the notch has something to show), in which case there is no change to catch
    Component.onCompleted: {
        if (root.activity !== "") {
            root.shownActivity = root.activity;
            root.activityHeld = true;
        }
    }

    onActivityChanged: {
        if (root.activity !== "") {
            root.shownActivity = root.activity;
            root.activityHeld = true;
            holdTimer.stop();
        } else {
            holdTimer.restart();
        }
    }

    Behavior on clockProg {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on mediaDivider {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    // NOTE(fork): the name comes out on the spatial curve, the same one the pill's own width is
    // normally eased by. The Wrapper leaves its width to this reveal while the pill is hovered (see
    // the Behavior on implicitWidth there), so the two are not two animations racing: the pill and
    // the background behind it follow the name out rather than the name outrunning them
    Behavior on trackProg {
        Anim {
            type: Anim.DefaultSpatial
        }
    }

    // Lets go of the activity content once its fade has run
    Timer {
        id: holdTimer

        interval: Tokens.anim.durations.expressiveDefaultEffects + 50
        onTriggered: root.activityHeld = false
    }

    // The island's content, over the standing content it crossfades with
    Loader {
        id: activityLoader

        anchors.centerIn: parent

        active: root.activityHeld
        opacity: root.activity === "" ? 0 : 1
        visible: opacity > 0
        sourceComponent: root.shownActivity === "notif" ? notifPill : root.shownActivity === "privacy" ? privacyPill : lockPill

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Item {
        id: standing

        anchors.centerIn: parent

        implicitWidth: layout.implicitWidth
        implicitHeight: layout.implicitHeight
        opacity: root.activity === "" ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        RowLayout {
            id: layout

            anchors.centerIn: parent
            spacing: Tokens.spacing.medium

            // NOTE(fork): the compact layout's cover, to the left of the clock. Only one of the two
            // covers is ever visible - the wider layout's is past the divider below - and a hidden
            // item takes no room in the row, so the clock sits between them on its own
            PillCover {
                visible: root.showMedia && root.minimal
            }

            // Grows and fades in rather than popping; the box's width follows the clock's own
            Item {
                visible: root.clockProg > 0
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: clockColumn.implicitWidth * root.clockProg
                implicitHeight: clockColumn.implicitHeight
                opacity: root.clockProg
                clip: true

                ColumnLayout {
                    id: clockColumn

                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 0

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            text: `${Time.hourStr}:${Time.minuteStr}`
                            color: Colours.palette.m3primary
                            font: root.tight ? Tokens.font.label.builders.large.weight(Font.DemiBold).build() : Tokens.font.title.builders.small.weight(Font.DemiBold).build()
                        }

                        StyledText {
                            visible: Units.twelveHourClock
                            text: Time.amPmStr.toLowerCase()
                            color: Colours.palette.m3primary
                            font: Tokens.font.label.small
                        }
                    }

                    StyledText {
                        visible: !root.tight
                        Layout.alignment: Qt.AlignHCenter
                        text: Time.format("ddd d MMM")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                }
            }

            // NOTE(fork): what is left of a side bubble that has been put away - enough to say the
            // countdown is still counting or the download still running, and to bring the bubble
            // back when it is pressed. The pill's own width eases, so these grow it rather than
            // appearing in it.
            RowLayout {
                visible: root.timerTucked || root.stopwatchTucked || root.downloadsTucked || root.recordingTucked
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                Mark {
                    visible: root.recordingTucked
                    icon: "screen_record"
                    onClicked: NotchIsland.recordingTucked = false
                }

                Mark {
                    visible: root.downloadsTucked
                    icon: "download"
                    onClicked: NotchIsland.downloadsTucked = false
                }

                Mark {
                    visible: root.timerTucked
                    icon: "timer"
                    onClicked: NotchIsland.timerTucked = false
                }

                Mark {
                    visible: root.stopwatchTucked
                    icon: "timelapse"
                    onClicked: NotchIsland.stopwatchTucked = false
                }
            }

            StyledRect {
                visible: root.mediaDivider > 0
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: root.mediaDivider
                Layout.preferredHeight: root.coverSize
                opacity: root.mediaDivider
                color: Colours.palette.m3outlineVariant
            }

            PillCover {
                visible: root.showMedia && !root.minimal
            }

            // The track's name. Its box is only as wide as it is far through coming out and clips
            // what does not fit yet, so the compact pill opens out to the name rather than the
            // text appearing in a pill that has already jumped to its wider size
            Item {
                visible: root.trackProg > 0
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Math.max(0, trackRow.implicitWidth * root.trackProg)
                implicitHeight: trackRow.implicitHeight
                opacity: root.trackProg
                clip: true

                RowLayout {
                    id: trackRow

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.spacing.medium

                    StyledText {
                        id: primaryText

                        // Each of title and artist gets its own budget and elides on its own, so a long
                        // one can't eat into the other's space - they used to share one combined string
                        Layout.alignment: Qt.AlignVCenter
                        Layout.maximumWidth: root.tight ? Math.min(Config.notch.maxTitleWidth, 200) : Config.notch.maxTitleWidth
                        // Without showArtist this is just the title - artistFirst only matters once
                        // there are two fields to order
                        text: Config.notch.showArtist && Config.notch.artistFirst ? root.trackArtist : root.trackTitle
                        color: Colours.palette.m3onSurface
                        font: root.tight ? Tokens.font.label.large : Tokens.font.title.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: Config.notch.showArtist && root.trackArtist !== "" && root.trackTitle !== ""
                        Layout.alignment: Qt.AlignVCenter
                        text: Tr.trCtx("-", "separates track title and artist")
                        color: Colours.palette.m3outlineVariant
                        font: primaryText.font
                    }

                    StyledText {
                        visible: Config.notch.showArtist && root.trackArtist !== "" && root.trackTitle !== ""
                        Layout.alignment: Qt.AlignVCenter
                        Layout.maximumWidth: root.tight ? Math.min(Config.notch.maxTitleWidth, 200) : Config.notch.maxTitleWidth
                        text: Config.notch.artistFirst ? root.trackTitle : root.trackArtist
                        color: Colours.palette.m3onSurface
                        font: primaryText.font
                        elide: Text.ElideRight
                    }
                }
            }

            Item {
                id: visualiserWrapper

                // Matches root.coverSize so the cover and visualiser carry the
                // same visual weight either side of the title.
                // NOTE(fork): for as long as the pill is showing a track at all, paused or not:
                // following playback this closely pulled the bars out from beside the cover every
                // time it paused and put them back when it resumed, so the pill rearranged itself on
                // a pause. With nothing making sound they rest as a flat row of dots instead (see
                // playing), and nothing is left moving when they are up
                // NOTE(fork): ...but once nothing has played for a moment and the bars have come down
                // to their row of dots, they fold away rather than sit there as dead dots. Folded,
                // not hidden: the width eases out and back, so the pill slides rather than jumps,
                // and the delay keeps a track change or a quick pause from making it fidget
                property bool idle

                visible: root.showMedia && (!idle || opacity > 0.01)
                opacity: idle ? 0 : 1
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: idle ? 0 : root.coverSize
                Layout.preferredHeight: root.coverSize

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                Behavior on Layout.preferredWidth {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                Timer {
                    id: idleTimer

                    interval: 1500
                    running: !root.playing && bars.settled
                    onTriggered: visualiserWrapper.idle = true
                }

                Connections {
                    function onPlayingChanged(): void {
                        if (root.playing)
                            visualiserWrapper.idle = false;
                    }

                    target: root
                }

                // Power Saver can pause audio capture; the bars then rest flat (see PowerSaving)
                ServiceRef {
                    service: !root.live || !root.showMedia || !root.playing ? null : Audio.cava
                }

                VisualiserBars {
                    id: bars

                    anchors.fill: parent

                    // Centred on the middle line and reflected above and below it rather than rising
                    // from the bottom of the pill, where the bars sat low enough to be easy to miss,
                    // and as one spectrum across the width: the component's default layout would
                    // draw this same spectrum twice, mirrored beside itself
                    // (see mirrored/singleRow in plugin/src/Caelestia/Components/visualiserbars.hpp)
                    mirrored: true
                    singleRow: true
                    values: root.spectrum
                    primaryColor: Colours.palette.m3primary
                    secondaryColor: Colours.palette.m3inversePrimary
                    rounding: Tokens.rounding.small
                    // A quarter of the smallest spacing token: the bars here are only a few pixels
                    // wide, so a full-sized gap between them would swallow them whole
                    spacing: Tokens.spacing.extraSmall / 4
                    animationDuration: Tokens.anim.durations.normal
                }

                // The one thing that moves the visualiser, at the shared decorative rate (PowerSaving.fps). It replaces
                // frame-driven animations: those ask for a redraw on every screen refresh for as long as they run, which
                // kept the whole shell window redrawing at full rate (and most of its power) for a few small bars. It
                // runs for playback, and for the few frames it takes the bars to come down to rest after it has stopped,
                // so that they fall back rather than freezing where they were. Not live, nothing runs at all.
                Timer {
                    property real last

                    interval: PowerSaving.frameMs
                    repeat: true
                    triggeredOnStart: true
                    running: root.showMedia && root.live && (root.playing || !bars.settled)
                    onRunningChanged: last = Date.now()
                    onTriggered: {
                        const now = Date.now();
                        const dt = Math.min(0.25, (now - last) / 1000);
                        last = now;

                        // Nothing left to sample: the spectrum is already where rest() put it and the bars
                        // only need frames until they have settled onto it, at which point this stops again
                        if (!root.playing) {
                            if (!bars.settled)
                                bars.advance(dt);
                            return;
                        }

                        if (!root.cavaWarm)
                            root.placeholderPhase += dt * 4;
                        root.spectrum = root.cavaWarm ? root.sampleSpectrum(Audio.cava.values, root.barCount) : root.placeholderSpectrum(root.barCount);
                        if (!bars.settled)
                            bars.advance(dt);
                    }
                }

                // The bars come down to a flat row of dots and stay there. While the pill can animate they are left
                // to the timer above to settle onto it, so a paused or finished track has them fall back rather than
                // stop dead; when it cannot run (not live, or nothing on screen) they are snapped there outright,
                // since bars that are only going to stop moving anyway are no reason to keep redrawing the notch
                function rest(): void {
                    root.spectrum = Array(root.barCount).fill(0.2);
                    if (!root.live || !root.showMedia)
                        Qt.callLater(() => bars.advance(1));
                }

                Connections {
                    function onLiveChanged(): void {
                        if (!root.live)
                            visualiserWrapper.rest();
                    }


                    // Playback stopping leaves the bars where they were, since the timer above only
                    // ticks while something is playing: they go back to resting instead. The same goes
                    // for a track that is already paused when the pill comes up on it - the bars are
                    // only drawn from their first advance, so resting them keeps them from being an
                    // empty box where the visualiser now stands whether or not anything is playing
                    function onShowMediaChanged(): void {
                        if (!root.showMedia || !root.playing)
                            visualiserWrapper.rest();
                    }

                    function onPlayingChanged(): void {
                        if (!root.playing)
                            visualiserWrapper.rest();
                    }

                    target: root
                }

                Component.onCompleted: {
                    idle = !root.playing;
                    if (!root.live || !root.playing)
                        rest();
                }
            }
        }
    }

    Component {
        id: lockPill

        LockPill {}
    }

    Component {
        id: privacyPill

        PrivacyPill {}
    }

    Component {
        id: notifPill

        NotifPill {}
    }

    // The playing track's art, spun while playback is live. One declaration for both places it
    // sits: left of the clock in the compact layout, and past the divider in the wider one
    component PillCover: CoverArt {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: root.coverSize
        Layout.preferredHeight: root.coverSize
        source: root.local ? Music.coverPath : Players.getArtUrl(Players.recentPlayer)
        // Turns only while the pill is allowed to animate (the same rule as the visualiser): a rotating shape
        // inside two effect layers redraws every frame, which was most of what music cost in the notch
        spinning: root.live && (root.local ? Music.playing : (Players.recentPlayer?.isPlaying ?? false))
    }

    // A mark for a side bubble that has been put away: an outline glyph rather than a filled one,
    // so it reads as a small note on the pill rather than another button competing with the clock.
    // isToggle leaves the glyph unfilled; optimistic keeps the press from lighting it up, since
    // pressing it does not turn anything on - it brings the bubble back (see ButtonBase)
    component Mark: IconButton {
        type: IconButton.Text
        isToggle: true
        optimistic: false
        checked: false
        padding: Tokens.padding.extraSmall / 2
        font: root.tight ? Tokens.font.icon.small : Tokens.font.icon.medium
        inactiveOnColour: Colours.palette.m3primary
    }
}
