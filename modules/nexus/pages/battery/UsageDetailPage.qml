pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

// NOTE(fork): one app or website from the Screen time page: how long it was used and when in the
// day, across the last week, and for an app what it cost the battery. A browser also lists the
// sites its time went on
PageBase {
    id: root

    readonly property string usageId: nState.selectedUsage ?? ""
    readonly property bool site: Usage.isSite(root.usageId)
    property string range: "day"

    readonly property real todaySecs: Usage.screenFor(root.usageId, "day")
    readonly property real weekSecs: Usage.screenFor(root.usageId, "week")
    readonly property var hours: Usage.hoursFor(root.usageId, root.range)
    readonly property int peak: Usage.peakHour(root.hours)
    readonly property var week: Usage.daysFor(root.usageId)
    readonly property int activeDays: root.week.filter(v => v > 0).length

    readonly property real energy: Usage.energyFor(root.usageId, root.range)
    readonly property real watts: Usage.wattsFor(root.usageId, root.range)
    readonly property real allEnergy: Usage.total(root.range, "power")
    readonly property bool isBrowser: !root.site && Usage.categoryOf(root.usageId) === "web"
    readonly property var browserSites: root.isBrowser ? Usage.totals(root.range, "sites") : []
    // NOTE(fork): a website's visits, latest first, for the range picked above
    readonly property var visits: root.site ? Usage.visitsTo(root.usageId, root.range).reverse() : []

    title: Usage.nameOf(root.usageId)
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        // Who, and the headline numbers
        Card {
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.large

                Item {
                    implicitWidth: 48
                    implicitHeight: 48

                    IconImage {
                        id: bigIcon

                        anchors.fill: parent
                        visible: source.toString() !== ""
                        asynchronous: true
                        source: Usage.iconSource(root.usageId)
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        visible: !bigIcon.visible
                        text: Usage.symbolOf(root.usageId)
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.icon.extraLarge
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Usage.nameOf(root.usageId)
                        font: Tokens.font.title.medium
                    }

                    RowLayout {
                        spacing: Tokens.spacing.extraSmall

                        MaterialIcon {
                            text: Usage.categoryIcon(Usage.categoryOf(root.usageId))
                            color: Colours.palette.m3outline
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            text: Usage.categoryName(Usage.categoryOf(root.usageId))
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.medium
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.medium
                spacing: Tokens.spacing.medium

                Stat {
                    value: Usage.duration(root.todaySecs)
                    label: Tr.tr("Today")
                }

                Stat {
                    value: Usage.duration(root.weekSecs)
                    label: Tr.tr("Last 7 days")
                }

                Stat {
                    value: root.activeDays > 0 ? Usage.duration(root.weekSecs / root.activeDays) : "–"
                    label: Tr.tr("A day, on days used")
                }
            }
        }

        // When in the day
        Card {
            RowLayout {
                Layout.fillWidth: true

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        text: Tr.tr("Through the day")
                        font: Tokens.font.body.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.peak >= 0 ? Tr.tr("Used most around %1").arg(Qt.formatTime(new Date(2000, 0, 1, root.peak), "hh:00")) : Tr.tr("Not used yet")
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                    }
                }

                SegmentedButtons {
                    value: root.range
                    options: [
                        {
                            text: Tr.tr("Today"),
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

            UsageBars {
                Layout.fillWidth: true
                bars: root.hours
                accent: root.peak
            }
        }

        // A website's visits, each with when it was and how long
        Card {
            visible: root.site

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: Tr.tr("Visits")
                    font: Tokens.font.body.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: root.visits.length === 0 ? Tr.tr("When each visit was is kept from now on") : root.visits.length === 1 ? Tr.tr("1 visit") : Tr.tr("%1 visits, about %2 each").arg(root.visits.length).arg(Usage.duration(root.visits.reduce((a, v) => a + v.end - v.start, 0) / root.visits.length))
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            Repeater {
                model: Math.min(root.visits.length, 30)

                RowLayout {
                    required property int index
                    readonly property var visit: root.visits[index] ?? {
                        start: 0,
                        end: 0,
                        back: 0,
                        app: ""
                    }

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    StyledText {
                        Layout.preferredWidth: root.range === "week" ? 160 : 104
                        text: {
                            const times = `${Usage.clock(parent.visit.start)} – ${Usage.clock(parent.visit.end)}`;
                            if (root.range !== "week")
                                return times;
                            const d = new Date();
                            d.setDate(d.getDate() - parent.visit.back);
                            const day = parent.visit.back === 0 ? Tr.tr("Today") : parent.visit.back === 1 ? Tr.tr("Yesterday") : Qt.formatDate(d, "ddd");
                            return `${day}  ${times}`;
                        }
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Usage.nameOf(parent.visit.app)
                        elide: Text.ElideRight
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                    }

                    StyledText {
                        text: Usage.duration(parent.visit.end - parent.visit.start)
                        font: Tokens.font.label.medium
                    }
                }
            }
        }

        // Across the week
        Card {
            StyledText {
                text: Tr.tr("Last 7 days")
                font: Tokens.font.body.medium
            }

            UsageBars {
                Layout.fillWidth: true
                bars: root.week
            }
        }

        // What it cost the battery (apps only: a website's share is its browser's)
        Card {
            visible: !root.site && root.energy > 0

            StyledText {
                text: Tr.tr("Battery")
                font: Tokens.font.body.medium
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                Stat {
                    value: root.watts >= 0 ? Usage.formatWatts(root.watts) : "–"
                    label: Tr.tr("Average draw while running")
                }

                Stat {
                    value: root.energy >= 0.1 ? Tr.tr("%1 Wh").arg(root.energy.toFixed(1)) : Tr.tr("%1 mWh").arg(Math.round(root.energy * 1000))
                    label: root.range === "week" ? Tr.tr("Used, last 7 days") : Tr.tr("Used today")
                }

                Stat {
                    value: `${Math.round(root.energy / Math.max(1e-9, root.allEnergy) * 100)}%`
                    label: Tr.tr("Of all battery use")
                }
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: Tr.tr("An estimate: its share of the CPU, plus the screen and the rest of the machine while it was the app on screen")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }
        }

        // A browser's time, by site
        Card {
            visible: root.browserSites.length > 0

            StyledText {
                text: Tr.tr("Websites")
                font: Tokens.font.body.medium
            }

            // NOTE(fork): by count, so a new reading of the record keeps the rows (see UsageBars)
            Repeater {
                model: Math.min(10, root.browserSites.length)

                AppRow {
                    required property int index
                    readonly property var modelData: root.browserSites[index] ?? {
                        id: "",
                        value: 0
                    }

                    Layout.fillWidth: true
                    appId: modelData.id
                    fraction: modelData.value / Math.max(1, root.browserSites[0]?.value ?? 1)
                    detail: Usage.duration(modelData.value)
                    clickable: true
                    onActivated: root.nState.selectedUsage = modelData.id
                }
            }
        }
    }

    component Card: StyledRect {
        default property alias content: cardLayout.data

        Layout.fillWidth: true
        implicitHeight: cardLayout.implicitHeight + Tokens.padding.large * 2
        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.extraLarge

        ColumnLayout {
            id: cardLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.large
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.medium
        }
    }

    component Stat: ColumnLayout {
        property string value
        property string label

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: 0

        StyledText {
            text: parent.value
            font: Tokens.font.title.small
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: parent.label
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }
    }
}
