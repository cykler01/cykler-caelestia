pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Services

// A clock for the lyrics, ticking between the player's own readings.
//
// MPRIS positions only move when the shell asks for one, and the views ask about twice a second:
// enough to move a whole line along, far too little to sweep a word, which would then jump in half
// second steps. So a reading is treated as an anchor and the time between readings is counted here,
// against the system clock.
//
// The rule for a new reading is the part that matters. A reading is a lower bound: the track was at
// least there when it was taken, and is further on by the time it arrives. So one ahead of this
// clock is news and is taken at once, while one behind it is simply an older sample and is ignored;
// the clock then converges on the quickest reading rather than on the mean staleness of all of
// them, which would hold it permanently behind by the round trip. Only a reading a long way behind
// is believed, because that is a seek rather than latency.
//
// NOTE(fork): that rule assumed the readings were real ones, and they aren't. Quickshell only reads
// an MPRIS player's position when it plays, pauses or seeks, and counts from there itself, starting
// the moment the player says it is playing - before its audio has actually started again. So each
// pause and play left the clock a little ahead of the song, a reading behind it was dismissed as
// stale, and after a few the lyrics ran visibly early. For an MPRIS player the clock now asks the
// player itself where it is (Lyrics.readPosition) every couple of seconds and shortly after every
// play or pause, and goes by that in either direction; Quickshell's count only moves it for a jump
// big enough to be a seek.
QtObject {
    id: root

    required property MediaSource source

    property real anchorPos: 0
    property real anchorAt: 0
    property real position: 0
    // The last value read, so the same number arriving twice can be told from a fresh one.
    property real lastReading: -1
    // NOTE(fork): a line-timed lyric used to stop the clock here, on the idea that it only changes
    // at the readings themselves. It doesn't: a line starts at its own time, not at the next reading,
    // so with the clock standing still between readings every line came in up to half a second late
    // (and up to two between the player's own readings). It counts for every song now, just less
    // often when there are no words to sweep
    property bool wordTimed: true

    readonly property bool running: root.source.available && root.source.isPlaying

    // The player's own D-Bus name, when there is one to ask; the in-shell player has none
    readonly property string busName: root.source.local ? "" : (root.source.mpris?.dbusName ?? "")
    property real askedAt: 0

    function ask(): void {
        if (root.busName === "")
            return;
        root.askedAt = Date.now();
        Lyrics.readPosition(root.busName);
    }

    readonly property Timer truth: Timer {
        running: root.source.available && root.source.isPlaying && root.busName !== ""
        repeat: true
        interval: 2000
        triggeredOnStart: true
        onTriggered: root.ask()
    }

    // Once the player has settled after a play or pause
    readonly property Timer settle: Timer {
        interval: 450
        onTriggered: root.ask()
    }

    readonly property Connections truthConn: Connections {
        function onPositionRead(busName: string, seconds: real): void {
            if (busName !== root.busName)
                return;
            // It was true half the round trip ago
            const truth = seconds + (root.source.isPlaying ? (Date.now() - root.askedAt) / 2000 : 0);
            if (Math.abs(truth - root.position) > 0.05)
                root.anchor(truth);
        }

        target: Lyrics
    }

    // Named rather than a bare child: a QtObject has no default property for one to go in
    readonly property Timer tick: Timer {
        running: root.running
        repeat: true
        interval: root.wordTimed ? 33 : 50
        onTriggered: root.position = root.anchorPos + (Date.now() - root.anchorAt) / 1000
    }

    readonly property Connections conn: Connections {
        function onPositionChanged(): void {
            root.resync(false);
        }

        function onIsPlayingChanged(): void {
            root.resync(true);
            root.settle.restart();
        }

        // A new track starts again from zero, which reads as a seek backwards
        function onTitleChanged(): void {
            root.resync(true);
        }

        target: root.source
    }

    function anchor(seconds) {
        root.anchorPos = seconds;
        root.anchorAt = Date.now();
        root.position = seconds;
    }

    function resync(hard) {
        const reading = root.source.position;
        if (!(reading >= 0))
            return;

        if (hard || !root.running) {
            root.lastReading = reading;
            root.anchor(reading);
            return;
        }

        if (Math.abs(reading - root.lastReading) < 0.001)
            return;
        root.lastReading = reading;

        const drift = reading - root.position;
        // With the player's own position to go by, only a seek
        if (root.busName !== "") {
            if (Math.abs(drift) > 1.2) {
                root.anchor(reading);
                root.settle.restart();
            }
            return;
        }
        // Ahead of us, or a long way behind (a seek): believe it.
        if (drift > 0.015 || drift < -1.2)
            root.anchor(reading);
        // Otherwise it is an older sample than the clock already has.
    }

    Component.onCompleted: root.resync(true)
}
