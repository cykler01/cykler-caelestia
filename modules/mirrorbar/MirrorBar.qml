pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// NOTE(fork): the strip that rides on the mirrored phone's window. scrcpy draws that window
// itself and has nothing to draw in, so this sits over it in the overlay layer and follows it:
// which phone it is and how it is attached on the left, and the few things worth doing to a
// mirror without picking the phone back up on the right.
//
// One strip per screen, for whichever session's window is on it. The window is looked up by the
// pid of the scrcpy process the session started (see services/Scrcpy.qml), so two phones mirrored
// at once each get their own, and a window called something else still matches.
Variants {
    id: root

    property bool rulesApplied

    // NOTE(fork): a mirrored phone is not a document to tile. This has to be in place before the
    // window opens: one that is tiled first and floated afterwards keeps the tile's shape, and
    // scrcpy then has to letterbox the phone into it - exactly the empty space around the screen
    // that floating is meant to avoid. A config reload drops the shell's own rules, so they go
    // back on with one, the way the overview keeps its blur.
    function ensureRules(): void {
        if (root.rulesApplied)
            return;
        root.rulesApplied = true;

        // NOTE(fork): the strip stays on the workspace of the window it rides on, and a layer
        // unmaps with an animation of its own - one that reads as the strip being taken away
        // rather than as something that was never on this workspace, so it gets none
        Hypr.extras.batchMessage([`eval hl.window_rule({ match = { class = "scrcpy" }, float = true })`, `eval hl.layer_rule({ match = { namespace = "mirror-bar" }, no_anim = true })`]);
    }

    // The scrcpy window of a session, if it is up
    function windowFor(deviceId: string): var {
        const pid = Scrcpy.sessionPid(deviceId);
        const name = KdeConnect.devices.find(d => d.id === deviceId)?.name ?? "";

        return Hypr.toplevels.values.find(t => {
            const ipc = t.lastIpcObject;
            if (!ipc?.mapped)
                return false;

            if (pid > 0 && ipc.pid === pid)
                return true;

            // A window that has only just opened may not report its pid yet
            return ipc.class === "scrcpy" && name !== "" && ipc.title === name;
        }) ?? null;
    }

    Component.onCompleted: rulesTimer.start()
    model: Screens.screens

    // NOTE(fork): Variants takes its children as the per-screen delegate, so these sit in properties
    // of their own; as plain children they were swallowed and never created
    readonly property Timer rulesTimer: Timer {
        // Not before the compositor connection has settled: a rule sent too early is dropped
        // without a word
        interval: 1500
        onTriggered: root.ensureRules()
    }

    readonly property Connections hyprConnections: Connections {
        function onConfigReloaded(): void {
            root.rulesApplied = false;
            root.ensureRules();
        }

        target: Hypr
    }

    StyledWindow {
        id: win

        required property ShellScreen modelData

        // The device mirrored on this screen, if any
        readonly property string deviceId: {
            for (const id of Object.keys(Scrcpy.sessions)) {
                const client = root.windowFor(id);
                if (client && client.monitor?.name === win.screen.name)
                    return id;
            }
            return "";
        }
        readonly property var client: win.deviceId === "" ? null : root.windowFor(win.deviceId)
        readonly property var ipc: win.client?.lastIpcObject ?? null
        readonly property var monitor: Hypr.monitorFor(win.screen)?.lastIpcObject ?? null
        readonly property var device: KdeConnect.devices.find(d => d.id === win.deviceId) ?? null
        readonly property var link: Scrcpy.links[win.deviceId] ?? null
        readonly property bool touches: Scrcpy.touches[win.deviceId] === true

        // The window's place in the layout, as Hyprland reports it
        readonly property var place: win.ipc?.at ?? []
        readonly property var extent: win.ipc?.size ?? []

        readonly property real clientX: (win.place[0] ?? 0) - (win.monitor?.x ?? 0)
        readonly property real clientY: (win.place[1] ?? 0) - (win.monitor?.y ?? 0)
        readonly property real clientW: win.extent[0] ?? 0

        // What the screen has left once the bar and anything else have taken theirs. Hyprland
        // reports that in the order top, right, bottom, left
        readonly property var reserved: win.monitor?.reserved ?? []
        readonly property real usableW: (win.monitor?.width ?? 0) - (win.reserved[1] ?? 0) - (win.reserved[3] ?? 0)
        readonly property real usableH: (win.monitor?.height ?? 0) - (win.reserved[0] ?? 0) - (win.reserved[2] ?? 0)

        // Centred over the window, sitting on its top edge when there is room above it, and just
        // inside that edge when the window is against the top of the screen
        readonly property real gap: Tokens.padding.small
        readonly property real barX: win.heldX >= 0 ? win.heldX : Math.round(Math.max(0, win.clientX + (win.clientW - win.width) / 2))
        readonly property real barY: win.heldY >= 0 ? win.heldY : Math.round(Math.max(0, win.clientY - win.height - win.gap >= 0 ? win.clientY - win.height - win.gap : win.clientY + win.gap))

        // Whether the window is on the workspace this screen is showing. A layer surface belongs to
        // a screen rather than to a workspace, so without this the strip would hang there after the
        // user switched to another workspace and the mirror had gone with it
        readonly property bool onActiveWorkspace: {
            const workspace = win.client?.workspace;
            if (!workspace || !win.monitor)
                return false;

            const special = win.monitor.specialWorkspace?.name ?? "";
            return workspace.id === win.monitor.activeWorkspace?.id || (special !== "" && workspace.name === special);
        }

        // Whether the window has been brought to the size it opens at, which is done once: one
        // sized by hand afterwards is left as it is
        property bool fitted
        // Where the strip stands while its grip drags the window, and for the moment after that in
        // which the compositor has not said where the window ended up. -1 while it is free to follow
        property real heldX: -1
        property real heldY: -1

        // NOTE(fork): turning the phone turns the video, and the window keeps the shape it was
        // given - so its sides trade places, which keeps it exactly the size it was rather than
        // making a landscape window as tall as the portrait one it replaced. A window that would
        // then run off the screen is shrunk to fit, its proportions kept.
        function resizeToPhone(): void {
            const extent = win.extent;
            const monitor = win.monitor;
            const width = extent[0] ?? 0;
            const height = extent[1] ?? 0;
            if (!win.client || width <= 0 || height <= 0 || !monitor?.width || !monitor?.height)
                return;

            const scale = Math.min(1, win.usableW / height, win.usableH / width);
            const turnedW = Math.round(height * scale);
            const turnedH = Math.round(width * scale);

            Hypr.dispatch(`hl.dsp.window.resize({ window = "address:0x${win.client.address}", x = ${turnedW}, y = ${turnedH}, relative = false })`);
            Qt.callLater(() => Hyprland.refreshToplevels());
        }

        // NOTE(fork): scrcpy sizes its window to the phone, and on a tall display that is more
        // window than there is screen above the bar - so it is brought to the share of the screen
        // it opens at as soon as it is there, keeping the phone's proportions. Only the once.
        function fitToFrame(): void {
            const extent = win.extent;
            const size = Scrcpy.sizeFor(win.deviceId);
            const width = extent[0] ?? 0;
            const height = extent[1] ?? 0;
            // The phone has to have been asked first: the window scrcpy opens on its own is not in
            // the phone's proportions, so sizing from it would keep whatever shape it landed on
            if (win.fitted || !win.client || width <= 0 || height <= 0 || !size || win.usableH <= 0)
                return;

            var targetH = Math.round(win.usableH * Scrcpy.heightFraction);
            var targetW = Math.round(targetH * size.width / size.height);
            if (targetW > win.usableW) {
                targetW = Math.round(win.usableW);
                targetH = Math.round(targetW * size.height / size.width);
            }

            win.fitted = true;
            if (Math.abs(width - targetW) <= 2 && Math.abs(height - targetH) <= 2)
                return;

            Hypr.dispatch(`hl.dsp.window.resize({ window = "address:0x${win.client.address}", x = ${targetW}, y = ${targetH}, relative = false })`);
            Qt.callLater(() => Hyprland.refreshToplevels());
        }

        // Moves the window to a place in the layout, in the layout's own coordinates
        function moveTo(x: real, y: real): void {
            if (!win.client)
                return;

            Hypr.dispatch(`hl.dsp.window.move({ window = "address:0x${win.client.address}", x = ${x}, y = ${y}, relative = false })`);
        }

        // Hands over the place a drag ended at, and keeps the strip where the window went rather
        // than at the place it was left
        function finishDrag(target: var, originX: real, originY: real): void {
            if (!target)
                return;

            win.moveTo(target[0], target[1]);
            win.heldX = Math.max(0, win.heldX + target[0] - originX);
                        win.heldY = Math.max(0, win.heldY + target[1] - originY);
            Hyprland.refreshToplevels();
        }



        // A window that the class rule did not catch (scrcpy reports its own app id on some
        // builds) is floated as soon as it is found instead, which at least keeps it out of the
        // layout from then on
        onClientChanged: {
            if (win.client && !win.client.lastIpcObject?.floating)
                Hypr.dispatch(`hl.dsp.window.float({ window = "address:0x${win.client.address}" })`);
            Qt.callLater(() => win.fitToFrame());
        }
        onDeviceIdChanged: win.fitted = false

        screen: modelData
        name: "mirror-bar"

        visible: win.deviceId !== "" && win.client !== null && Scrcpy.isRunning(win.deviceId) && win.onActiveWorkspace
        implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: row.implicitHeight + Tokens.padding.extraSmall * 2
        margins.left: win.barX
        margins.top: win.barY
        anchors.top: true
        anchors.left: true

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        surfaceFormat.opaque: false

        // A window being dragged or resized is not reported often enough for the strip to follow
        // it on its own, so ask where it is while there is one to follow
        Timer {
            running: win.deviceId !== "" && win.client !== null
            interval: 1000
            repeat: true
            onTriggered: {
                Hyprland.refreshToplevels();
                win.fitToFrame();
            }
        }

        // Gives the window's new place a moment to arrive before the strip goes back to following
        // it, so it does not flash back to where the window used to be
        Timer {
            id: holdRelease

            interval: 400
            onTriggered: {
                win.heldX = -1;
                win.heldY = -1;
            }
        }

        Connections {
            function onRotated(deviceId: string): void {
                if (deviceId === win.deviceId)
                    win.resizeToPhone();
            }

            target: Scrcpy
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainer
            border.width: GlobalConfig.border.thickness
            border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)

            RowLayout {
                id: row

                anchors.centerIn: parent
                spacing: Tokens.spacing.small

                // What the strip is holding on to the window by: dragging it moves the window. The
                // pointer's own movement is what a move dispatch is given, since a layer surface
                // cannot begin an interactive move the way a mouse bind does
                Item {
                    implicitWidth: Math.round(Tokens.padding.small * 2 + gripIcon.implicitWidth)
                    implicitHeight: Math.round(Tokens.padding.small * 2 + gripIcon.implicitHeight)

                    MaterialIcon {
                        id: gripIcon

                        anchors.centerIn: parent
                        text: "drag_indicator"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.small
                    }

                    MouseArea {
                        id: grip

                        // Where the pointer and the window were when it was taken hold of, and
                        // where the window is being taken to. The strip stands still for the length
                        // of the drag: the pointer is measured against it, so a strip that went with
                        // the window would carry the pointer's own movement along with it and the
                        // drag would cancel itself out
                        property real pressX
                        property real pressY
                        property real originX
                        property real originY
                        // Where the window is being taken to, and whether that has yet to be handed
                        // over to the compositor
                        property var target
                        property bool dirty

                        anchors.fill: parent
                        cursorShape: Qt.SizeAllCursor

                        onPressed: mouse => {
                            grip.pressX = mouse.x;
                            grip.pressY = mouse.y;
                            grip.originX = win.place[0] ?? 0;
                            grip.originY = win.place[1] ?? 0;
                            win.heldX = win.barX;
                            win.heldY = win.barY;
                        }

                        onPositionChanged: mouse => {
                            if (!grip.pressed || !win.client)
                                return;

                            grip.target = [Math.round(grip.originX + mouse.x - grip.pressX), Math.round(grip.originY + mouse.y - grip.pressY)];
                            grip.dirty = true;
                        }

                        onReleased: {
                            win.finishDrag(grip.target, grip.originX, grip.originY);
                            grip.target = null;
                            grip.dirty = false;
                            holdRelease.restart();
                        }
                        onCanceled: {
                            grip.target = null;
                            grip.dirty = false;
                            win.heldX = -1;
                            win.heldY = -1;
                            Hyprland.refreshToplevels();
                        }
                    }

                    // Every move is a round trip to the compositor and an event back out of it, and
                    // a pointer reports faster than a screen redraws, so the latest place is kept
                    // and handed over on a short timer rather than on every report
                    Timer {
                        id: dragDispatch

                        interval: 16
                        repeat: true
                        running: grip.dirty
                        onTriggered: {
                            grip.dirty = false;
                            if (grip.target)
                                win.moveTo(grip.target[0], grip.target[1]);
                        }
                    }
                }

                StyledRect {
                    implicitWidth: Math.round(Tokens.padding.medium * 2 + phoneIcon.implicitHeight)
                    implicitHeight: implicitWidth
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3primaryContainer

                    // The window the strip belongs to, brought up when the phone is pressed
                    StateLayer {
                        onClicked: {
                            if (win.client)
                                Hypr.focusWindow(win.client.address);
                        }
                    }

                    MaterialIcon {
                        id: phoneIcon

                        anchors.centerIn: parent
                        text: "smartphone"
                        color: Colours.palette.m3onPrimaryContainer
                        fontStyle: Tokens.font.icon.small
                    }
                }

                ColumnLayout {
                    spacing: 0

                    StyledText {
                        Layout.maximumWidth: 190
                        text: win.device?.name ?? ""
                        font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.maximumWidth: 190
                        text: win.link ? (win.link.wireless ? "Wi-Fi" : "USB") : ""
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                RoundAction {
                    icon: "screenshot_monitor"
                    onClicked: Scrcpy.screenshot(win.deviceId)
                }

                RoundAction {
                    icon: "touch_app"
                    active: win.touches
                    onClicked: Scrcpy.setTouches(win.deviceId, !win.touches)
                }

                RoundAction {
                    icon: "screen_rotation"
                    fill: Colours.palette.m3primaryContainer
                    ink: Colours.palette.m3onPrimaryContainer
                    onClicked: Scrcpy.rotate(win.deviceId)
                }

                RoundAction {
                    icon: "close"
                    fill: Colours.palette.m3error
                    ink: Colours.palette.m3onError
                    onClicked: Scrcpy.stop(win.deviceId)
                }
            }
        }
    }

    // One of the strip's round buttons, the colour carrying what it does: the mirror keeps its own
    // surface tones, and stopping is the one thing that reads as an error
    component RoundAction: StyledRect {
        id: action

        property alias icon: glyph.text
        property bool active
        property color fill: Colours.palette.m3secondaryContainer
        property color ink: Colours.palette.m3onSecondaryContainer

        signal clicked

        implicitWidth: Math.round(Tokens.padding.medium * 2 + glyph.implicitHeight)
        implicitHeight: implicitWidth
        radius: Tokens.rounding.full
        color: action.active ? Colours.palette.m3primary : action.fill

        StateLayer {
            onClicked: action.clicked()
        }

        MaterialIcon {
            id: glyph

            anchors.centerIn: parent
            color: action.active ? Colours.palette.m3onPrimary : action.ink
            fontStyle: Tokens.font.icon.small
        }
    }
}
