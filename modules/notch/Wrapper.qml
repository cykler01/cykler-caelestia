pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services

// Small always-on-top-center pill that pops up briefly whenever the playing
// track changes (replacing the plain "now playing" toast), showing a mini
// visualiser plus cover/title. Hovering it peeks the Dashboard's Media tab
// (rather than duplicating that UI here) and restores whatever dashboard
// state was there before the peek once the cursor leaves.
//
// It follows whatever has something to say about what is playing - an MPRIS
// player, or the in-shell player - by the same rule the media tab uses to pick
// its source: with no external player open, the local player is what the pill
// is there for.
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    property bool shown

    // Whether cava has ever produced a spectrum with a real level in it, which is what the pill
    // uses to decide between its placeholder pattern and the real bars. Deliberately one way:
    // cava keeps the autosensitivity it has learned while it is stopped, so once it has ramped up
    // it does not have to again for the rest of the session, and a quiet passage never gets
    // mistaken for a cold start on a later pill.
    property bool cavaWarm: false

    // NOTE(fork): the drop shelf (services/Shelf.qml). Called up wherever the notch is while a file is
    // dragged towards it (fileDragNear, set from modules/drawers/Interactions.qml) or while it has
    // been asked up, and otherwise stands beside an empty workspace's notch for as long as it holds
    // anything, like a download does
    property bool fileDragNear
    readonly property bool shelfDropping: root.fileDragNear || shelfSegment.dropHovered
    readonly property bool shelfCalled: root.shelfDropping || Shelf.peek
    readonly property bool shelfShown: root.shelfCalled || (Shelf.count > 0 && emptyWorkspace)

    // NOTE(fork): the website's build (services/Builds.qml). A run in progress stands beside an
    // empty workspace's notch like a download; the moment it finishes is news wherever the notch
    // is, so that brings it down and out of the bar on any workspace, held open with the result
    readonly property bool buildCalled: Builds.notchWanted && Builds.flashing
    readonly property bool buildShown: Builds.notchWanted && (emptyWorkspace || Builds.flashing)

    // Whether the pill is showing the in-shell player rather than an MPRIS one. Whichever one is
    // actually making sound right now wins outright; if neither is, both sides remember what was
    // last playing for a while after it pauses (Players.recentPlayer / Music.recentlyPlaying) so
    // the notch does not lose what it was showing the moment playback stops, and in that case the
    // one that stopped most recently (Music.lastPlayedAt vs Players.rememberedAt) wins.
    readonly property bool local: Music.playing || (Players.active?.isPlaying !== true && Music.recentlyPlaying && (!Players.recentPlayer || Music.lastPlayedAt >= Players.rememberedAt))
    readonly property bool playing: root.local ? Music.playing : Players.active?.isPlaying === true
    // Whether there is still something worth showing, even if it is only paused right now.
    // NOTE(fork): except a browser's, once it has been paused for a while: a paused tab is not the
    // kind of thing the notch should stand there showing (see browserDropped in Players)
    readonly property bool hasRecent: root.local ? Music.recentlyPlaying : Players.recentPlayer !== null && Players.browserDropped !== Players.recentPlayer

    // No tiled windows cover this monitor's desktop (floating ones leave it visible), same rule as the desktop widgets
    readonly property var monitor: Hypr.monitorFor(screen)
    // NOTE(fork): from the monitor and window lists polled straight off Hyprland below, while they
    // are in. Quickshell's own Hyprland state is no use on 0.57: workspaces read as id -1, windows
    // opened since startup are dropped as being on an untracked workspace, and a monitor has no
    // active workspace or toplevels at all - so a desk of floating windows read as empty, or as
    // tiled, and the notch neither stepped aside for them nor polled to find out
    readonly property bool emptyWorkspace: {
        const wsId = root.hyprMon?.activeWorkspace?.id;
        if (root.clientsKnown && wsId !== undefined)
            return root.clients.every(o => o.workspace?.id !== wsId || !o.mapped || o.hidden || o.floating);
        return monitor?.activeWorkspace?.toplevels?.values.every(t => t.lastIpcObject?.floating) ?? true;
    }

    // NOTE(fork): on a workspace with only floating windows the notch hangs below the top edge,
    // and a floating window dragged up there ends up with the notch sitting over its tab strip or
    // title. It steps out of the way while one overlaps the spot it hangs in. The size used is the
    // last one it was shown at: hidden, the content unloads and the size drops to nothing, which
    // would otherwise bring it straight back and flicker
    property real coverW
    property real coverH
    // The bubbles' reach either side and the centring shift that went with that size
    property real coverL
    property real coverR
    property real coverShift
    // Only taken while it is fully out at its resting size: mid-animation, grown into a
    // notification, or opened out under the pointer to show the track, the size is not the spot
    // it hangs in. Hovered, the wider pill overlapped a window beside it and hid from under the
    // pointer; it settles back to its resting width (and is measured again) once the pointer leaves
    function captureCover(): void {
        if (width <= 0 || height <= 0 || inBarProg >= 0.001 || offsetScale > 0.001 || activityShown || pillHovered)
            return;
        // A bubble opened out under the pointer is no more its resting size than the pill is
        if (downloadBubble.expanded || recordingBubble.expanded || shelfBubble.expanded || timerBubble.expanded || stopwatchBubble.expanded || buildBubble.expanded)
            return;
        coverW = width;
        coverH = height;
        coverL = leftExtTarget;
        coverR = rightExtTarget;
        coverShift = Config.notch.align === PanelAlign.Start || Config.notch.align === PanelAlign.End ? 0 : (leftExtTarget - rightExtTarget) / 2;
    }

    onLeftExtTargetChanged: captureCover()
    onRightExtTargetChanged: captureCover()

    onWidthChanged: captureCover()
    onHeightChanged: captureCover()
    onOffsetScaleChanged: captureCover()

    // Where the notch hangs when it is out, from the size it was last shown at (the same rule as
    // hangX, which follows the live size and so moves while it is hidden)
    readonly property real coverLeft: (barRef?.insetLeft ?? 0) + (Config.notch.align === PanelAlign.Start ? 0 : Config.notch.align === PanelAlign.End ? parent.width - coverW : (parent.width - coverW) / 2 + (barRef ? (barRef.insetRight - barRef.insetLeft) / 2 : 0) + coverShift)

    readonly property bool coveredByFloating: {
        // Never from under the pointer: something being hovered is plainly in view
        if (root.pillHovered)
            return false;
        const mon = root.hyprMon;
        const wsId = mon?.activeWorkspace?.id;
        if (!emptyWorkspace || !mon || wsId === undefined || coverW <= 0)
            return false;
        // In the monitor's own coordinates: the panels sit inside the bar's insets
        // The bubbles either side count too: a window over one of them is over the notch
        const left = coverLeft - coverL;
        const right = coverLeft + coverW + coverR;
        const bottom = (barRef?.insetTop ?? 0) + coverH;
        return clients.some(o => {
            if (o.workspace?.id !== wsId || o.hidden || !o.mapped || !o.at || !o.size)
                return false;
            const x = o.at[0] - mon.x;
            const y = o.at[1] - mon.y;
            return x < right && x + o.size[0] > left && y < bottom && y + o.size[1] > 0;
        });
    }

    // NOTE(fork): every window's live geometry, read straight off Hyprland's request socket. The
    // toplevels' lastIpcObject is no use here: Hyprland sends no event while a window is dragged or
    // resized, nor when the drag ends, so it holds wherever a window last was at some unrelated
    // refresh. One small round trip, no process spawned; fast while anything is moving so the notch
    // gets out of the way the moment a window crosses it, relaxed while everything sits still, and
    // not at all unless the notch is out on a workspace that has windows on it
    readonly property bool notchEnabled: Config.notch.enabled
    // Not gated on anything Quickshell says about the workspace (see emptyWorkspace): the lists
    // polled here are the only reliable word on it. Slower while there is nothing on the desk to
    // cover the notch, or a tiled window fills it anyway
    readonly property bool pollClients: notchEnabled
    property var clients: []
    property bool clientsKnown
    // This screen's entry in Hyprland's monitor list: its position and active workspace
    property var hyprMon: null
    // Which of the two lists the socket is fetching: the monitors, then the windows
    property bool fetchingMonitors: true
    property string clientsSig
    property string clientsBuf

    onPollClientsChanged: if (!pollClients) {
        clients = [];
        clientsKnown = false;
        hyprMon = null;
    }

    Socket {
        id: hyprSock

        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/hypr/${Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")}/.socket.sock`
        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.clientsBuf += data;
                let list;
                // The answer can come in more than one piece; it is whole once it parses
                try {
                    list = JSON.parse(root.clientsBuf);
                } catch (e) {
                    return;
                }
                // Closed from this end once the answer is in, before Hyprland closes it, which
                // would otherwise log a warning on every poll
                hyprSock.connected = false;
                root.clientsBuf = "";
                if (!Array.isArray(list))
                    return;
                // One request per connection: the monitors first, then straight on to the windows
                if (root.fetchingMonitors) {
                    root.hyprMon = list.find(m => m.name === root.screen?.name) ?? null;
                    root.fetchingMonitors = false;
                    Qt.callLater(() => hyprSock.connected = true);
                    return;
                }
                root.fetchingMonitors = true;
                const sig = list.map(c => `${c.address}${c.at}${c.size}${c.workspace?.id}${c.hidden}${c.floating}${c.mapped}`).join();
                const moved = sig !== root.clientsSig;
                if (moved) {
                    root.clientsSig = sig;
                    root.clients = list;
                }
                root.clientsKnown = true;
                const wsId = root.hyprMon?.activeWorkspace?.id;
                const busy = list.some(c => c.workspace?.id === wsId && c.mapped && !c.hidden);
                clientPoll.interval = moved ? 40 : busy && root.emptyWorkspace ? 250 : 1000;
                if (root.refreshPending) {
                    root.refreshPending = false;
                    Qt.callLater(() => root.refreshNow());
                }
            }
        }
        onConnectedChanged: {
            if (!connected)
                return;
            root.clientsBuf = "";
            write(root.fetchingMonitors ? "j/monitors" : "j/clients");
            flush();
        }
    }

    // NOTE(fork): checked again the moment anything that changes the answer happens, rather than
    // waiting for the next poll: switching workspace, a window opening, closing, moving to another
    // workspace or floating. The poll is slow (a second) while there is nothing on the desk to cover
    // the notch, which left it that long to come out on an empty workspace or to get out of the
    // way on a busy one. Only the event's name is used, which Hyprland still sends right on 0.57
    property bool refreshPending

    function refreshNow(): void {
        if (!root.pollClients)
            return;
        if (hyprSock.connected) {
            // Mid-request: go again as soon as this one is in, so it reads the new state
            root.refreshPending = true;
            return;
        }
        root.fetchingMonitors = true;
        hyprSock.connected = true;
        clientPoll.restart();
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (["workspace", "workspacev2", "focusedmon", "focusedmonv2", "openwindow", "closewindow", "movewindow", "movewindowv2", "changefloatingmode", "activespecial", "activespecialv2", "fullscreen"].includes(n))
                root.refreshNow();
        }

        target: Hyprland
    }

    Timer {
        id: clientPoll

        running: root.pollClients
        interval: 250
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!hyprSock.connected)
                hyprSock.connected = true;
        }
    }

    // The bar's own active-window title sits in the same top-centre spot the notch does, so
    // having both up at once on a workspace with windows would just overlap - this only ever
    // suppresses showWithWindows, never touches the saved setting itself, so it comes back as
    // soon as the bar entry is turned off again
    readonly property bool barActiveWindowShown: Config.bar.entries.values.some(e => e.id === "activeWindow" && e.enabled)

    // Up for as long as the workspace is empty, as long as there is something to show
    // Whether the notch is meant to be up on this workspace at all: empty ones and ones with windows have their own switch.
    // On a side bar it no longer morphs into the bar with windows open (it just hangs below the top edge like the empty-
    // workspace state), so standing there persistently would be a permanent floating pill rather than something that
    // read as tucked away - a side bar only gets the brief track-change pill there instead (see trackActive)
    readonly property bool wanted: emptyWorkspace ? Config.notch.showOnEmptyWorkspace : (!(root.barRef?.vertical ?? false) && Config.notch.showWithWindows && !root.barActiveWindowShown)
    // Whether the standing notch has music to show
    readonly property bool musicShown: Config.notch.showMusic && root.hasRecent
    // NOTE(fork): a countdown stands beside the clock for as long as it has something left to
    // count, or has rung and not been dismissed (see services/CountdownTimer.qml)
    readonly property bool timerShown: Config.notch.showTimer && CountdownTimer.active
    // NOTE(fork): and a stopwatch stands beside it, on the same switch - they are the same panel's
    // two clocks, and nobody wants one of them in the notch and not the other
    readonly property bool stopwatchShown: Config.notch.showTimer && Stopwatch.active
    // NOTE(fork): a browser or Steam download in flight (see services/downloads.cpp). Unlike the
    // clock and the timer this does not wait for the notch to be wanted on the workspace: a
    // download is a thing happening now with an end to it, and on a side bar (or with the standing
    // notch turned off for workspaces that have windows) there would otherwise be nowhere it could
    // ever appear. It brings the notch down on its own for as long as it runs, like an activity.
    readonly property bool downloadsShown: Config.notch.showDownloads && Downloads.busy && emptyWorkspace
    // NOTE(fork): a screen recording in progress, on the same terms as a download: it brings the
    // notch down on its own while it runs, and the bar shows it instead whenever the notch cannot
    readonly property bool recordingShown: Config.notch.showRecording && Recorder.running && emptyWorkspace
    readonly property bool persistent: wanted && (Config.notch.showClock || musicShown || timerShown || stopwatchShown)
    // Whether the notch is standing in for the clock, so the bar can drop its own (not while a
    // floating window has pushed it out of the way - the bar takes these back then)
    readonly property bool showsClock: Config.notch.enabled && wanted && Config.notch.showClock && !coveredByFloating
    // NOTE(fork): and the same for the countdown, so the ring is in one place rather than two
    readonly property bool showsTimer: Config.notch.enabled && wanted && Config.notch.showTimer && !coveredByFloating
    // NOTE(fork): and the same for the download ring, so the bar has it whenever the notch does not
    readonly property bool showsDownloads: Config.notch.enabled && root.downloadsShown && !coveredByFloating
    // NOTE(fork): and the same for the recording dot
    readonly property bool showsRecording: Config.notch.enabled && root.recordingShown && !coveredByFloating

    // The brief pill after a track change,
    readonly property bool trackActive: root.playing && shown

    // NOTE(fork): a Dynamic Island activity - a lock key, a notification - takes the notch over
    // for a moment, and brings it down wherever it is rather than only where the standing notch is
    // wanted, so something whose only showing is the island is not lost on a workspace the
    // standing notch is turned off for. See services/NotchIsland.qml.
    readonly property bool activityShown: Config.notch.enabled && NotchIsland.hasActivity

    // The authentication prompt is a panel of its own, drawn where the notch would be (it has to
    // hold the keyboard, which the drawers window cannot), so the notch steps out of its way
    readonly property bool shouldBeActive: Config.notch.enabled && (persistent || trackActive || activityShown || downloadsShown || recordingShown || shelfShown || buildShown) && !screenState.dashboard && !screenState.launcher && !NotchIsland.authActive && (!coveredByFloating || activityShown || shelfCalled || buildCalled)
    property real offsetScale: shouldBeActive ? 0 : 1

    // NOTE(fork): an activity pulls the notch back out of the bar band (see inBarProg below) for as
    // long as it is up: a notification is taller and wider than the band, and the island standing
    // out is the point of it. Eased on its own so arriving mid-morph still reads as one move.
    property real activityPop: activityShown || shelfCalled || buildCalled ? 1 : 0

    // NOTE(fork): handles on the side bubbles declared further down, for the window that draws
    // their surfaces and marks out where the pointer can reach them
    readonly property alias downloadBubble: downloadBubble
    readonly property alias recordingBubble: recordingBubble
    readonly property alias timerBubble: timerBubble
    readonly property alias stopwatchBubble: stopwatchBubble
    readonly property alias shelfBubble: shelfBubble
    readonly property alias buildBubble: buildBubble

    // Whether the pill is carrying a mark for a bubble that has been put away. One of the two
    // reasons the pill takes the pointer at all (see takesPointer below and
    // modules/drawers/Regions.qml): with nothing to press on it there is no reason for it to be in
    // the way of whatever is under the top of the screen.
    readonly property bool hasMarks: (timerShown && NotchIsland.timerTucked) || (stopwatchShown && NotchIsland.stopwatchTucked) || (downloadsShown && NotchIsland.downloadsTucked) || (recordingShown && NotchIsland.recordingTucked)

    // NOTE(fork): the compact pill names the track while the pointer is over it, so it has to be
    // able to see the pointer then as well - but only while there is a name to bring out, so with
    // the compact look off (or nothing playing) it stays out of the way of what is under it
    readonly property bool takesPointer: root.hasMarks || (Config.notch.compact && (root.musicShown || root.trackActive))

    // The pointer over the pill, which the pill names the track by. Watched here rather than in the
    // pill so that the width below can be left alone while it happens: the name coming out is what
    // grows the pill then, and easing the width on top of that had the text out ahead of it
    readonly property bool pillHovered: pillHover.hovered

    // Whether the pill's visualiser is allowed to run: the brief pill after a track change always, the standing
    // one (clock plus music, kept up as long as there is something playing) only on mains power, so a track playing
    // in the background on battery doesn't keep an analyser and a redraw loop going for nobody's benefit
    // (unless Power & battery says to keep it going there too)
    readonly property bool visualiserLive: trackActive || !PowerSaving.onBattery || GlobalConfig.general.battery.powerManagement.notchVisualiserOnBattery

    // With windows open the notch sits inside the bar (where the active window's title used to be) instead of
    // hanging below the top edge, as a flat pill - on a side bar it would have to rotate to read along it, which
    // felt like it was snapping into place, so it just stays hanging below the top edge there instead
    readonly property var barRef: ShellState.componentsFor(screen)?.bar
    // 1 once the workspace is empty, 0 with windows: one animated value owned by the drawers window, shared with the
    // bar's cut-away so the notch, the bar and the content all move on the same curve

    property real morph: 1

    readonly property real inBarProg: barRef && !barRef.vertical ? (1 - morph) * (1 - activityPop) : 0

    readonly property bool morphing: inBarProg > 0.001 && inBarProg < 0.999

    readonly property bool onVerticalBar: !!barRef && barRef.vertical

    // Where it rests inside the bar band, centred across the band's thickness (horizontal bars)
    readonly property real barY: !barRef ? 0 : barRef.onBottom ? parent.height + (barRef.insetBottom - height) / 2 : -(barRef.insetTop + height) / 2

    // Where it hangs (or rests, in the bar) in the panel area's coordinates. Centred means centred
    // on the screen, not on the area: the panels are inset by the bar (modules/drawers/Panels.qml),
    // so with a bar down one side the middle of what is left sits half the bar's width off the
    // middle of the screen, and the notch hung there. Start and End still go to the edges of the
    // area they are in
    readonly property real hangX: Config.notch.align === PanelAlign.Start ? 0 : Config.notch.align === PanelAlign.End ? parent.width - width : (parent.width - width) / 2 + (barRef ? (barRef.insetRight - barRef.insetLeft) / 2 : 0) + groupShift

    // NOTE(fork): how far the side bubbles reach out either side of the pill, once they are in
    readonly property real leftExtTarget: (downloadBubble.shown ? downloadBubble.width + downloadBubble.gap : 0) + (recordingBubble.shown ? recordingBubble.width + recordingBubble.gap : 0) + (shelfBubble.shown ? shelfBubble.width + shelfBubble.gap : 0)
    readonly property real rightExtTarget: (timerBubble.shown ? timerBubble.width + timerBubble.gap : 0) + (stopwatchBubble.shown ? stopwatchBubble.width + stopwatchBubble.gap : 0) + (buildBubble.shown ? buildBubble.width + buildBubble.gap : 0)
    // Centred, it is the whole row - bubbles and pill together - that sits in the middle, not the
    // pill with the bubbles hung off one side of it: a recording on its own put everything left of
    // centre, and further still once the bubble opened out under the pointer. Eased as bubbles
    // come, go and open, but not while the notch is hidden or on its way in, so it arrives already
    // in its place rather than sliding sideways as it lands
    property real groupShift: Config.notch.align === PanelAlign.Start || Config.notch.align === PanelAlign.End ? 0 : (leftExtTarget - rightExtTarget) / 2

    Behavior on groupShift {
        enabled: root.offsetScale < 0.001

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    readonly property real hangY: (-height - 5) * offsetScale
    // Centre of the bar band on a vertical bar: across its thickness, and halfway along the screen

    readonly property real barCx: !barRef ? 0 : barRef.onLeft ? -barRef.insetLeft / 2 : parent.width + barRef.insetRight / 2

    readonly property real barCy: !barRef ? 0 : (parent.height + barRef.insetBottom - barRef.insetTop) / 2

    // The background blob's own y: on a vertical bar it retreats up out of sight instead of following the (rotated)
    // content into the band
    readonly property real bgY: onVerticalBar ? (-height - 5) * (1 - (1 - offsetScale) * (1 - inBarProg)) : y

    onWidthChanged: {
        if (width > 0 && inBarProg < 0.001)
            coverW = width;
    }
    onHeightChanged: {
        if (height > 0 && inBarProg < 0.001)
            coverH = height;
    }

    visible: offsetScale < 1
    // Plain bindings rather than anchors, so the position can change live

    x: onVerticalBar ? (hangX + width / 2) * (1 - inBarProg) + barCx * inBarProg - width / 2 : hangX

    y: onVerticalBar ? (hangY + height / 2) * (1 - inBarProg) + barCy * inBarProg - height / 2 : hangY * (1 - inBarProg) + barY * inBarProg
    // The turn happens half way, while the content is faded out - eased rather than snapped
    // outright, so it still reads as one continuous move if the fade and the switch aren't
    // perfectly in step

    rotation: onVerticalBar && inBarProg > 0.5 ? (barRef.onLeft ? -90 : 90) : 0

    implicitWidth: content.implicitWidth

    implicitHeight: content.implicitHeight

    opacity: 1 - offsetScale

    // Hyprland sends nothing while a floating window is dragged or resized, so its position is
    // only known again on the next window event - polled lightly while it could matter
    Timer {
        running: Config.notch.enabled && root.emptyWorkspace && (root.monitor?.activeWorkspace?.toplevels?.values.length ?? 0) > 0
        interval: 1000
        repeat: true
        onTriggered: Hyprland.refreshToplevels()
    }

    // Services are reference counted, so cava - and the PipeWire capture it reads - stops the
    // moment the pill's own ref (in Pill.qml) goes away. Started cold it has to settle its
    // autosensitivity first, which holds the bars at nothing for a good second before they climb
    // to a visible height, and that is most of the pill's brief time on screen. Holding a ref for
    // as long as something is playing keeps it warmed up, so a track change shows a visualiser
    // that is already up to level instead of a blank pill that fills in late.
    //
    // The analyser is the most expensive thing the notch does (it runs a transform about 85 times a second for
    // as long as it is held), so it is only held this way on mains power. On battery the pill's own placeholder
    // pattern covers the first moments, and the analyser starts when a pill with a visualiser actually appears.
    ServiceRef {
        service: Config.notch.enabled && root.playing && (!PowerSaving.onBattery || GlobalConfig.general.battery.powerManagement.notchVisualiserOnBattery) && !PowerSaving.pauseVisualisers && PowerSaving.animations ? Audio.cava : null
    }

    Behavior on rotation {
        Anim {}
    }

    Behavior on offsetScale {
        // Gets out of a window's way quickly rather than at its usual leisurely pace
        Anim {
            type: root.coveredByFloating ? Anim.FastSpatial : Anim.DefaultSpatial
        }
    }

    Behavior on activityPop {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    // Fluidly resize (rather than snap) when the track title's length changes
    // the pill's natural width, matching modules/bar/popouts/Wrapper.qml
    // (not while moving in or out of the bar: the size changes there while the content is faded out, and easing it
    // on a different curve than the move is what makes the morph look uneven)
    Behavior on implicitWidth {
        // Not while the name is coming out of the compact pill, or going back into it: that is
        // already an animation of the content's own width, and easing the width on top of it left
        // the text hanging off the edge of the background on the way out, and on the way back in a
        // gap beside the name - the background is still catching up while the name has gone. The
        // reveal is what sizes the pill for the whole of it, not just while the pointer is over it
        // NOTE(fork): nor while it is hidden or on its way in: the content reloads as it comes back,
        // and the width growing back while it slid in carried it sideways as it landed
        enabled: !root.morphing && root.offsetScale < 0.001 && !(Config.notch.compact && (root.pillHovered || (content.item?.trackProg ?? 0) > 0))

        Anim {}
    }

    // Kept off the bubbles, which stand outside the notch's own rect
    HoverHandler {
        id: pillHover
    }

    Behavior on implicitHeight {
        enabled: !root.morphing

        Anim {}
    }

    Connections {
        // Watches the spectrum itself rather than a peak property's change signal: a passage that
        // holds the loudest bar steady for a while still has to be able to warm this up. Stops
        // costing anything at all once it has, since there is nothing left to wait for.
        function onValuesChanged(): void {
            if (root.cavaWarm)
                return;

            const values = Audio.cava.values;
            for (let i = 0; i < values.length; i++) {
                if (values[i] >= 0.4) {
                    root.cavaWarm = true;
                    return;
                }
            }
        }

        // Nothing to watch for once warm (the call per update is what it costs)
        enabled: !root.cavaWarm

        target: Audio.cava
    }

    Connections {
        function onTrackChanged(): void {
            root.shown = true;
            showTimer.restart();
        }

        target: Players
    }

    Timer {
        id: showTimer

        interval: root.Config.notch.showDuration
        onTriggered: root.shown = false
    }

    Connections {
        function onIsPlayingChanged(): void {
            if (!Players.active?.isPlaying)
                root.shown = false;
        }

        target: Players.active
    }

    // The in-shell player has no MPRIS trackChanged to lean on, so its own track changes and
    // playback are what bring the pill up and take it back down
    Connections {
        function onCurrentFileChanged(): void {
            if (!root.local)
                return;

            root.shown = true;
            showTimer.restart();
        }

        function onPlayingChanged(): void {
            if (root.local && !Music.playing)
                root.shown = false;
        }

        target: Music
    }

    // NOTE(fork): the countdown and the downloads stand beside the pill as detached circles (see
    // Bubble.qml), downloads on the left and the timer on the right. They only exist while the
    // notch itself is down: Wrapper's own opacity and visibility carry them in and out.
    //
    // Their surfaces are drawn by the shared blob group with every other panel's (see
    // modules/drawers/ContentWindow.qml), so they deform on the same springs the notch does; these
    // only carry the content. The bar band has no room beside the notch for them, so they are only
    // up while it hangs below the top edge - but that now includes a side bar, where the notch
    // hangs there permanently and the timer used to have nowhere at all to show.
    //
    // Hovering one opens it out into a pill with the detail behind the ring, and the close button
    // that uncovers puts it away for as long as the thing it was showing lasts - the pill then
    // carries a small mark instead, which brings it back (see NotchIsland and Pill.qml).

    Bubble {
        id: downloadBubble

        shown: root.downloadsShown && root.shouldBeActive && root.inBarProg < 0.001 && !NotchIsland.downloadsTucked
        size: root.height
        detailWidth: downloadSegment.detailWidth
        // It stands to the notch's left, so it opens that way and its circle stays where it was
        mirrored: true
        x: -width - downloadBubble.gap
        y: 0

        DownloadSegment {
            id: downloadSegment

            anchors.fill: parent

            expandProg: downloadBubble.expandProg
            mirrored: downloadBubble.mirrored
            onDismissed: NotchIsland.downloadsTucked = true
        }
    }

    Bubble {
        id: recordingBubble

        shown: root.recordingShown && root.shouldBeActive && root.inBarProg < 0.001 && !NotchIsland.recordingTucked
        size: root.height
        detailWidth: recordingSegment.detailWidth
        // Beyond the download's bubble when there is one, and in its place when there is not - the
        // left-hand mirror of how the stopwatch sits past the countdown
        mirrored: true
        x: (downloadBubble.visible ? downloadBubble.x : 0) - width - recordingBubble.gap
        y: 0

        RecordingSegment {
            id: recordingSegment

            anchors.fill: parent

            expandProg: recordingBubble.expandProg
            mirrored: recordingBubble.mirrored
            onDismissed: NotchIsland.recordingTucked = true
            // Pressing the dot opens the utilities panel, where the recorder's own card is
            onActivated: root.screenState.utilities = true
        }
    }

    // NOTE(fork): the drop shelf, furthest out on the left past the download and the recording. Held
    // open while a file is on its way in or the shelf has been asked up, so there is room to drop
    // onto and to drag back out of without having to hover it open first
    Bubble {
        id: shelfBubble

        shown: root.shelfShown && root.shouldBeActive && root.inBarProg < 0.001
        forceExpanded: root.shelfCalled
        size: root.height
        detailWidth: shelfSegment.detailWidth
        mirrored: true
        x: (recordingBubble.visible ? recordingBubble.x : downloadBubble.visible ? downloadBubble.x : 0) - width - shelfBubble.gap
        y: 0

        onHoveredChanged: Shelf.hoverRefs += shelfBubble.hovered ? 1 : -1

        ShelfSegment {
            id: shelfSegment

            anchors.fill: parent

            expandProg: shelfBubble.expandProg
            mirrored: shelfBubble.mirrored
            dropping: root.shelfDropping
            onDropped: urls => {
                Shelf.add(urls);
                root.fileDragNear = false;
            }
        }
    }

    Bubble {
        id: timerBubble

        shown: root.timerShown && root.wanted && root.shouldBeActive && root.inBarProg < 0.001 && !NotchIsland.timerTucked
        size: root.height
        detailWidth: timerSegment.detailWidth
        x: root.width + timerBubble.gap
        y: 0

        TimerSegment {
            id: timerSegment

            anchors.fill: parent

            expandProg: timerBubble.expandProg
            mirrored: timerBubble.mirrored
            onDismissed: NotchIsland.timerTucked = true
            // Pressing the ring opens the panel the countdown is set in, the same place the
            // utilities panel's timer button goes
            onActivated: {
                root.screenState.timerPane = true;
                root.screenState.sidebar = true;
            }
        }
    }

    Bubble {
        id: stopwatchBubble

        shown: root.stopwatchShown && root.wanted && root.shouldBeActive && root.inBarProg < 0.001 && !NotchIsland.stopwatchTucked
        size: root.height
        detailWidth: stopwatchSegment.detailWidth
        // Beyond the countdown's bubble when there is one, and in its place when there is not. The
        // countdown's width is its own animated value, so this slides over as that one comes, goes
        // and opens out on hover rather than jumping past it
        x: timerBubble.x + (timerBubble.visible ? timerBubble.width + stopwatchBubble.gap : 0)
        y: 0

        StopwatchSegment {
            id: stopwatchSegment

            anchors.fill: parent

            expandProg: stopwatchBubble.expandProg
            mirrored: stopwatchBubble.mirrored
            onDismissed: NotchIsland.stopwatchTucked = true
            onActivated: {
                root.screenState.timerPane = true;
                root.screenState.sidebar = true;
            }
        }
    }

    // NOTE(fork): the website's build, past the stopwatch (or in its place) on the right
    Bubble {
        id: buildBubble

        shown: root.buildShown && root.shouldBeActive && root.inBarProg < 0.001
        forceExpanded: root.buildCalled
        size: root.height
        detailWidth: buildSegment.detailWidth
        x: stopwatchBubble.x + (stopwatchBubble.visible ? stopwatchBubble.width + buildBubble.gap : 0)
        y: 0

        BuildSegment {
            id: buildSegment

            anchors.fill: parent

            expandProg: buildBubble.expandProg
            mirrored: buildBubble.mirrored
            onDismissed: Builds.dismiss()
            onActivated: Builds.open(null)
        }
    }

    Loader {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top

        // Fades out and back in across the move into (or out of) the bar, where the layout switches size
        opacity: Math.abs(2 * root.inBarProg - 1)

        active: root.shouldBeActive || root.visible

        sourceComponent: Pill {
            local: root.local
            cavaWarm: root.cavaWarm
            allowLive: root.visualiserLive
            playing: root.playing
            trackChanged: root.trackActive
            showMedia: root.hasRecent && (root.trackActive || (root.persistent && Config.notch.showMusic))
            showClock: (root.persistent || root.downloadsShown || root.recordingShown || root.shelfShown || root.buildShown) && Config.notch.showClock
            activity: root.activityShown ? NotchIsland.activity : ""
            compact: root.inBarProg > 0.5
            hovered: root.pillHovered
            timerTucked: root.timerShown && NotchIsland.timerTucked
            stopwatchTucked: root.stopwatchShown && NotchIsland.stopwatchTucked
            downloadsTucked: root.downloadsShown && NotchIsland.downloadsTucked
            recordingTucked: root.recordingShown && NotchIsland.recordingTucked
        }
    }
}
