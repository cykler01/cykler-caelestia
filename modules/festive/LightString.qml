pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.services

// NOTE(fork): a string of Christmas lights along this item's width: a wire sagging between hooks,
// with bulbs hanging off it. It always hangs downwards; rotate it to run along another edge.
//
// One timer drives every bulb, at a decorative rate rather than every frame - a twinkle is slow
// enough that 20 steps a second reads as smooth.
Item {
    id: root

    readonly property var cfg: GlobalConfig.plugins.lights

    property real spacing: Math.max(14, cfg.spacing)
    property string pattern: cfg.pattern
    property string colours: cfg.colours
    // How far the wire dips between two hooks
    property real sag: 10
    property real bulbSize: 7
    // How many bulbs hang between two hooks
    property int bulbsPerSpan: 4
    // Off, every bulb sits at full brightness and nothing ticks
    property bool animate: true

    readonly property int count: Math.max(0, Math.floor((width - spacing / 2) / spacing) + 1)
    readonly property real span: spacing * bulbsPerSpan
    readonly property var palette: {
        switch (colours) {
        case "warm":
            return ["#ffd89a", "#ffe7b8", "#ffcf80"];
        case "candy":
            return ["#ff3b3b", "#fff6f0"];
        case "theme":
            return [Colours.palette.m3primary, Colours.palette.m3secondary, Colours.palette.m3tertiary];
        case "custom":
            {
                const own = (cfg.customColours ?? []).filter(c => /^#[0-9a-fA-F]{6}$/.test(c));
                if (own.length > 0)
                    return own;
            }
            // Nothing picked yet: fall through to the classic set
        default:
            return ["#ff3b30", "#2ecc55", "#ffcc00", "#2f8cff", "#ff8a1f", "#d35cff"];
        }
    }

    property real phase: 0

    function wireY(x: real): real {
        const t = (x % span) / span;
        return 2 + sag * 4 * t * (1 - t);
    }

    // 0-1 for bulb i at the current phase
    function brightness(i: int, seed: real): real {
        switch (pattern) {
        case "steady":
            return 1;
        case "chase":
            {
                const v = Math.cos(phase * 3 - i * 0.55);
                return 0.25 + 0.75 * Math.pow(Math.max(0, v), 3);
            }
        default:
            {
                const v = Math.sin(phase * (0.9 + seed * 1.6) + seed * 40);
                // Mostly lit, dipping now and then
                return 0.4 + 0.6 * Math.min(1, Math.max(0, v * 0.8 + 0.6));
            }
        }
    }

    implicitHeight: sag + bulbSize * 2.6 + 6

    Timer {
        interval: 50
        repeat: true
        running: root.animate && root.visible && root.pattern !== "steady"
        onTriggered: root.phase += 0.05
    }

    // The wire
    Canvas {
        id: wire

        anchors.fill: parent

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        Connections {
            function onSagChanged(): void {
                wire.requestPaint();
            }
            function onSpanChanged(): void {
                wire.requestPaint();
            }

            target: root
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.lineWidth = 1.6;
            ctx.strokeStyle = "#1f3d26";
            ctx.beginPath();
            ctx.moveTo(0, root.wireY(0));
            for (let x = 2; x <= width; x += 2)
                ctx.lineTo(x, root.wireY(x));
            ctx.stroke();
        }
    }

    Repeater {
        model: root.count

        Item {
            id: bulb

            required property int index
            readonly property real seed: ((index * 7919) % 1000) / 1000
            readonly property real bx: root.spacing / 2 + index * root.spacing
            readonly property color colour: root.palette[index % root.palette.length]
            readonly property real lit: root.brightness(index, seed)

            x: bx - width / 2
            y: root.wireY(bx)
            width: root.bulbSize
            height: root.bulbSize * 2
            // Hung a little crooked, each its own way
            rotation: (seed - 0.5) * 30
            transformOrigin: Item.Top

            // Glow
            Rectangle {
                anchors.centerIn: glass
                width: root.bulbSize * 3.2
                height: width
                radius: width / 2
                color: bulb.colour
                opacity: 0.32 * bulb.lit
            }

            // Socket
            Rectangle {
                id: socket

                anchors.horizontalCenter: parent.horizontalCenter
                width: root.bulbSize * 0.62
                height: root.bulbSize * 0.5
                radius: 1.5
                color: "#2b4a31"
            }

            // Glass
            Rectangle {
                id: glass

                anchors.top: socket.bottom
                anchors.topMargin: -1
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.bulbSize
                height: root.bulbSize * 1.35
                radius: width / 2
                color: Qt.rgba(bulb.colour.r * (0.35 + 0.65 * bulb.lit), bulb.colour.g * (0.35 + 0.65 * bulb.lit), bulb.colour.b * (0.35 + 0.65 * bulb.lit), 1)

                // Highlight
                Rectangle {
                    x: parent.width * 0.22
                    y: parent.height * 0.18
                    width: parent.width * 0.3
                    height: parent.height * 0.35
                    radius: width / 2
                    color: "white"
                    opacity: 0.25 + 0.45 * bulb.lit
                }
            }
        }
    }
}
