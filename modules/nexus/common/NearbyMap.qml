pragma ComponentBehavior: Bound

import QtQuick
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

// What is around this computer, drawn the way the installer draws the shell (installer/Orrery.qml):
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
// Clicking a connected device disconnects it, and a new one starts pairing.
Item {
    id: root

    required property NexusState nState
    // "wifi" or "bluetooth"
    property string mode: "wifi"
    // The sub-page index of the network details page in the stack this map is in, or -1 where
    // there is none to open
    property int networkDetailsPage: -1

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool wifi: mode === "wifi"
    readonly property bool radioOn: wifi ? Nmcli.wifiEnabled : (adapter?.enabled ?? false)
    readonly property bool scanning: wifi ? Nmcli.scanning : (adapter?.discovering ?? false)

    // How far the plane is tipped away: 1 would be face on, 0 edge on
    readonly property real tilt: 0.42
    readonly property real cx: width / 2
    readonly property real cy: height / 2 + 6
    readonly property real rOuter: Math.max(80, Math.min(width * 0.45, (height / 2 - 40) / tilt))
    readonly property real rInner: rOuter * 0.32
    readonly property int orbits: 4
    readonly property real worldSize: 34
    readonly property real skyRadius: Tokens.rounding.extraLarge

    // Turns the whole system; each orbit divides it down by its own speed. Held while a world is
    // under the pointer
    property real phase
    property Item hoveredWorld: null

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
            if (!radioOn || age > graceMs + fadeMs) {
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
            for (const ap of Nmcli.networks) {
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
                        saved: Nmcli.hasSavedProfile(ap.ssid),
                        secure: ap.isSecure,
                        target: ap
                    }));
        }
        // What is actually here: connected devices, and new ones in range. A paired device that is
        // not connected is most likely not around at all
        return Bluetooth.devices.values.filter(d => (d.name || d.deviceName) && (d.connected || !d.paired)).map(d => ({
                    key: `b:${d.address}`,
                    name: d.name || d.deviceName,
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

    // Further out is slower, in whole turns per cycle so nothing jumps when the phase wraps
    function speedOf(orbit: int): int {
        return orbits - orbit;
    }

    function activate(node: var): void {
        if (!node?.target || node.stale)
            return;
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
        paused: running && root.hoveredWorld !== null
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
        onTriggered: Nmcli.rescanWifi()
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
                readonly property bool busy: root.wifi && !info.active && Nmcli.connectingSsid() === info.name

                // Where on its orbit it should be, relative to the orbit's own turning
                readonly property real spread: (slot.slot / Math.max(1, slot.count) + root.scatter(orbit, 5)) * 360
                property real r: root.radiusOf(orbit)
                // The angle is phase * speed + offset. Speed is only changed together with offset,
                // so moving orbit keeps the world exactly where it is, then it glides the short way
                // round to its new place instead of snapping or spinning the long way
                property int speed: root.speedOf(orbit)
                property real offset: spread
                property bool placed
                readonly property real a: (root.phase * speed + offset) * Math.PI / 180

                function retarget(): void {
                    if (!placed)
                        return;
                    const now = root.phase * speed + offset;
                    speed = root.speedOf(orbit);
                    const from = now - root.phase * speed;
                    slide.stop();
                    offset = from;
                    slide.from = from;
                    slide.to = from + root.angleDelta(from, spread);
                    slide.start();
                }

                onOrbitChanged: retarget()
                onSpreadChanged: retarget()
                // Behind the star for half of every turn, which is what sells the plane
                readonly property real depth: Math.sin(a)
                property bool appeared

                x: root.cx + r * Math.cos(a) - width / 2
                y: root.cy + r * root.tilt * depth - height / 2
                z: hovered ? 4 : depth > 0 ? 2 : 0
                implicitWidth: info.active ? root.worldSize + 6 : root.worldSize
                implicitHeight: implicitWidth
                scale: (0.8 + 0.2 * depth) * (hovered ? 1.22 : 1)
                opacity: appeared && !info.gone ? (0.7 + 0.3 * (depth + 1) / 2) * (info.stale ? 0.55 : 1) : 0

                Component.onCompleted: {
                    speed = root.speedOf(orbit);
                    offset = spread;
                    placed = true;
                    appeared = true;
                }
                Component.onDestruction: {
                    if (root.hoveredWorld === world)
                        root.hoveredWorld = null;
                }

                // The halo on whatever is under the pointer, and a ring round the connected one
                StyledRect {
                    anchors.centerIn: parent
                    implicitWidth: parent.width + 12
                    implicitHeight: implicitWidth
                    radius: width / 2
                    color: "transparent"
                    border.width: world.hovered ? 1.5 : 1
                    border.color: Qt.alpha(Colours.palette.m3primary, world.hovered ? 0.75 : 0.45)
                    opacity: world.hovered || world.info.active ? 1 : 0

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
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.hoveredWorld = world
                    onExited: {
                        if (root.hoveredWorld === world)
                            root.hoveredWorld = null;
                    }
                    onClicked: root.activate(world.info)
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

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }

        // What the pointer is on: the name, and the signal, band and security, or the device's state
        StyledRect {
            id: tip

            readonly property Item world: root.hoveredWorld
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
    }

    // A rescan, in the top corner. Which radio the map shows is fixed by the page it is on
    RowLayout {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large
        z: 6
        spacing: Tokens.spacing.small

        IconButton {
            icon: "refresh"
            type: IconButton.Text
            isRound: true
            padding: Tokens.padding.small
            disabled: !root.radioOn
            onClicked: {
                if (root.wifi)
                    Nmcli.rescanWifi();
                else if (root.adapter?.enabled)
                    root.adapter.discovering = true;
            }
        }
    }

    // How many, and how to read the sky, in the corners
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

    StyledText {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large
        z: 6
        visible: root.radioOn
        text: root.wifi ? Tr.tr("Closer orbits, stronger signal") : Tr.tr("Inner orbit: connected · outer: new devices to pair")
        color: Colours.palette.m3outline
        font: Tokens.font.label.small
    }
}
