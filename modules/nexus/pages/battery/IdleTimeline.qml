pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the idle timeouts drawn as one timeline: a track for the first hour without input,
// coloured by what the machine is doing by then (awake, locked, display off, asleep), with a handle
// for each step that is dragged along it to change when it happens. Past the end of the track is
// never.
ConnectedRect {
    id: root

    // Minutes for each step, 0 for never
    required property int lockMins
    required property int displayMins
    required property int sleepMins

    signal changed(kind: string, minutes: int)

    readonly property int maxMins: 60
    readonly property var steps: [
        {
            kind: "lock",
            label: Tr.tr("Lock"),
            icon: "lock",
            state: "locked"
        },
        {
            kind: "display",
            label: Tr.tr("Screen off"),
            icon: "desktop_access_disabled",
            state: "dark"
        },
        {
            kind: "sleep",
            label: Tr.tr("Sleep"),
            icon: "bedtime",
            state: "asleep"
        }
    ]
    readonly property var stateColours: ({
            awake: Colours.palette.m3primary,
            locked: Colours.palette.m3secondary,
            dark: Colours.palette.m3tertiary,
            asleep: Colours.palette.m3outline
        })

    // While a handle is held, the minute it is over, so the track recolours as it moves
    property string draggingKind
    property int draggingMins

    function minsFor(kind: string): int {
        if (root.draggingKind === kind)
            return root.draggingMins;
        return kind === "lock" ? root.lockMins : kind === "display" ? root.displayMins : root.sleepMins;
    }

    function describe(minutes: int): string {
        if (minutes <= 0)
            return Tr.tr("Never");
        if (minutes % 60 === 0)
            return Tr.tr("%1 h").arg(minutes / 60);
        return Tr.tr("%1 min").arg(minutes);
    }

    // The track's stretches: [{ from, to, state }] in minutes, each step taking over from where it
    // comes in, in time order
    readonly property var segments: {
        const marks = root.steps.map(s => ({
                    at: root.minsFor(s.kind),
                    state: s.state
                })).filter(m => m.at > 0 && m.at <= root.maxMins).sort((a, b) => a.at - b.at);
        const out = [];
        let from = 0;
        let state = "awake";
        for (const m of marks) {
            if (m.at > from)
                out.push({
                    from,
                    to: m.at,
                    state
                });
            from = Math.max(from, m.at);
            state = m.state;
        }
        out.push({
            from,
            to: root.maxMins,
            state
        });
        return out;
    }

    searchLabel: Tr.tr("Lock after")
    Layout.fillWidth: true
    implicitHeight: column.implicitHeight + Tokens.padding.large * 2

    ColumnLayout {
        id: column

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        anchors.leftMargin: Tokens.padding.largeIncreased
        anchors.rightMargin: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.medium

        ColumnLayout {
            spacing: 0

            StyledText {
                text: Tr.tr("When idle")
                font: Tokens.font.body.small
            }

            StyledText {
                text: Tr.tr("Drag a handle along the line to change when it happens, or past the end for never")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }
        }

        Item {
            id: plot

            readonly property real rowHeight: 40
            readonly property real trackY: rowHeight * root.steps.length + Tokens.spacing.medium
            readonly property real trackHeight: 10
            readonly property real x0: 10
            readonly property real neverX: width - 22
            readonly property real x1: neverX - 80
            readonly property real step: (x1 - x0) / root.maxMins

            function xFor(minutes: int): real {
                return minutes <= 0 ? plot.neverX : plot.x0 + Math.min(minutes, root.maxMins) * plot.step;
            }

            function minutesAt(x: real): int {
                if (x > plot.x1 + (plot.neverX - plot.x1) / 2)
                    return 0;
                return Math.max(1, Math.min(root.maxMins, Math.round((x - plot.x0) / plot.step)));
            }

            Layout.fillWidth: true
            implicitHeight: trackY + trackHeight + 30

            // The track, in stretches coloured by state
            Repeater {
                model: root.segments

                Rectangle {
                    required property var modelData
                    required property int index

                    x: plot.x0 + modelData.from * plot.step + (index > 0 ? 2 : 0)
                    y: plot.trackY
                    width: Math.max(0, (modelData.to - modelData.from) * plot.step - (index > 0 ? 2 : 0))
                    height: plot.trackHeight
                    radius: height / 2
                    color: root.stateColours[modelData.state]
                }
            }

            // Never: past the end of the track
            StyledRect {
                x: plot.neverX - width / 2
                y: plot.trackY + plot.trackHeight / 2 - height / 2
                width: 22
                height: 22
                radius: 11
                color: "transparent"
                border.width: 2
                border.color: Colours.palette.m3outlineVariant
            }

            Repeater {
                model: [0, 15, 30, 45, 60]

                StyledText {
                    required property int modelData

                    x: plot.x0 + modelData * plot.step - width / 2
                    y: plot.trackY + plot.trackHeight + 8
                    text: modelData === 0 ? "0" : modelData === 60 ? Tr.tr("1 h") : Tr.tr("%1 min").arg(modelData)
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            StyledText {
                x: plot.neverX - width / 2
                y: plot.trackY + plot.trackHeight + 8
                text: Tr.tr("Never")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }

            // A chip and a handle per step, one row each so they never sit on top of one another
            Repeater {
                model: root.steps

                Item {
                    id: marker

                    required property var modelData
                    required property int index
                    readonly property int minutes: root.minsFor(modelData.kind)
                    readonly property color tone: root.stateColours[modelData.state]
                    readonly property bool held: root.draggingKind === modelData.kind
                    property real lineX: plot.xFor(minutes)

                    anchors.fill: parent

                    Behavior on lineX {
                        enabled: !marker.held

                        Anim {}
                    }

                    // From the chip down to the handle on the track
                    Rectangle {
                        x: marker.lineX - width / 2
                        y: chip.y + chip.height
                        width: 2
                        height: plot.trackY - y
                        color: marker.tone
                        opacity: 0.5
                    }

                    StyledRect {
                        id: chip

                        // Kept on the card at the ends: past the middle it hangs off the line's left
                        x: Math.max(0, Math.min(plot.width - width, marker.lineX > plot.width / 2 ? marker.lineX - width + 14 : marker.lineX - 14))
                        y: marker.index * plot.rowHeight
                        implicitWidth: chipRow.implicitWidth + Tokens.padding.medium * 2
                        implicitHeight: 30
                        radius: Tokens.rounding.full
                        color: marker.held ? Colours.palette.m3secondaryContainer : Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

                        Row {
                            id: chipRow

                            anchors.centerIn: parent
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: marker.modelData.icon
                                color: marker.tone
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: marker.modelData.label
                                color: Colours.palette.m3onSurface
                                font: Tokens.font.label.medium
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.describe(marker.minutes)
                                color: Colours.palette.m3onSurfaceVariant
                                font: Tokens.font.label.medium
                            }
                        }
                    }

                    // The handle on the track
                    StyledRect {
                        x: marker.lineX - width / 2
                        y: plot.trackY + plot.trackHeight / 2 - height / 2
                        width: marker.held || drag.containsMouse ? 22 : 18
                        height: width
                        radius: width / 2
                        color: marker.tone
                        border.width: 3
                        border.color: Colours.palette.m3surfaceContainer

                        Behavior on width {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }
                    }

                    // The chip, the line and the handle all pick it up
                    MouseArea {
                        id: drag

                        x: Math.min(chip.x, marker.lineX - 14)
                        y: chip.y
                        width: Math.max(chip.x + chip.width, marker.lineX + 14) - x
                        height: plot.trackY + plot.trackHeight + 8 - y
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                        onPressed: {
                            root.draggingMins = marker.minutes;
                            root.draggingKind = marker.modelData.kind;
                        }
                        onPositionChanged: e => {
                            if (pressed)
                                root.draggingMins = plot.minutesAt(mapToItem(plot, e.x, e.y).x);
                        }
                        onReleased: {
                            const mins = root.draggingMins;
                            const kind = root.draggingKind;
                            root.draggingKind = "";
                            if (mins !== (kind === "lock" ? root.lockMins : kind === "display" ? root.displayMins : root.sleepMins))
                                root.changed(kind, mins);
                        }
                        onCanceled: root.draggingKind = ""
                    }
                }
            }
        }
    }
}
