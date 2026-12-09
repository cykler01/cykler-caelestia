pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): a detached round island standing beside the notch pill, the way a live activity
// does on a phone's island: the pill keeps the clock and the music, and anything with an end to it
// (a countdown, a download) gets a circle of its own at either side.
//
// Its surface is not drawn here: the notch's own shape stretches sideways to sit under it (see
// notchBg in modules/drawers/ContentWindow.qml), so the row is one even shape with the notch's
// colour, shadow and spring deform. This is only the content, and the `prog` below is what that
// stretch follows as well, so the shape and what is in it grow out of nothing together.
//
// Hovering opens it out into a pill carrying the detail a circle has no room for - what is
// downloading and how fast, when the countdown is due to ring. It opens away from the notch, so
// the circle itself stays where it was and the detail appears beside it. The two delays are the
// notch's own (hoverExpandDelay, collapseDelay): a pointer crossing the bubble on its way
// somewhere else does not set it going, and one that slips off it for an instant does not shut it.
Item {
    id: root

    property bool shown
    property real prog: shown ? 1 : 0

    // The circle's diameter, which is also the bubble's height and its closed width
    property real size
    // How much room the detail needs once it is open, from whatever is drawn inside
    property real detailWidth
    // The bubble on the notch's left opens leftwards, so its circle does not slide across
    property bool mirrored

    // How far its content stands off whatever it is beside. It is only the content: the surface
    // under it is the notch's own, stretched (see notchBg in modules/drawers/ContentWindow.qml),
    // so this is set for how the ring and the clock sit next to each other
    readonly property real gap: Tokens.spacing.small

    property bool expanded
    // NOTE(fork): held open from outside regardless of the pointer (the shelf while a file is
    // dragged towards it, or while it has been asked up)
    property bool forceExpanded
    property real expandProg: expanded || forceExpanded ? 1 : 0
    readonly property alias hovered: hoverHandler.hovered

    default property alias content: holder.data

    implicitWidth: root.size + (root.detailWidth + root.gap) * root.expandProg
    implicitHeight: root.size

    width: implicitWidth
    height: implicitHeight

    visible: prog > 0.001
    opacity: prog

    // Nothing to open while it is still on its way in or out
    onShownChanged: {
        if (!root.shown) {
            expandTimer.stop();
            collapseTimer.stop();
            root.expanded = false;
        }
    }

    Behavior on prog {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on expandProg {
        Anim {
            type: Anim.DefaultSpatial
        }
    }

    HoverHandler {
        id: hoverHandler

        onHoveredChanged: {
            if (hoverHandler.hovered && root.shown) {
                collapseTimer.stop();
                expandTimer.restart();
            } else {
                expandTimer.stop();
                collapseTimer.restart();
            }
        }
    }

    Timer {
        id: expandTimer

        interval: root.Config.notch.hoverExpandDelay
        onTriggered: root.expanded = true
    }

    Timer {
        id: collapseTimer

        interval: root.Config.notch.collapseDelay
        onTriggered: root.expanded = false
    }

    Item {
        id: holder

        anchors.fill: parent

        // Grows from the middle with the blob behind it rather than sliding in. Only while it is
        // coming in or out: a bubble opening on hover changes size, and scaling that as well would
        // have the content swim about inside it
        scale: 0.4 + 0.6 * root.prog
    }
}
