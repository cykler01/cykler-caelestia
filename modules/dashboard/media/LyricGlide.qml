pragma ComponentBehavior: Bound

import QtQuick
import qs.services

// NOTE(fork): moves a list of lyrics on to the line being sung in a soft, staggered wave, the way
// Apple Music and Spicy Lyrics do, instead of sliding the whole list as one block.
//
// The view itself jumps straight to the new line; each line is then drawn back where it was and
// eases into its new place on its own, a little after the one above it, with the spring's slight
// overshoot. So the lines move like a column of beads rather than a sheet: the line just sung
// leads, the new one follows, and the rest trail in behind.
//
// The view has to leave following the current line to this (highlightRangeMode NoHighlightRange),
// and each delegate needs `index` and a `glide(delta, delay)` function (see LyricLine.qml).
QtObject {
    id: root

    required property ListView view
    // How long each line waits after the one above it, in milliseconds.
    // NOTE(fork): 0, so the lines move as one. At 45 the gap above the new line opened up by half a
    // line and sprang shut every time (seen frame by frame in a 120 fps recording), which read as the
    // lyrics jumping, and by a different amount each line
    property int stagger: 0

    function follow(): void {
        const v = root.view;
        const cur = v.currentIndex;
        if (cur < 0 || v.count === 0)
            return;

        const before = v.contentY;
        v.positionViewAtIndex(cur, ListView.Center);
        const delta = v.contentY - before;
        // Nothing moved, or a jump too far to show as movement (a seek): just be there
        if (Math.abs(delta) < 0.5 || !PowerSaving.animations || Math.abs(delta) > v.height)
            return;

        const kids = v.contentItem.children;
        for (let i = 0; i < kids.length; i++) {
            const k = kids[i];
            if (typeof k.glide !== "function" || typeof k.index !== "number")
                continue;
            // The line just sung goes first, then the new one, then those below it; going back
            // up the song, the wave runs the other way
            const order = delta > 0 ? k.index - cur + 1 : cur - k.index + 1;
            k.glide(delta, Math.max(0, Math.min(8, order)) * root.stagger);
        }
    }

    readonly property Connections conn: Connections {
        function onCurrentIndexChanged(): void {
            root.follow();
        }

        target: root.view
    }
}
