pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia
import qs.components
import qs.components.effects
import qs.services

MouseArea {
    id: root

    required property LazyLoader loader
    required property ShellScreen screen

    property bool onClient

    property real realBorderWidth: onClient ? (Hypr.options["general:border_size"] ?? 1) : 2
    property real realRounding: onClient ? (Hypr.options["decoration:rounding"] ?? 0) : 0

    property real ssx
    property real ssy

    property real sx: 0
    property real sy: 0
    property real ex: screen.width
    property real ey: screen.height

    property real rsx: Math.min(sx, ex)
    property real rsy: Math.min(sy, ey)
    property real sw: Math.abs(sx - ex)
    property real sh: Math.abs(sy - ey)

    property list<var> clients: {
        const mon = Hypr.monitorFor(screen);
        if (!mon)
            return [];

        const wsAddress = Hypr.specialWorkspaceFor(mon)?.address ?? mon.activeWorkspace?.address;
        if (!wsAddress)
            return [];

        return Hypr.toplevelsForWs(wsAddress).sort((a, b) => {
            // Pinned first, then fullscreen, then floating, then any other
            const ac = a?.lastIpcObject;
            const bc = b?.lastIpcObject;
            if (!ac || !bc)
                return !ac - !bc; // Missing IPC last
            return (bc.pinned - ac.pinned) || ((bc.fullscreen !== 0) - (ac.fullscreen !== 0)) || (bc.floating - ac.floating);
        });
    }

    // NOTE(fork): the whole screen until the pointer moves; from then on the window under it, or the
    // whole screen again over bare desktop. Where the pointer first showed up is only a starting
    // point: a capture taken without touching the mouse shouldn't depend on where it was left
    property bool pointerMoved
    property bool dragging
    property point firstPointer: Qt.point(-1, -1)

    function selectScreen(): void {
        onClient = false;
        sx = 0;
        sy = 0;
        ex = screen.width;
        ey = screen.height;
    }

    function checkClientRects(x: real, y: real): void {
        if (!pointerMoved)
            return;
        for (const client of clients) {
            if (!client)
                continue;

            const ipc = client.lastIpcObject;
            if (!ipc?.at || !ipc?.size)
                continue;

            let {
                at: [cx, cy],
                size: [cw, ch]
            } = ipc;
            cx -= screen.x;
            cy -= screen.y;
            if (cx <= x && cy <= y && cx + cw >= x && cy + ch >= y) {
                onClient = true;
                sx = cx;
                sy = cy;
                ex = cx + cw;
                ey = cy + ch;
                return;
            }
        }
        selectScreen();
    }

    function save(): void {
        const tmpfile = Qt.resolvedUrl(`/tmp/caelestia-picker-${Quickshell.processId}-${Date.now()}.png`);
        // NOTE(fork): a window is taken with its whole border round it. Its own size leaves the
        // border out, but the edge pixels it blends into the window still came along, so the capture
        // had a sliver of border down each side; all of it reads as intended, none of it can't be
        // promised. The border's outer edge is rounded that much further out
        const border = onClient ? realBorderWidth : 0;
        const rounding = onClient ? realRounding + border : 0;
        const ax = Math.max(0, Math.floor(rsx - border));
        const ay = Math.max(0, Math.floor(rsy - border));
        const area = Qt.rect(ax, ay, Math.min(screen.width - ax, Math.ceil(sw + border * 2)), Math.min(screen.height - ay, Math.ceil(sh + border * 2)));
        const logicalWidth = area.width;
        CUtils.saveItem(screencopy, tmpfile, area, path => {
            // NOTE(fork): a window comes out with its own rounded corners rather than the bits of
            // whatever was behind them
            if (rounding > 0) {
                cornerProcess.file = path;
                cornerProcess.command = ["sh", "-c", 'set -- "$1" "$2" "$3" $(magick identify -format "%w %h" "$1") && r=$(awk -v r="$2" -v w="$4" -v l="$3" "BEGIN { printf \\"%d\\", r * w / l + 0.5 }") && magick "$1" -define png:compression-level=1 \\( -size "$4x$5" xc:black -fill white -draw "roundrectangle 0,0,$(($4 - 1)),$(($5 - 1)),$r,$r" \\) -alpha off -compose CopyOpacity -composite "$1"', "sh", path, String(rounding), String(logicalWidth)];
                cornerProcess.running = true;
                return;
            }
            root.finishSave(path);
        });
    }

    function finishSave(path: string): void {
        // NOTE(fork): the capture always goes to the clipboard, and the preview
        // (which outlives this window) offers the editor and clears the temporary
        // file once it is no longer needed.
        Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < " + path]);
        root.loader.capture(path, root.screen);
        closeAnim.start();
    }

    onClientsChanged: checkClientRects(mouseX, mouseY)

    anchors.fill: parent
    opacity: 0
    hoverEnabled: true
    cursorShape: Qt.CrossCursor

    Component.onCompleted: {
        Hypr.extras.refreshOptions();

        // Break binding if frozen
        if (loader.freeze)
            clients = clients;

        opacity = 1;

        selectScreen();
    }

    onPressed: event => {
        dragging = false;
        ssx = event.x;
        ssy = event.y;
    }

    onReleased: {
        if (closeAnim.running)
            return;

        if (root.loader.freeze) {
            save();
        } else {
            overlay.visible = border.visible = false;
            screencopy.visible = false;
            screencopy.active = true;
        }
    }

    onPositionChanged: event => {
        const x = event.x;
        const y = event.y;

        if (pressed) {
            // A click is a capture of what is picked; only a real drag draws a box of its own
            if (!dragging && Math.abs(x - ssx) + Math.abs(y - ssy) < 6)
                return;
            dragging = true;
            onClient = false;
            sx = ssx;
            sy = ssy;
            ex = x;
            ey = y;
        } else {
            if (!pointerMoved) {
                if (firstPointer.x < 0) {
                    firstPointer = Qt.point(x, y);
                    return;
                }
                if (Math.abs(x - firstPointer.x) + Math.abs(y - firstPointer.y) < 4)
                    return;
                pointerMoved = true;
            }
            checkClientRects(x, y);
        }
    }

    focus: true
    Keys.onEscapePressed: closeAnim.start()

    SequentialAnimation {
        id: closeAnim

        PropertyAction {
            target: root.loader
            property: "closing"
            value: true
        }
        ParallelAnimation {
            Anim {
                target: root
                property: "opacity"
                to: 0
                type: Anim.StandardLarge
            }
            Anim {
                target: root
                properties: "rsx,rsy"
                to: 0
            }
            Anim {
                target: root
                property: "sw"
                to: root.screen.width
            }
            Anim {
                target: root
                property: "sh"
                to: root.screen.height
            }
        }
        PropertyAction {
            target: root.loader
            property: "activeAsync"
            value: false
        }
    }

    // Square corners if this fails (no ImageMagick): the capture still goes through
    Process {
        id: cornerProcess

        property string file

        onExited: root.finishSave(file)
    }

    Loader {
        id: screencopy

        asynchronous: true
        anchors.fill: parent

        active: root.loader.freeze

        sourceComponent: ScreencopyView {
            captureSource: root.screen

            onHasContentChanged: {
                if (hasContent && !root.loader.freeze) {
                    overlay.visible = border.visible = true;
                    root.save();
                }
            }
        }
    }

    StyledRect {
        id: overlay

        anchors.fill: parent
        color: Colours.palette.m3secondaryContainer
        opacity: 0.3

        layer.enabled: true
        layer.effect: Mask {
            maskSource: selectionWrapper
            maskInverted: true
        }
    }

    Item {
        id: selectionWrapper

        anchors.fill: parent
        layer.enabled: true
        visible: false

        Rectangle {
            id: selectionRect

            radius: root.realRounding
            x: root.rsx
            y: root.rsy
            implicitWidth: root.sw
            implicitHeight: root.sh
        }
    }

    Rectangle {
        id: border

        color: "transparent"
        radius: root.realRounding > 0 ? root.realRounding + root.realBorderWidth : 0
        border.width: root.realBorderWidth
        border.color: Colours.palette.m3primary

        x: selectionRect.x - root.realBorderWidth
        y: selectionRect.y - root.realBorderWidth
        implicitWidth: selectionRect.implicitWidth + root.realBorderWidth * 2
        implicitHeight: selectionRect.implicitHeight + root.realBorderWidth * 2

        Behavior on border.color {
            CAnim {}
        }
    }

    Behavior on opacity {
        Anim {
            type: Anim.StandardLarge
        }
    }

    Behavior on rsx {
        enabled: !root.pressed

        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on rsy {
        enabled: !root.pressed

        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on sw {
        enabled: !root.pressed

        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on sh {
        enabled: !root.pressed

        Anim {
            type: Anim.FastSpatial
        }
    }
}
