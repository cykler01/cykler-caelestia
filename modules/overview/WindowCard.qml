pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

// One window inside a workspace tile: a capture of the window drawn at the position and
// size Hyprland reports for it, scaled from its monitor into the tile, with the app's
// own icon over the middle of it. Clicking it focuses the window and closes the overview.
ClippingRectangle {
    id: root

    required property var client
    required property ScreenState screenState
    // Where the monitor's usable area sits in the tile: layout coordinates are moved to the
    // origin, scaled by fit and shifted by the offsets that centre it
    required property real fit
    required property real offsetX
    required property real offsetY
    required property real originX
    required property real originY
    required property real tileWidth
    required property real tileHeight

    // Dimmed in its tile while it is being dragged out of it
    property bool ghosted
    // Another window is being dragged over this one and would trade places with it
    property bool dropHighlight
    // NOTE(fork): another window is being dragged over this one and would be put beside it on this
    // side (l/r/u/d), the way a Super-drag in Hyprland drops it; "" for none
    property string insertSide
    // Hyprland reports a window a moment before its geometry, so a card can have no size of its
    // own on its first frame - which, with every edge falling back to 0, would put it in the
    // tile's top left corner at the 2x2 px floor below and then slide it out from there.
    // Nothing is drawn until it can be put where it belongs.
    readonly property bool placed: root.fit > 0 && (root.ipc?.size?.[0] ?? 0) > 0
    // Turned on a pass after that first placement, so the placement itself is a jump rather than
    // an animation. It can only ever turn on later than the bindings it guards, whichever order
    // those happen to be evaluated in
    property bool settled

    readonly property var ipc: root.client?.lastIpcObject

    readonly property bool hovered: stateLayer.containsMouse
    // Clamped to the tile, so a fullscreen window (which also covers the bar's reserved
    // area) or one dragged partly off the monitor is trimmed rather than spilling out of it

    readonly property real edgeLeft: Math.max(0, Math.round(root.offsetX + ((root.ipc?.at?.[0] ?? 0) - root.originX) * root.fit))

    readonly property real edgeTop: Math.max(0, Math.round(root.offsetY + ((root.ipc?.at?.[1] ?? 0) - root.originY) * root.fit))

    readonly property real edgeRight: Math.min(root.tileWidth, Math.round(root.offsetX + ((root.ipc?.at?.[0] ?? 0) + (root.ipc?.size?.[0] ?? 0) - root.originX) * root.fit))

    readonly property real edgeBottom: Math.min(root.tileHeight, Math.round(root.offsetY + ((root.ipc?.at?.[1] ?? 0) + (root.ipc?.size?.[1] ?? 0) - root.originY) * root.fit))
    // Only capture while the overview is up, so nothing is recorded otherwise

    readonly property var captureSource: root.screenState.overview ? root.client?.wayland ?? null : null
    // Kept in proportion to the window it sits on, so it does not swamp a small one

    readonly property real iconSize: Math.round(Math.min(44, Math.min(root.width, root.height) * 0.22))
    // Below this a window has no room for an icon without covering the whole preview

    readonly property bool showIcon: root.iconSize >= 12
    // The icon is looked up and resolved here rather than through Icons.getAppIcon,
    // which hands the icon theme a fallback name and always ends up rendering that
    // fallback instead of the app's own icon

    readonly property string appIconName: DesktopEntries.heuristicLookup(root.ipc?.class ?? "")?.icon ?? ""

    readonly property string appIcon: root.appIconName !== "" && Quickshell.hasThemeIcon(root.appIconName) ? Quickshell.iconPath(root.appIconName) : ""

    // Pressed, so the overview can start dragging this window if the pointer then moves
    signal grabbed(real grabX, real grabY)

    x: root.edgeLeft
    y: root.edgeTop
    width: Math.max(2, root.edgeRight - root.edgeLeft)
    height: Math.max(2, root.edgeBottom - root.edgeTop)

    // Matches the preview in the bar's active window popout, rather than staying nearly square
    // inside the tile that holds it
    radius: Tokens.rounding.medium
    color: Colours.tPalette.m3surfaceContainerHighest
    // NOTE(fork): a soft outline in the scheme's own tone at rest, so a dark window still shows
    // where its edges are against the tile, and the primary colour under the pointer or a drop
    border.width: 2
    border.color: root.hovered || root.dropHighlight ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outlineVariant, 0.8)
    // The root clips the capture to its rounded corners; a plain Rectangle would only trim
    // it to the bounding box and leave the corners square
    opacity: root.ghosted ? 0.35 : 1
    scale: root.dropHighlight ? 1.06 : root.hovered && !root.ghosted ? 1.02 : 1
    visible: root.placed

    // Pops in where it belongs, on the same curve the drag ghost uses
    onPlacedChanged: {
        if (!root.placed)
            return;
        popIn.start();
        Qt.callLater(() => root.settled = true);
    }

    Component.onCompleted: recapture.restart()

    onWidthChanged: if (root.settled)
        recapture.restart()
    onHeightChanged: if (root.settled)
        recapture.restart()

    // Windows glide to their new places when the layout changes, after a swap say. Not when the
    // card is first put in place, which is an arrival rather than a move.
    Behavior on x {
        enabled: root.settled

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Behavior on y {
        enabled: root.settled

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Behavior on width {
        enabled: root.settled

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Behavior on height {
        enabled: root.settled

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Behavior on scale {
        Anim {
            type: Anim.FastSpatial
        }
    }

    Anim {
        id: popIn

        target: root
        property: "scale"
        from: 0.85
        to: 1
        type: Anim.FastSpatial
    }

    Behavior on opacity {
        Anim {
            type: Anim.FastEffects
        }
    }

    // NOTE(fork): the window's last good picture, while there is no fresh one (see Hypr.snapshots),
    // cropped to the card rather than stretched
    Image {
        anchors.fill: parent
        source: Hypr.snapshots[root.client?.address ?? ""]?.url ?? ""
        fillMode: Image.PreserveAspectCrop
        visible: !view.ready && root.captureSource !== null
        cache: false
    }

    ScreencopyView {
        id: view

        // Before a capture has actually loaded, width/height pass through wild transient
        // values while bindings settle (observed live: negative, near-zero fractions, zero) -
        // scaling against those produced an absurd, tiled-looking stretch. Only stretching
        // once there's real, sanely-sized content to stretch avoids that entirely.
        readonly property bool ready: view.hasContent && view.width > 1 && view.height > 1

        // NOTE(fork): where the picture is drawn, as [x, y, w, h] in the card. Normally the whole
        // card. A picture in the wrong proportions is instead drawn in the right ones, cropped to
        // fill the card (see `stale` and `fits` below) - so it is never shown stretched or squashed
        readonly property var rect: {
            const w = root.width;
            const h = root.height;
            const aspect = view.stale ? view.drawnAspect : !view.fits ? view.sourceAspect : 0;
            if (aspect <= 0 || h <= 0)
                return [0, 0, w, h];
            if (aspect > w / h)
                return [(w - h * aspect) / 2, 0, h * aspect, h];
            return [0, (h - w / aspect) / 2, w, w / aspect];
        }

        // NOTE(fork): a still frame is of the window as it was. After the window changes size (a
        // drop, a swap, a window joining or leaving its workspace) the old picture was stretched
        // to the new shape, and a window on a workspace out of sight may not have drawn its new
        // size yet either. A frame whose shape no longer matches the window's is drawn in its own
        // proportions and cropped to the card instead, and a new one is asked for once the size
        // has settled
        readonly property real sourceAspect: aspectOf(view.sourceSize)
        readonly property bool fits: !view.ready || root.height <= 0 || Math.abs(view.sourceAspect / (root.width / root.height) - 1) < 0.1

        // Resized since it was last on screen, so what it has to show is its old frame squashed
        // into the new size (see Hypr.drawnSizes). Drawn back at the old frame's proportions,
        // which undoes the squash, and cropped to the card
        readonly property string drawn: Hypr.drawnSizes[root.client?.address ?? ""] ?? ""
        readonly property bool stale: {
            const size = root.ipc?.size;
            return view.drawn !== "" && !!size && view.drawn !== `${size[0]},${size[1]}`;
        }
        readonly property real drawnAspect: {
            const parts = view.drawn.split(",").map(Number);
            return parts.length === 2 && parts[1] > 0 ? parts[0] / parts[1] : 0;
        }

        function aspectOf(size: size): real {
            return size.height > 0 ? size.width / size.height : 0;
        }

        onHasContentChanged: if (hasContent)
            snapshot.restart()

        captureSource: root.captureSource
        // constraintSize is a bounding box for a letterboxed fit, not a stretch target -
        // confirmed live by logging view.width/height, they come out equal to
        // min(constraintSize.width, constraintSize.height), preserving the capture's own
        // aspect ratio rather than independently matching each axis. A window's real aspect
        // ratio generally doesn't match the (possibly differently-shaped) half, third etc. of
        // a split workspace it needs to fill here, so that letterboxing is exactly the padding
        // that kept showing up. The transform below stretches the result to fill the tile.
        constraintSize.width: root.width
        constraintSize.height: root.height

        x: view.ready ? view.rect[0] : 0
        y: view.ready ? view.rect[1] : 0

        transform: Scale {
            xScale: view.ready ? view.rect[2] / view.width : 1
            yScale: view.ready ? view.rect[3] / view.height : 1
        }

        // A still frame per window: a live stream of every window on screen would
        // capture at full resolution on every frame
        live: false
        onFitsChanged: if (!fits)
            recapture.restart()
        // Back in view at its new size: a fresh frame of it as it now is
        onStaleChanged: if (!stale)
            recapture.restart()

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    // NOTE(fork): fresh frames once the window's size stops changing, or the card first appears.
    // A window that has just been moved or resized - above all one on a workspace out of sight -
    // takes a moment to draw itself at its new size, and a frame taken before then is blank or
    // half drawn. One frame at a fixed delay could still land too early, so a few are taken, further
    // apart each time, and then again every so often while the frame still does not match
    Timer {
        id: recapture

        readonly property list<int> delays: [300, 900, 2000, 4000]
        property int step

        function restart(): void {
            step = 0;
            interval = delays[0];
            start();
        }

        running: false
        onTriggered: {
            if (root.captureSource) {
                view.captureFrame();
                snapshot.restart();
            }
            if (step < delays.length - 1) {
                interval = delays[++step];
                start();
            } else if (!view.fits) {
                start();
            }
        }
    }

    // Keeps the picture just captured as the window's last good one, if it is of the window as it is
    Timer {
        id: snapshot

        interval: 250
        onTriggered: {
            const address = root.client?.address ?? "";
            if (address && view.ready && view.fits && !view.stale)
                view.grabToImage(result => Hypr.storeSnapshot(address, result));
        }
    }

    // The app's own icon over the middle of its window, so a glance at a tile says which
    // app is where. It also stands in for a window whose capture is not available.
    StyledRect {
        anchors.centerIn: parent
        visible: root.showIcon
        implicitWidth: root.iconSize + Tokens.padding.extraSmall * 2
        implicitHeight: root.iconSize + Tokens.padding.extraSmall * 2
        radius: Tokens.rounding.full
        // A tonal disc, solid enough to keep a dark logo readable over a bright window
        color: Qt.alpha(Colours.palette.m3secondaryContainer, 0.85)

        IconImage {
            anchors.centerIn: parent
            visible: root.appIcon !== ""
            asynchronous: true
            implicitSize: root.iconSize
            source: root.appIcon
        }

        // Nothing themed for this app, so fall back to its category glyph
        MaterialIcon {
            anchors.centerIn: parent
            visible: root.appIcon === ""
            text: Icons.getAppCategoryIcon(root.ipc?.class, "window")
            color: Colours.palette.m3onSecondaryContainer
            fontStyle: Tokens.font.icon.size(root.iconSize * 0.8).build()
        }
    }

    // Where the dragged window would go: the half of this one on that side, as Hyprland splits it
    StyledRect {
        visible: opacity > 0
        opacity: root.insertSide !== "" ? 1 : 0
        x: root.insertSide === "r" ? root.width / 2 : 0
        y: root.insertSide === "d" ? root.height / 2 : 0
        width: root.insertSide === "l" || root.insertSide === "r" ? root.width / 2 : root.width
        height: root.insertSide === "u" || root.insertSide === "d" ? root.height / 2 : root.height
        radius: root.radius
        color: Qt.alpha(Colours.palette.m3primary, 0.35)
        border.width: 2
        border.color: Colours.palette.m3primary

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on x {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on y {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on width {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.FastSpatial
            }
        }
    }

    StateLayer {
        id: stateLayer

        // Mapped to the card itself: the clipping rectangle puts its children inside its border, so
        // the layer's own coordinates are off from the card's by the border's width, and the
        // overview checks the press against the pointer to within a couple of pixels
        onPressed: e => {
            const at = stateLayer.mapToItem(root, e.x, e.y);
            root.grabbed(at.x, at.y);
        }
        onClicked: {
            Hypr.focusWindow(root.client?.address ?? "");
            root.screenState.overview = false;
        }
    }
}
