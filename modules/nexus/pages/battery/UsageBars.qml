pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// NOTE(fork): the screen time bar chart: 24 bars for the hours of a day, or 7 for the days of the
// last week, each with its time on hover. Shared by the Screen time card and the per-app pages
Item {
    id: root

    // Seconds per bar: 24 of them for hours, 7 for days (oldest first, ending today)
    required property var bars
    readonly property bool byDay: root.bars.length === 7
    readonly property real barMax: Math.max(1, ...root.bars)
    property real chartHeight: 72
    // Highlights one bar (the peak hour, say); -1 for none
    property int accent: -1

    implicitHeight: root.chartHeight + 24

    Row {
        id: barRow

        readonly property real gap: root.byDay ? Tokens.spacing.medium : 3

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.chartHeight
        spacing: barRow.gap

        Repeater {
            model: root.bars

            Item {
                id: bar

                required property real modelData
                required property int index

                width: (barRow.width - barRow.gap * (root.bars.length - 1)) / root.bars.length
                height: barRow.height

                StyledRect {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: Math.max(3, parent.height * bar.modelData / root.barMax)
                    radius: Math.min(width / 2, Tokens.rounding.small)
                    color: bar.modelData <= 0 ? Colours.palette.m3surfaceContainerHighest : bar.index === root.accent ? Colours.palette.m3tertiary : Colours.palette.m3primary

                    Behavior on height {
                        Anim {}
                    }
                }

                MouseArea {
                    id: barHover

                    anchors.fill: parent
                    hoverEnabled: true
                }

                StyledRect {
                    visible: barHover.containsMouse
                    z: 1
                    x: Math.max(-bar.x, Math.min(barRow.width - bar.x - width, (bar.width - width) / 2))
                    y: -height - 4
                    implicitWidth: barTip.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: barTip.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3inverseSurface

                    StyledText {
                        id: barTip

                        anchors.centerIn: parent
                        text: root.byDay ? Usage.duration(bar.modelData) : `${Qt.formatTime(new Date(2000, 0, 1, bar.index), "hh:00")} · ${Usage.duration(bar.modelData)}`
                        color: Colours.palette.m3inverseOnSurface
                        font: Tokens.font.label.small
                    }
                }
            }
        }
    }

    // Labels along the bottom
    Repeater {
        model: root.byDay ? [0, 1, 2, 3, 4, 5, 6] : [0, 6, 12, 18]

        StyledText {
            required property int modelData

            readonly property real slot: (barRow.width + barRow.gap) / root.bars.length

            x: root.byDay ? modelData * slot + (slot - barRow.gap - width) / 2 : modelData * slot
            y: barRow.height + 6
            text: {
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
