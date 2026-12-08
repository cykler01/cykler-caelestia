pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// NOTE(fork): the battery's charge over the last day or week, from UPower's own history (the same
// record GNOME's power statistics draw from), so there is nothing extra running to collect it.
// Charging stretches are shaded; hovering reads off the level at that moment.
StyledRect {
    id: root

    // "day" or "week"
    property string range: "day"
    readonly property int span: range === "day" ? 86400 : 604800

    // [{ t: seconds, v: percent, charging: bool }], oldest first
    property var points: []
    property bool loaded

    // UPower's states: 1 charging, 4 full and 5 pending charge all mean plugged in
    function isCharging(state: int): bool {
        return state === 1 || state === 4 || state === 5;
    }

    function refresh(): void {
        fetch.running = false;
        fetch.running = true;
    }

    // Drain while unplugged, in % an hour, across the stretches the range has
    readonly property real drainPerHour: {
        let drop = 0;
        let secs = 0;
        for (let i = 1; i < points.length; i++) {
            const a = points[i - 1];
            const b = points[i];
            const dt = b.t - a.t;
            // A gap is the machine asleep or off, not drain
            if (a.charging || b.charging || dt > 1800 || b.v > a.v)
                continue;
            drop += a.v - b.v;
            secs += dt;
        }
        return secs > 600 ? drop / (secs / 3600) : 0;
    }
    readonly property var lastFull: {
        for (let i = points.length - 1; i >= 0; i--)
            if (points[i].v >= 95)
                return points[i];
        return null;
    }

    function ago(t: real): string {
        const mins = Math.max(0, Math.round((Date.now() / 1000 - t) / 60));
        if (mins < 60)
            return Tr.tr("%1 min ago").arg(mins);
        const hours = Math.round(mins / 60);
        if (hours < 48)
            return Tr.tr("%1 h ago").arg(hours);
        return Tr.tr("%1 days ago").arg(Math.round(hours / 24));
    }

    onRangeChanged: refresh()
    Component.onCompleted: refresh()

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2
    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

    // Asks UPower for the first battery's charge history. Answers newest first, so it is sorted
    Process {
        id: fetch

        command: ["sh", "-c", "dev=$(upower -e | grep -m1 battery_) && busctl --system --json=short call org.freedesktop.UPower \"$dev\" org.freedesktop.UPower.Device GetHistory suu charge \"$1\" 400", "sh", String(root.span)]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const rows = JSON.parse(text).data[0];
                    root.points = rows.filter(r => r[0] > 0 && r[1] > 0).map(r => ({
                                t: r[0],
                                v: Math.max(0, Math.min(100, r[1])),
                                charging: root.isCharging(r[2])
                            })).sort((a, b) => a.t - b.t);
                } catch (e) {
                    root.points = [];
                }
                root.loaded = true;
            }
        }
    }

    // Keeps up while the page is open
    Timer {
        interval: 120000
        running: root.visible
        repeat: true
        onTriggered: root.refresh()
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        anchors.leftMargin: Tokens.padding.largeIncreased
        anchors.rightMargin: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.large

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: Tr.tr("Battery history")
                    font: Tokens.font.body.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: {
                        const parts = [];
                        if (root.drainPerHour > 0)
                            parts.push(Tr.tr("Drains about %1% an hour unplugged").arg(root.drainPerHour.toFixed(1)));
                        if (root.lastFull)
                            parts.push(Tr.tr("last full %1").arg(root.ago(root.lastFull.t)));
                        return parts.join(" · ");
                    }
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            SegmentedButtons {
                value: root.range
                options: [
                    {
                        text: Tr.tr("24 hours"),
                        value: "day"
                    },
                    {
                        text: Tr.tr("7 days"),
                        value: "week"
                    }
                ]
                onPicked: v => root.range = v
            }
        }

        Item {
            id: chart

            readonly property real now: Date.now() / 1000
            readonly property real start: now - root.span
            readonly property real plotLeft: 34
            readonly property real plotBottom: height - 22

            function xFor(t: real): real {
                return plotLeft + (t - start) / root.span * (width - plotLeft);
            }

            function yFor(v: real): real {
                return plotBottom - v / 100 * plotBottom;
            }

            Layout.fillWidth: true
            implicitHeight: 180

            // 0 / 50 / 100 guides
            Repeater {
                model: [0, 50, 100]

                Item {
                    required property int modelData

                    width: chart.width
                    y: chart.yFor(modelData)

                    Rectangle {
                        x: chart.plotLeft
                        width: parent.width - chart.plotLeft
                        height: 1
                        color: Colours.palette.m3outlineVariant
                        opacity: 0.5
                    }

                    StyledText {
                        anchors.verticalCenter: parent.top
                        text: `${parent.modelData}%`
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                    }
                }
            }

            Canvas {
                id: canvas

                readonly property color line: Colours.palette.m3primary
                readonly property color charge: Colours.palette.m3tertiary

                anchors.fill: parent
                onLineChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                Connections {
                    function onPointsChanged(): void {
                        canvas.requestPaint();
                    }

                    target: root
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const pts = root.points.filter(p => p.t >= chart.start - 3600);
                    if (pts.length < 2)
                        return;

                    // Charging stretches, shaded down to the axis
                    ctx.fillStyle = Qt.alpha(charge, 0.16);
                    for (let i = 1; i < pts.length; i++) {
                        if (!pts[i - 1].charging || pts[i].t - pts[i - 1].t > 3600)
                            continue;
                        const x0 = Math.max(chart.plotLeft, chart.xFor(pts[i - 1].t));
                        const x1 = chart.xFor(pts[i].t);
                        ctx.fillRect(x0, 0, x1 - x0, chart.plotBottom);
                    }

                    // The level, broken where the record has a gap (asleep or off)
                    const grad = ctx.createLinearGradient(0, 0, 0, chart.plotBottom);
                    grad.addColorStop(0, Qt.alpha(line, 0.3));
                    grad.addColorStop(1, Qt.alpha(line, 0));
                    let run = [];
                    const flush = () => {
                        if (run.length < 2) {
                            run = [];
                            return;
                        }
                        ctx.beginPath();
                        ctx.moveTo(run[0][0], chart.plotBottom);
                        for (const [x, y] of run)
                            ctx.lineTo(x, y);
                        ctx.lineTo(run[run.length - 1][0], chart.plotBottom);
                        ctx.closePath();
                        ctx.fillStyle = grad;
                        ctx.fill();

                        ctx.beginPath();
                        ctx.moveTo(run[0][0], run[0][1]);
                        for (const [x, y] of run)
                            ctx.lineTo(x, y);
                        ctx.strokeStyle = line;
                        ctx.lineWidth = 2;
                        ctx.lineJoin = "round";
                        ctx.stroke();
                        run = [];
                    };
                    for (let i = 0; i < pts.length; i++) {
                        if (i > 0 && pts[i].t - pts[i - 1].t > 3600)
                            flush();
                        run.push([Math.max(chart.plotLeft, chart.xFor(pts[i].t)), chart.yFor(pts[i].v)]);
                    }
                    flush();
                }
            }

            // Time along the bottom
            Repeater {
                model: root.range === "day" ? [24, 18, 12, 6, 0] : [7, 5, 3, 1, 0]

                StyledText {
                    required property int modelData

                    readonly property real t: chart.now - modelData * (root.range === "day" ? 3600 : 86400)

                    x: Math.max(chart.plotLeft, Math.min(chart.width - width, chart.xFor(t) - width / 2))
                    y: chart.plotBottom + 6
                    text: modelData === 0 ? Tr.tr("Now") : root.range === "day" ? Qt.formatTime(new Date(t * 1000), "hh:mm") : Qt.formatDate(new Date(t * 1000), "ddd")
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: root.loaded && root.points.length < 2
                text: Tr.tr("No history yet")
                color: Colours.palette.m3outline
                font: Tokens.font.label.medium
            }

            // Hover: the level at that moment
            MouseArea {
                id: hover

                readonly property var at: {
                    if (!containsMouse || root.points.length === 0)
                        return null;
                    const t = chart.start + (mouseX - chart.plotLeft) / (chart.width - chart.plotLeft) * root.span;
                    let best = null;
                    for (const p of root.points)
                        if (!best || Math.abs(p.t - t) < Math.abs(best.t - t))
                            best = p;
                    return best && Math.abs(best.t - t) < root.span / 40 ? best : null;
                }

                anchors.fill: parent
                hoverEnabled: true
            }

            Rectangle {
                visible: hover.at !== null
                x: hover.at ? chart.xFor(hover.at.t) : 0
                width: 1
                height: chart.plotBottom
                color: Colours.palette.m3onSurfaceVariant
            }

            Rectangle {
                visible: hover.at !== null
                x: (hover.at ? chart.xFor(hover.at.t) : 0) - 4
                y: (hover.at ? chart.yFor(hover.at.v) : 0) - 4
                width: 8
                height: 8
                radius: 4
                color: Colours.palette.m3primary
            }

            StyledRect {
                visible: hover.at !== null
                x: Math.max(0, Math.min(chart.width - width, (hover.at ? chart.xFor(hover.at.t) : 0) - width / 2))
                y: -4
                implicitWidth: tip.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: tip.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.full
                color: Colours.palette.m3inverseSurface

                StyledText {
                    id: tip

                    anchors.centerIn: parent
                    text: hover.at ? `${Math.round(hover.at.v)}% · ${root.range === "day" ? Qt.formatTime(new Date(hover.at.t * 1000), "hh:mm") : Qt.formatDateTime(new Date(hover.at.t * 1000), "ddd hh:mm")}${hover.at.charging ? " · " + Tr.tr("charging") : ""}` : ""
                    color: Colours.palette.m3inverseOnSurface
                    font: Tokens.font.label.small
                }
            }
        }
    }
}
