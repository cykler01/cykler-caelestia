pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// NOTE(fork): the screen time bar chart: 24 bars for the hours of a day, 7 for the days of the
// last week, or 60 for the minutes of one hour, each with its time on hover. Shared by the Screen
// time card and the per-app and per-hour pages.
//
// The bars are made once per chart, not once per reading: the record is read back every minute
// and on every page that opens, and a bar made afresh each time grew up from nothing each time.
// A bar now keeps its place and only moves when its own number does
Item {
    id: root

    // Seconds per bar: 24 of them for hours, 7 for days (oldest first, ending today), 60 for minutes
    required property var bars
    readonly property bool byDay: root.bars.length === 7
    readonly property bool byMinute: root.bars.length === 60
    readonly property real barMax: Math.max(1, ...root.bars)
    property real chartHeight: 72
    // Highlights one bar (the peak hour, say); -1 for none
    property int accent: -1
    // For the minute chart: which hour of the day its minutes are of, for their labels
    property int hour
    // Whether the bars take clicks (the Screen time card's hours open their own page)
    property bool interactive
    // Extra lines for a bar's hover tip, by index (the apps used in a minute, say); "" for none
    property var detailFor: null

    property int shapeLength: -1
    property bool ready

    signal barClicked(index: int)
    signal barDoubleClicked(index: int)
    // NOTE(fork): the chart has changed what it shows (hours to days or back): every bar grows up
    // from the bottom again rather than moving from what the bar in its place showed. That move
    // read a new number against the old tallest bar for a moment, so the bars shot up past the top
    // of the chart and came back down to where they belonged
    signal regrow

    function labelFor(i: int): string {
        if (root.byMinute)
            return Qt.formatTime(new Date(2000, 0, 1, root.hour, i), "hh:mm");
        return Qt.formatTime(new Date(2000, 0, 1, i), "hh:00");
    }

    onBarsChanged: {
        if (root.ready && root.bars.length !== root.shapeLength)
            root.regrow();
        root.shapeLength = root.bars.length;
    }
    Component.onCompleted: {
        root.shapeLength = root.bars.length;
        root.ready = true;
    }

    implicitHeight: root.chartHeight + 24

    Row {
        id: barRow

        readonly property real gap: root.byDay ? Tokens.spacing.medium : root.byMinute ? 2 : 3

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.chartHeight
        spacing: barRow.gap

        Repeater {
            // A count, not the list, so a new reading of the same chart keeps the bars it has
            model: root.bars.length

            Item {
                id: bar

                required property int index
                readonly property real value: root.bars[bar.index] ?? 0
                readonly property real target: Math.min(1, bar.value / root.barMax)
                // Set as the bar is made, so it starts at its height; animated from then on
                property real shown: bar.target
                // While growing back up after the chart changed, 0 to 1 of its height
                property real grow: 1
                property bool regrowing

                function startGrow(): void {
                    bar.regrowing = true;
                    growAnim.restart();
                }

                Component.onCompleted: {
                    // A bar made because the chart gained some grows up with the rest
                    if (root.ready)
                        bar.startGrow();
                }

                width: (barRow.width - barRow.gap * (root.bars.length - 1)) / root.bars.length
                height: barRow.height

                Connections {
                    function onRegrow(): void {
                        bar.startGrow();
                    }

                    target: root
                }

                Anim {
                    id: growAnim

                    target: bar
                    property: "grow"
                    from: 0
                    to: 1
                    type: Anim.DefaultSpatial
                    onFinished: bar.regrowing = false
                }

                Behavior on shown {
                    Anim {}
                }

                StyledRect {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(3, parent.height * Math.min(1, bar.regrowing ? bar.target * bar.grow : bar.shown))
                    radius: Math.min(width / 2, Tokens.rounding.small)
                    color: bar.value <= 0 ? Colours.palette.m3surfaceContainerHighest : bar.index === root.accent ? Colours.palette.m3tertiary : Colours.palette.m3primary
                }

                MouseArea {
                    id: barHover

                    anchors.fill: parent
                    hoverEnabled: true
                    // An empty bar has nothing to say or open
                    cursorShape: root.interactive && bar.value > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (root.interactive && bar.value > 0)
                        root.barClicked(bar.index)
                    onDoubleClicked: if (root.interactive && bar.value > 0)
                        root.barDoubleClicked(bar.index)
                }

                StyledRect {
                    visible: barHover.containsMouse && bar.value > 0
                    z: 1
                    x: Math.max(-bar.x, Math.min(barRow.width - bar.x - width, (bar.width - width) / 2))
                    y: -height - 4
                    implicitWidth: tipCol.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: tipCol.implicitHeight + Tokens.padding.small * 2
                    radius: tipDetail.visible ? Tokens.rounding.medium : Tokens.rounding.full
                    color: Colours.palette.m3inverseSurface

                    Column {
                        id: tipCol

                        anchors.centerIn: parent

                        StyledText {
                            text: root.byDay ? Usage.duration(bar.value) : `${root.labelFor(bar.index)} · ${Usage.duration(bar.value)}`
                            color: Colours.palette.m3inverseOnSurface
                            font: Tokens.font.label.small
                        }

                        StyledText {
                            id: tipDetail

                            visible: text !== ""
                            text: barHover.containsMouse && root.detailFor ? root.detailFor(bar.index) : ""
                            color: Colours.palette.m3inverseOnSurface
                            opacity: 0.8
                            font: Tokens.font.label.small
                        }
                    }
                }
            }
        }
    }

    // Labels along the bottom
    Repeater {
        model: root.byDay ? [0, 1, 2, 3, 4, 5, 6] : root.byMinute ? [0, 15, 30, 45] : [0, 6, 12, 18]

        StyledText {
            required property int modelData

            readonly property real slot: (barRow.width + barRow.gap) / root.bars.length

            x: root.byDay ? modelData * slot + (slot - barRow.gap - width) / 2 : modelData * slot
            y: barRow.height + 6
            text: {
                if (root.byMinute)
                    return root.labelFor(modelData);
                if (!root.byDay)
                    return Qt.formatTime(new Date(2000, 0, 1, modelData), "hh:mm");
                const d = new Date();
                d.setDate(d.getDate() - (6 - modelData));
                return modelData === 6 ? Tr.tr("Today") : Qt.formatDate(d, "ddd");
            }
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }
    }
}
