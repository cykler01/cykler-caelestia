pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Bluetooth
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus

// What is around this computer, drawn the way the dotfiles installer draws the shell (its installer/Orrery.qml):
// a small solar system on a tipped plane, this computer the star at its middle and everything in
// reach a world in orbit round it. Further out is slower, and a world passes behind the star for
// half of every turn.
//
// Wi-Fi networks sit on one of four orbits by signal strength, the strongest innermost. Bluetooth
// shows what is actually there: connected devices on the inner orbit and unpaired ones in range
// further out. Paired devices that are not connected are left off, since they are not around.
//
// The system holds still while the pointer is on a world, so it can be clicked. Clicking a
// network connects to it the way the network list does, and the connected one opens its details.
// Clicking a connected device disconnects it, and a new one starts pairing. Right-clicking a world
// opens a card with everything known about it and what can be done with it.
Item {
    id: root

    required property NexusState nState
    // "wifi" or "bluetooth"
    property string mode: "wifi"
    // The sub-page index of the network details page in the stack this map is in, or -1 where
    // there is none to open
    property int networkDetailsPage: -1
    // The same for the Bluetooth device details page
    property int deviceDetailsPage: -1

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool wifi: mode === "wifi"
    readonly property bool radioOn: wifi ? Nmcli.wifiEnabled : (adapter?.enabled ?? false)
    // NOTE(fork): in Demo the map shows Demo's made-up networks and devices instead (utils/Demo.qml)
    readonly property bool scanning: Demo.on ? Demo.scanning : wifi ? Nmcli.scanning : (adapter?.discovering ?? false)

    // How far the plane is tipped away: 1 would be face on, 0 edge on
    readonly property real tilt: 0.42
    readonly property real cx: width / 2
    readonly property real cy: height / 2 + 6
    readonly property real rOuter: Math.max(80, Math.min(width * 0.45, (height / 2 - 40) / tilt))
    readonly property real rInner: rOuter * 0.32
    readonly property int orbits: 4
    readonly property real worldSize: 34
    readonly property real skyRadius: Tokens.rounding.extraLarge

    // Turns the whole system; each orbit divides it down by its own speed. Only the orbit with a
    // world under the pointer holds still, so it can be clicked; the rest keep turning
    property real phase
    property Item hoveredWorld: null
    // The world whose detail card is open, from a right-click. Its orbit holds still while it is
    property Item pinnedWorld: null
    // The orbit being held, the phase it stopped at, and how far behind the system each orbit has
    // fallen from earlier holds, so letting go carries on from where it stopped rather than jumping
    property int heldOrbit: -1
    property real heldPhase
    property var orbitLag: [0, 0, 0, 0]
    // The world being held in place, and the offset it was held at. Its ring's even spacing is
    // turned to keep it exactly there, so worlds joining or leaving that ring glide into place round
    // it rather than shoving it out from under the pointer
    property Item anchorWorld: null
    property real anchorOffset
    // How far each ring's spacing has been turned by past holds, kept so letting go moves nothing
    property var ringShift: [0, 0, 0, 0]

    // How long something that dropped out of a scan stays on the map, so one missed scan does not
    // make it blink out and back in. It fades for the last stretch before it goes
    readonly property int graceMs: Math.max(20000, GlobalConfig.nexus.networkRescanInterval * 2)
    readonly property int fadeMs: 1200
    // Bumped once a second while anything is lingering, so the grace period runs out
    property int tick
    // key -> { node, seen }; plain caches, written from the bindings below
    property var lastSeen: ({})
    property var orbitMemo: ({})

    // { key, name, detail, icon, orbit, active, saved, secure, target, stale, gone }
    readonly property var nodes: {
        tick;
        const live = liveNodes;
        const now = Date.now();
        const seen = lastSeen;
        const out = [];
        const here = new Set();
        for (const n of live) {
            seen[n.key] = {
                node: n,
                seen: now
            };
            here.add(n.key);
            out.push(n);
        }
        for (const key of Object.keys(seen)) {
            if (here.has(key))
                continue;
            const age = now - seen[key].seen;
            if (!radioOn || age > graceMs + fadeMs || (!wifi && GlobalConfig.nexus.hideUnnamedBluetoothDevices && BluetoothDevices.isUnnamed(seen[key].node.target))) {
                delete seen[key];
                delete orbitMemo[key];
                continue;
            }
            out.push(Object.assign({}, seen[key].node, {
                stale: true,
                gone: age > graceMs,
                active: false
            }));
        }
        return out;
    }
    readonly property bool lingering: nodes.some(n => n.stale)

    readonly property var liveNodes: {
        if (!radioOn)
            return [];
        if (wifi) {
            const best = new Map();
            for (const ap of (Demo.on ? Demo.wifiNets : Nmcli.networks)) {
                if (!ap.ssid)
                    continue;
                const have = best.get(ap.ssid);
                if (!have || (ap.active && !have.active) || (!have.active && ap.strength > have.strength))
                    best.set(ap.ssid, ap);
            }
            return [...best.values()].map(ap => ({
                        key: `w:${ap.ssid}`,
                        name: ap.ssid,
                        detail: [Tr.tr("%1%").arg(ap.strength), bandOf(ap.frequency), ap.isSecure ? ap.security : Tr.tr("Open")].filter(s => s).join(" · "),
                        icon: Icons.getNetworkIcon(ap.strength),
                        orbit: orbitFor(`w:${ap.ssid}`, ap.strength),
                        active: ap.active,
                        saved: Demo.on ? Demo.savedWifi.includes(ap.ssid) : Nmcli.hasSavedProfile(ap.ssid),
                        secure: ap.isSecure,
                        target: ap
                    }));
        }
        // What is actually here: connected devices, and new ones in range. A paired device that is
        // not connected is most likely not around at all
        return (Demo.on ? Demo.btDevices : Bluetooth.devices.values).filter(d => (d.connected || !d.paired) && !(GlobalConfig.nexus.hideUnnamedBluetoothDevices && BluetoothDevices.isUnnamed(d))).map(d => ({
                    key: `b:${d.address}`,
                    name: BluetoothDevices.nameOf(d),
                    detail: d.connected ? (d.batteryAvailable ? Tr.tr("Connected · %1%").arg(Math.round(d.battery * 100)) : Tr.tr("Connected")) : Tr.tr("Not paired · click to pair"),
                    icon: Icons.getBluetoothIcon(d.icon ?? ""),
                    // New devices are shared out over the outer orbits so a busy room still fits
                    orbit: d.connected ? 0 : 1 + Math.floor(hash(d.address) * 3),
                    active: d.connected,
                    saved: d.paired,
                    secure: false,
                    target: d
                }));
    }

    // key -> node, and key -> { slot, count } on its orbit. The worlds on an orbit are spaced
    // evenly round it, in an order fixed by their names, so none sit on top of one another and a
    // rescan does not shuffle them
    readonly property var nodeByKey: {
        const out = {};
        for (const n of nodes)
            out[n.key] = n;
        return out;
    }
    readonly property var slots: {
        const byOrbit = [];
        for (let i = 0; i < orbits; i++)
            byOrbit.push([]);
        for (const n of nodes)
            byOrbit[Math.min(orbits - 1, n.orbit)].push(n.key);
        const out = {};
        for (const keys of byOrbit) {
            keys.sort((a, b) => hash(a) - hash(b));
            keys.forEach((k, i) => out[k] = {
                    slot: i,
                    count: keys.length
                });
        }
        return out;
    }

    // Signal strength to orbit, with a little stickiness so a network sitting on a boundary does
    // not hop between two orbits every scan
    function orbitFor(key: string, strength: int): int {
        const bounds = [70, 50, 30];
        const margin = 6;
        const raw = strength >= bounds[0] ? 0 : strength >= bounds[1] ? 1 : strength >= bounds[2] ? 2 : 3;
        const prev = orbitMemo[key];
        if (prev !== undefined && prev !== raw) {
            const hi = prev === 0 ? Infinity : bounds[prev - 1] + margin;
            const lo = prev === bounds.length ? -Infinity : bounds[prev] - margin;
            if (strength < hi && strength >= lo)
                return prev;
        }
        orbitMemo[key] = raw;
        return raw;
    }

    // The shortest way round from one angle to another, in -180..180
    function angleDelta(from: real, to: real): real {
        return (((to - from) % 360) + 540) % 360 - 180;
    }

    function channelOf(freq: int): int {
        if (freq === 2484)
            return 14;
        if (freq >= 2412 && freq < 2484)
            return (freq - 2407) / 5;
        if (freq >= 5955)
            return (freq - 5950) / 5;
        if (freq >= 5000)
            return (freq - 5000) / 5;
        return 0;
    }

    // What the detail card lists for a world, as label and value pairs
    function detailRows(node: var): var {
        if (!node?.target)
            return [];
        const t = node.target;
        const rows = [];
        if (wifi) {
            rows.push([Tr.tr("Signal"), Tr.tr("%1%").arg(t.strength)]);
            const band = bandOf(t.frequency);
            const ch = channelOf(t.frequency);
            if (band)
                rows.push([Tr.tr("Band"), ch > 0 ? Tr.tr("%1 · channel %2").arg(band).arg(ch) : band]);
            if (t.frequency > 0)
                rows.push([Tr.tr("Frequency"), Tr.tr("%1 MHz").arg(t.frequency)]);
            rows.push([Tr.tr("Security"), t.isSecure ? t.security : Tr.tr("Open")]);
            if (t.bssid)
                rows.push([Tr.tr("BSSID"), t.bssid]);
            rows.push([Tr.tr("Saved"), node.saved ? Tr.tr("Yes") : Tr.tr("No")]);
            return rows;
        }
        rows.push([Tr.tr("Address"), t.address]);
        if (t.deviceName && t.deviceName !== t.name)
            rows.push([Tr.tr("Device name"), t.deviceName]);
        if (t.connected && t.batteryAvailable)
            rows.push([Tr.tr("Battery"), Tr.tr("%1%").arg(Math.round(t.battery * 100))]);
        rows.push([Tr.tr("Paired"), t.paired ? Tr.tr("Yes") : Tr.tr("No")]);
        if (t.paired)
            rows.push([Tr.tr("Trusted"), t.trusted ? Tr.tr("Yes") : Tr.tr("No")]);
        return rows;
    }

    // What can be done to a world from its card: { text, primary, run }
    function detailActions(node: var): var {
        if (!node?.target || node.stale)
            return [];
        if (Demo.on)
            return demoActions(node);
        const t = node.target;
        const out = [];
        if (wifi) {
            if (node.active) {
                out.push({
                    text: Tr.tr("Disconnect"),
                    primary: true,
                    run: () => Nmcli.disconnectFromNetwork()
                });
                if (networkDetailsPage >= 0)
                    out.push({
                        text: Tr.tr("Details"),
                        run: () => {
                            nState.selectedNetworkSsid = node.name;
                            nState.networkDetailsFromSaved = false;
                            pinnedWorld = null;
                            nState.openSubPage(networkDetailsPage);
                        }
                    });
            } else {
                out.push({
                    text: Tr.tr("Connect"),
                    primary: true,
                    run: () => NetworkConnection.handleConnect(t)
                });
            }
            if (node.saved)
                out.push({
                    text: Tr.tr("Forget"),
                    run: () => {
                        Nmcli.forgetNetwork(node.name);
                        pinnedWorld = null;
                    }
                });
            return out;
        }
        if (!t.paired)
            out.push({
                text: Tr.tr("Pair"),
                primary: true,
                run: () => t.pair()
            });
        else
            out.push({
                text: t.connected ? Tr.tr("Disconnect") : Tr.tr("Connect"),
                primary: true,
                run: () => t.connected = !t.connected
            });
        if (t.paired && deviceDetailsPage >= 0)
            out.push({
                text: Tr.tr("Details"),
                run: () => {
                    nState.selectedBtDevice = t;
                    pinnedWorld = null;
                    nState.openSubPage(deviceDetailsPage);
                }
            });
        if (t.paired)
            out.push({
                text: Tr.tr("Forget"),
                run: () => {
                    t.forget();
                    pinnedWorld = null;
                }
            });
        return out;
    }

    function bandOf(freq: int): string {
        if (freq >= 5925)
            return "6 GHz";
        if (freq >= 4900)
            return "5 GHz";
        if (freq > 0)
            return "2.4 GHz";
        return "";
    }

    // A stable 0..1 from a string
    function hash(s: string): real {
        let h = 2166136261;
        for (let i = 0; i < s.length; i++) {
            h ^= s.charCodeAt(i);
            h = Math.imul(h, 16777619);
        }
        return ((h >>> 0) % 100000) / 100000;
    }

    // A stable scatter for the stars, the same one the installer uses
    function scatter(i: int, salt: real): real {
        const x = Math.sin(i * 127.1 + salt * 311.7) * 43758.5453;
        return x - Math.floor(x);
    }

    function radiusOf(orbit: int): real {
        return rInner + (rOuter - rInner) * orbit / (orbits - 1);
    }

    // An open card keeps its world's orbit held even with the pointer elsewhere, so the card stays
    // beside it
    function updateHold(): void {
        const w = pinnedWorld ?? hoveredWorld;
        if (w === anchorWorld)
            return;

        // Let go of the last one, keeping its ring turned the way the hold left it. Cleared before
        // the held orbit changes, so the old anchor's turn is never applied to another ring
        if (anchorWorld && heldOrbit >= 0) {
            const shifts = ringShift.slice();
            shifts[heldOrbit] = anchorOffset - anchorWorld.baseSpread;
            ringShift = shifts;
        }
        anchorWorld = null;

        // The orbit it is drawn on, which can trail the one it belongs on during a move
        const o = w ? w.laneOrbit : -1;
        if (o !== heldOrbit) {
            if (heldOrbit >= 0) {
                const lag = orbitLag.slice();
                lag[heldOrbit] = phase - heldPhase;
                orbitLag = lag;
            }
            if (o >= 0)
                heldPhase = phase - orbitLag[o];
            heldOrbit = o;
        }

        if (w) {
            anchorOffset = w.settle();
            anchorWorld = w;
        }
    }

    // How far a ring's spacing is turned: on the held ring, whatever keeps the anchor where it is
    function shiftFor(orbit: int): real {
        if (orbit === heldOrbit && anchorWorld)
            return anchorOffset - anchorWorld.baseSpread;
        return ringShift[orbit] ?? 0;
    }

    // Where an orbit has got to: the system's phase less what it lost while held, or fixed while it
    // is held now. The lag can come out at a whole turn off after the phase wraps, which only moves a
    // world by whole turns of its own, so nothing visibly jumps
    function phaseOf(orbit: int): real {
        return orbit === heldOrbit ? heldPhase : phase - (orbitLag[orbit] ?? 0);
    }

    // Further out is slower, in whole turns per cycle so nothing jumps when the phase wraps
    function speedOf(orbit: int): int {
        return orbits - orbit;
    }

    // Demo's stand-ins answer to Demo, and have no details page to open
    function demoActions(node: var): var {
        const t = node.target;
        if (wifi) {
            const out = [node.active ? {
                    text: Tr.tr("Disconnect"),
                    primary: true,
                    run: () => Demo.disconnectWifi()
                } : {
                    text: Tr.tr("Connect"),
                    primary: true,
                    run: () => Demo.connectWifi(t.ssid)
                }];
            if (node.saved)
                out.push({
                    text: Tr.tr("Forget"),
                    run: () => {
                        Demo.forgetWifi(t.ssid);
                        pinnedWorld = null;
                    }
                });
            return out;
        }
        const out = [{
                text: !t.paired ? Tr.tr("Pair") : t.connected ? Tr.tr("Disconnect") : Tr.tr("Connect"),
                primary: true,
                run: () => Demo.toggleDevice(t.address)
            }];
        if (t.paired)
            out.push({
                text: Tr.tr("Forget"),
                run: () => {
                    Demo.forgetDevice(t.address);
                    pinnedWorld = null;
                }
            });
        return out;
    }

    function activate(node: var): void {
        if (!node?.target || node.stale)
            return;
        if (Demo.on) {
            if (wifi && !node.active)
                Demo.connectWifi(node.target.ssid);
            else if (!wifi)
                Demo.toggleDevice(node.target.address);
            return;
        }
        if (wifi) {
            if (node.active) {
                if (networkDetailsPage >= 0) {
                    nState.selectedNetworkSsid = node.name;
                    nState.networkDetailsFromSaved = false;
                    nState.openSubPage(networkDetailsPage);
                }
            } else {
                NetworkConnection.handleConnect(node.target);
            }
            return;
        }
        const dev = node.target;
        if (dev.connected)
            dev.connected = false;
        else if (dev.paired)
            dev.connected = true;
        else
            dev.pair();
    }

    function setDiscovery(): void {
        const want = visible && !wifi && (adapter?.enabled ?? false);
        if (adapter && adapter.enabled && adapter.discovering !== want)
            adapter.discovering = want;
    }

    implicitHeight: Math.max(420, width * 0.62)

    onHoveredWorldChanged: updateHold()
    onPinnedWorldChanged: {
        updateHold();
        if (pinnedWorld)
            detail.forceActiveFocus();
    }

    // Whatever was on the map before a switch would otherwise linger through its grace period
    Connections {
        target: Demo

        function onOnChanged(): void {
            root.pinnedWorld = null;
            root.hoveredWorld = null;
            root.lastSeen = {};
            root.orbitMemo = {};
        }
    }

    onModeChanged: {
        hoveredWorld = null;
        lastSeen = {};
        orbitMemo = {};
        setDiscovery();
        if (wifi && Nmcli.wifiEnabled)
            Nmcli.rescanWifi();
    }
    onVisibleChanged: setDiscovery()
    Component.onCompleted: setDiscovery()
    Component.onDestruction: {
        if (adapter?.discovering)
            adapter.discovering = false;
    }

    NumberAnimation on phase {
        from: 0
        to: 360
        duration: 160000
        loops: Animation.Infinite
        running: root.visible && PowerSaving.animations
    }

    Timer {
        running: root.visible && root.lingering
        repeat: true
        interval: 1000
        onTriggered: root.tick++
    }

    Timer {
        running: root.visible && root.wifi && Nmcli.wifiEnabled
        repeat: true
        triggeredOnStart: true
        interval: GlobalConfig.nexus.networkRescanInterval
        onTriggered: Demo.on ? Demo.rescan() : Nmcli.rescanWifi()
    }

    Item {
        id: sky

        anchors.fill: parent
        clip: true

        StyledRect {
            anchors.fill: parent
            radius: root.skyRadius
            color: Colours.tPalette.m3surfaceContainerLow
        }

        // A click on the open sky puts an open detail card away. Under the worlds, so clicking
        // another world still acts on that one
        MouseArea {
            anchors.fill: parent
            enabled: root.pinnedWorld !== null
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: root.pinnedWorld = null
        }

        // Deep sky, lifted towards the accent where the star sits. Rounded like the sky, since
        // clip only trims to the bounding box
        StyledRect {
            anchors.fill: parent
            radius: root.skyRadius
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.palette.m3primary, Colours.light ? 0.08 : 0.06)
                }
                GradientStop {
                    position: 0.6
                    color: "transparent"
                }
            }
        }

        // A cloud off to one side, so the field has somewhere to recede to
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            asynchronous: true

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: sky.width * 0.8
                    centerY: sky.height * 0.24
                    centerRadius: Math.max(sky.width, sky.height) * 0.45
                    focalX: centerX
                    focalY: centerY

                    GradientStop {
                        position: 0
                        color: Qt.alpha(Colours.palette.m3tertiary, 0.1)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(Colours.palette.m3tertiary, 0)
                    }
                }

                PathRectangle {
                    width: sky.width
                    height: sky.height
                    radius: root.skyRadius
                }
            }
        }

        // The field the system hangs in, kept in from the rounded corners
        Repeater {
            model: 70

            StyledRect {
                id: star

                required property int index
                readonly property real s: 1 + root.scatter(index, 3) * 1.6

                x: root.skyRadius / 2 + root.scatter(index, 1) * (sky.width - root.skyRadius)
                y: root.skyRadius / 2 + root.scatter(index, 2) * (sky.height - root.skyRadius)
                implicitWidth: s
                implicitHeight: s
                radius: s / 2
                color: Colours.palette.m3onSurface
                opacity: 0.1 + root.scatter(index, 4) * 0.3
            }
        }

        // A handful breathe, which is enough to make the whole field look alive
        Repeater {
            model: 9

            StyledRect {
                id: twinkler

                required property int index

                x: root.skyRadius / 2 + root.scatter(index, 7) * (sky.width - root.skyRadius)
                y: root.skyRadius / 2 + root.scatter(index, 8) * (sky.height - root.skyRadius)
                implicitWidth: 1.6
                implicitHeight: 1.6
                radius: 0.8
                color: Colours.palette.m3onSurface
                opacity: 0.3

                SequentialAnimation on opacity {
                    running: root.visible && PowerSaving.animations
                    loops: Animation.Infinite

                    NumberAnimation {
                        to: 0.55
                        duration: 1200 + root.scatter(twinkler.index, 9) * 1800
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        to: 0.12
                        duration: 1200 + root.scatter(twinkler.index, 10) * 1800
                        easing.type: Easing.InOutSine
                    }
                }
            }
        }

        // The orbits: solid where something is on them, dashed where nothing is, and lit for the
        // one holding whatever this computer is connected to. One Shape each, since a Repeater
        // can only make Items
        Repeater {
            model: root.orbits

            Shape {
                id: ring

                required property int index
                readonly property var here: root.nodes.filter(n => Math.min(root.orbits - 1, n.orbit) === index)
                readonly property bool lit: here.some(n => n.active)
                readonly property bool hovered: root.hoveredWorld?.orbit === index

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                asynchronous: true

                ShapePath {
                    fillColor: "transparent"
                    strokeWidth: ring.hovered ? 1.6 : 1
                    strokeColor: ring.hovered ? Qt.alpha(Colours.palette.m3primary, 0.85) : ring.lit ? Qt.alpha(Colours.palette.m3primary, 0.55) : Qt.alpha(Colours.palette.m3outline, ring.here.length > 0 ? 0.55 : 0.3)
                    strokeStyle: ring.here.length > 0 ? ShapePath.SolidLine : ShapePath.DashLine
                    dashPattern: [3, 5]

                    PathAngleArc {
                        centerX: root.cx
                        centerY: root.cy
                        radiusX: root.radiusOf(ring.index)
                        radiusY: root.radiusOf(ring.index) * root.tilt
                        startAngle: 0
                        sweepAngle: 360
                    }
                }
            }
        }

        // The star's glow, which swells while a scan is out looking
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            asynchronous: true

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: root.cx
                    centerY: root.cy
                    centerRadius: root.rInner * (root.scanning ? 1.25 : 1)
                    focalX: centerX
                    focalY: centerY

                    GradientStop {
                        position: 0
                        color: Qt.alpha(Colours.palette.m3primary, 0.38)
                    }
                    GradientStop {
                        position: 0.45
                        color: Qt.alpha(Colours.palette.m3primary, 0.1)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(Colours.palette.m3primary, 0)
                    }
                }

                PathAngleArc {
                    centerX: root.cx
                    centerY: root.cy
                    radiusX: root.rInner * 1.3
                    radiusY: root.rInner * 1.3
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }

        // The star: this computer
        StyledRect {
            id: core

            property real pulse: 1

            x: root.cx - width / 2
            y: root.cy - height / 2
            z: 1
            implicitWidth: 52
            implicitHeight: 52
            radius: width / 2
            color: Colours.palette.m3primary
            scale: 0.94 + 0.06 * pulse

            SequentialAnimation on pulse {
                running: root.visible && PowerSaving.animations
                loops: Animation.Infinite

                NumberAnimation {
                    to: 0
                    duration: 2600
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    to: 1
                    duration: 2600
                    easing.type: Easing.InOutSine
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: root.wifi ? "router" : "computer"
                color: Colours.palette.m3onPrimary
                fill: 1
                fontStyle: Tokens.font.icon.medium
            }
        }

        // The worlds
        Repeater {
            model: ScriptModel {
                values: root.nodes.map(n => n.key)
            }

            Item {
                id: world

                required property string modelData
                readonly property var info: root.nodeByKey[modelData] ?? ({})
                readonly property int orbit: Math.min(root.orbits - 1, info.orbit ?? 0)
                readonly property var slot: root.slots[modelData] ?? ({
                        slot: 0,
                        count: 1
                    })
                readonly property bool hovered: root.hoveredWorld === world
                readonly property bool pinned: root.pinnedWorld === world
                readonly property bool busy: root.wifi && !info.active && Nmcli.connectingSsid() === info.name

                // Where on its orbit it should be, relative to the orbit's own turning
                readonly property real baseSpread: (slot.slot / Math.max(1, slot.count) + root.scatter(orbit, 5)) * 360
                readonly property real spread: baseSpread + root.shiftFor(orbit)
                property real r: root.radiusOf(laneOrbit)
                // The angle is phase * speed + offset. Speed is only changed together with offset,
                // so moving orbit keeps the world exactly where it is, then it glides the short way
                // round to its new place instead of snapping or spinning the long way
                property int speed: root.speedOf(orbit)
                property real offset: spread
                // The orbit its speed and offset were worked out for, which trails `orbit` until
                // retarget catches up, so the angle stays continuous across a change of orbit. Set
                // when placed rather than bound, so it never runs ahead
                property int laneOrbit
                property bool placed
                readonly property real a: (root.phaseOf(laneOrbit) * speed + offset) * Math.PI / 180

                // The world being held stays exactly where it is until let go; anything else on its
                // ring still moves, round it (see shiftFor)
                readonly property bool frozen: root.anchorWorld === world
                // Behind the star for half of every turn, which is what sells the plane
                readonly property real depth: Math.sin(a)
                property bool appeared
                // Only the fade and the hover growth are animated. The depth shading changes every
                // frame as the world turns, and a Behavior on a value that moves every frame restarts
                // every frame and never gets past the start of its curve, which left every world dim
                // and small until hovering stopped the system and let it catch up
                property real fade: appeared && !info.gone ? (info.stale ? 0.55 : 1) : 0
                property real grow: hovered ? 1.22 : 1

                // Stops any glide where it is and says where that left it, for holding it there
                function settle(): real {
                    slide.stop();
                    return offset;
                }

                function retarget(): void {
                    if (!placed || frozen)
                        return;
                    const now = root.phaseOf(laneOrbit) * speed + offset;
                    speed = root.speedOf(orbit);
                    laneOrbit = orbit;
                    const from = now - root.phaseOf(laneOrbit) * speed;
                    slide.stop();
                    offset = from;
                    slide.from = from;
                    slide.to = from + root.angleDelta(from, spread);
                    slide.start();
                }

                x: root.cx + r * Math.cos(a) - width / 2
                y: root.cy + r * root.tilt * depth - height / 2
                z: hovered ? 4 : depth > 0 ? 2 : 0
                implicitWidth: info.active ? root.worldSize + 6 : root.worldSize
                implicitHeight: implicitWidth
                scale: (0.8 + 0.2 * depth) * grow
                opacity: fade * (0.7 + 0.3 * (depth + 1) / 2)

                onOrbitChanged: retarget()
                onSpreadChanged: retarget()
                onFrozenChanged: {
                    if (!frozen)
                        retarget();
                }
                Component.onCompleted: {
                    laneOrbit = orbit;
                    speed = root.speedOf(orbit);
                    offset = spread;
                    placed = true;
                    appeared = true;
                }
                Component.onDestruction: {
                    if (root.hoveredWorld === world)
                        root.hoveredWorld = null;
                    if (root.pinnedWorld === world)
                        root.pinnedWorld = null;
                }

                // The halo on whatever is under the pointer, and a ring round the connected one
                StyledRect {
                    anchors.centerIn: parent
                    implicitWidth: parent.width + 12
                    implicitHeight: implicitWidth
                    radius: width / 2
                    color: "transparent"
                    border.width: world.hovered || world.pinned ? 1.5 : 1
                    border.color: Qt.alpha(Colours.palette.m3primary, world.hovered || world.pinned ? 0.75 : 0.45)
                    opacity: world.hovered || world.pinned || world.info.active ? 1 : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.FastEffects
                        }
                    }
                }

                // The globe: filled in the accent for what this computer is connected to, plain
                // for the rest, in the secondary accent where it is new
                StyledRect {
                    anchors.fill: parent
                    radius: width / 2
                    color: world.info.active ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHighest
                    border.width: world.info.active ? 0 : 1.5
                    border.color: Qt.alpha(world.info.saved ? Colours.palette.m3outline : Colours.palette.m3tertiary, 0.7)

                    MaterialIcon {
                        anchors.centerIn: parent
                        visible: !world.busy
                        text: world.info.icon ?? "circle"
                        color: world.info.active ? Colours.palette.m3onPrimary : world.info.saved ? Colours.palette.m3onSurface : Colours.palette.m3tertiary
                        fill: 1
                        fontStyle: Tokens.font.icon.small
                    }

                    LoadingIndicator {
                        anchors.centerIn: parent
                        visible: world.busy
                        implicitSize: root.worldSize * 0.7
                    }
                }

                // Locked networks get a small padlock on the corner
                StyledRect {
                    visible: world.info.secure ?? false
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -3
                    anchors.bottomMargin: -3
                    implicitWidth: 14
                    implicitHeight: 14
                    radius: width / 2
                    color: Colours.palette.m3surfaceContainerHigh

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "lock"
                        color: Colours.palette.m3onSurfaceVariant
                        fill: 1
                        fontStyle: Tokens.font.icon.builders.small.size(8).build()
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: !world.info.gone
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredWorld = world
                    onExited: {
                        if (root.hoveredWorld === world)
                            root.hoveredWorld = null;
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            root.pinnedWorld = root.pinnedWorld === world ? null : world;
                        else
                            root.activate(world.info);
                    }
                }

                Anim {
                    id: slide

                    target: world
                    property: "offset"
                    type: Anim.SlowSpatial
                }

                Behavior on r {
                    Anim {
                        type: Anim.SlowSpatial
                    }
                }

                Behavior on grow {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on fade {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }

        // What the pointer is on: the name, and the signal, band and security, or the device's state
        StyledRect {
            id: tip

            // Not for the world whose card is open, which already says all of this and more
            readonly property Item world: root.hoveredWorld !== root.pinnedWorld ? root.hoveredWorld : null
            readonly property real wx: world ? world.x + world.width / 2 : 0
            readonly property real wy: world ? world.y + world.height / 2 : 0
            readonly property bool below: wy < root.cy

            x: Math.max(Tokens.padding.medium, Math.min(sky.width - width - Tokens.padding.medium, wx - width / 2))
            y: below ? wy + root.worldSize / 2 + 12 : wy - root.worldSize / 2 - 12 - height
            z: 5
            implicitWidth: Math.min(260, tipLayout.implicitWidth + Tokens.padding.medium * 2)
            implicitHeight: tipLayout.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerHighest
            opacity: world ? 1 : 0
            visible: opacity > 0

            ColumnLayout {
                id: tipLayout

                anchors.centerIn: parent
                width: Math.min(implicitWidth, 260 - Tokens.padding.medium * 2)
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: tip.world?.info.name ?? ""
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.label.builders.large.weight(Font.Medium).build()
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: {
                        const n = tip.world?.info;
                        if (!n)
                            return "";
                        return root.wifi && n.active ? `${n.detail} · ${Tr.tr("Connected")}` : n.detail;
                    }
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        // The detail card, beside the world it is about and on whichever side has the room
        StyledRect {
            id: detail

            readonly property Item world: root.pinnedWorld
            readonly property var node: world?.info ?? null
            readonly property real wx: world ? world.x + world.width / 2 : 0
            readonly property real wy: world ? world.y + world.height / 2 : 0
            readonly property bool leftSide: wx > root.cx
            readonly property real gap: root.worldSize / 2 + 16
            readonly property var rows: root.detailRows(node)
            readonly property var actions: root.detailActions(node)

            x: Math.max(Tokens.padding.medium, Math.min(sky.width - width - Tokens.padding.medium, leftSide ? wx - gap - width : wx + gap))
            y: Math.max(Tokens.padding.medium, Math.min(sky.height - height - Tokens.padding.medium, wy - height / 2))
            z: 7
            implicitWidth: 280
            implicitHeight: detailLayout.implicitHeight + Tokens.padding.large * 2
            radius: Tokens.rounding.large
            color: Colours.palette.m3surfaceContainerHighest
            opacity: world ? 1 : 0
            scale: world ? 1 : 0.92
            visible: opacity > 0
            transformOrigin: leftSide ? Item.Right : Item.Left

            Keys.onEscapePressed: root.pinnedWorld = null

            // Keeps a click on the card itself from reaching the sky behind it and closing it
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
            }

            ColumnLayout {
                id: detailLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    StyledRect {
                        implicitWidth: 40
                        implicitHeight: 40
                        radius: width / 2
                        color: detail.node?.active ? Colours.palette.m3primary : Colours.palette.m3surfaceContainer

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: detail.node?.icon ?? "circle"
                            color: detail.node?.active ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                            fill: 1
                            fontStyle: Tokens.font.icon.medium
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: detail.node?.name ?? ""
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.title.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: {
                                const n = detail.node;
                                if (!n)
                                    return "";
                                if (n.stale)
                                    return Tr.tr("Out of range");
                                if (n.active)
                                    return Tr.tr("Connected");
                                if (root.wifi)
                                    return n.saved ? Tr.tr("Saved") : Tr.tr("Not saved");
                                return n.saved ? Tr.tr("Paired") : Tr.tr("Not paired");
                            }
                            color: detail.node?.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.medium
                        }
                    }

                    IconButton {
                        Layout.alignment: Qt.AlignTop
                        icon: "close"
                        type: IconButton.Text
                        isRound: true
                        padding: Tokens.padding.extraSmall
                        onClicked: root.pinnedWorld = null
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Tokens.spacing.medium
                    rowSpacing: Tokens.spacing.extraSmall

                    Repeater {
                        model: detail.rows.length * 2

                        StyledText {
                            required property int index

                            readonly property bool isValue: index % 2 === 1

                            Layout.fillWidth: isValue
                            horizontalAlignment: isValue ? Text.AlignRight : Text.AlignLeft
                            elide: Text.ElideRight
                            text: detail.rows[Math.floor(index / 2)]?.[isValue ? 1 : 0] ?? ""
                            color: isValue ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.medium
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: detail.actions.length > 0
                    spacing: Tokens.spacing.small

                    Repeater {
                        model: detail.actions

                        TextButton {
                            required property var modelData

                            Layout.fillWidth: true
                            isRound: true
                            type: modelData.primary ? TextButton.Filled : TextButton.Tonal
                            text: modelData.text
                            onClicked: modelData.run()
                        }
                    }
                }
            }

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }

            Behavior on scale {
                Anim {
                    type: Anim.FastSpatial
                }
            }
        }
    }

    // A rescan, in the top corner. Which radio the map shows is fixed by the page it is on
    RowLayout {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large
        z: 6
        spacing: Tokens.spacing.small

        // Bluetooth only: leave out the devices that have not reported a name
        IconButton {
            isToggle: true
            icon: checked ? "visibility_off" : "visibility"
            type: IconButton.Text
            isRound: true
            padding: Tokens.padding.small
            visible: !root.wifi
            checked: GlobalConfig.nexus.hideUnnamedBluetoothDevices
            ToolTip.visible: hovered
            ToolTip.text: Tr.tr("Hide unnamed devices")
            onClicked: GlobalConfig.nexus.hideUnnamedBluetoothDevices = !GlobalConfig.nexus.hideUnnamedBluetoothDevices
        }

        IconButton {
            icon: "refresh"
            type: IconButton.Text
            isRound: true
            padding: Tokens.padding.small
            disabled: !root.radioOn
            onClicked: {
                if (Demo.on)
                    Demo.rescan();
                else if (root.wifi)
                    Nmcli.rescanWifi();
                else if (root.adapter?.enabled)
                    root.adapter.discovering = true;
            }
        }
    }

    // How many, in the corner
    StyledText {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large
        anchors.topMargin: Tokens.padding.large + 6
        z: 6
        text: {
            if (!root.radioOn)
                return root.wifi ? Tr.tr("Wi-Fi is off") : Tr.tr("Bluetooth is off");
            const n = root.liveNodes.length;
            if (root.wifi)
                return n === 0 ? (root.scanning ? Tr.tr("Looking for networks…") : Tr.tr("No networks in reach")) : n === 1 ? Tr.tr("1 network nearby") : Tr.tr("%1 networks nearby").arg(n);
            return n === 0 ? (root.scanning ? Tr.tr("Looking for devices…") : Tr.tr("No devices in reach")) : n === 1 ? Tr.tr("1 device nearby") : Tr.tr("%1 devices nearby").arg(n);
        }
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.label.large
    }
}
