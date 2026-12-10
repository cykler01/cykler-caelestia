pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

// NOTE(fork): one hour of today from the Screen time page, opened by double-clicking its bar: the
// hour minute by minute (hovering a minute says what it went on), and the apps, websites or
// categories its time went on. An app or site in it opens that one's own page
PageBase {
    id: root

    readonly property int hour: nState.selectedUsageHour
    // "apps", "sites" or "categories"
    property string view: "apps"

    readonly property var minutes: Usage.minutesFor(root.hour)
    readonly property bool hasMinutes: Usage.hasMinutes(root.hour)
    readonly property var apps: Usage.totals("hour", "screen", root.hour)
    readonly property var sites: Usage.totals("hour", "sites", root.hour)
    readonly property var categories: Usage.categoryTotals("hour", root.hour)
    readonly property var listed: root.view === "sites" ? root.sites : root.view === "categories" ? root.categories : root.apps
    readonly property real totalSecs: root.apps.reduce((a, e) => a + e.value, 0)
    readonly property int activeMinutes: root.minutes.filter(v => v > 0).length
    readonly property int peakMinute: {
        const max = Math.max(...root.minutes);
        return max > 0 ? root.minutes.indexOf(max) : -1;
    }

    function clock(h: int, m: int): string {
        return Qt.formatTime(new Date(2000, 0, 1, h, m), "hh:mm");
    }

    title: `${root.clock(root.hour, 0)} – ${root.clock((root.hour + 1) % 24, 0)}`
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        // The headline numbers
        Card {
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                Stat {
                    value: Usage.duration(root.totalSecs)
                    label: Tr.tr("Screen time this hour")
                }

                Stat {
                    value: root.hasMinutes ? Tr.tr("%1 of 60").arg(root.activeMinutes) : "–"
                    label: Tr.tr("Minutes in use")
                }

                Stat {
                    value: root.apps.length > 0 ? Usage.nameOf(root.apps[0].id) : "–"
                    label: Tr.tr("Used most")
                }
            }
        }

        // Minute by minute
        Card {
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: Tr.tr("Minute by minute")
                    font: Tokens.font.body.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.hasMinutes ? (root.peakMinute >= 0 ? Tr.tr("Busiest around %1").arg(root.clock(root.hour, root.peakMinute)) : "") : Tr.tr("Minutes are kept from now on; this hour was recorded before that")
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            UsageBars {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.large
                bars: root.minutes
                hour: root.hour
                accent: root.peakMinute
                // What a minute went on, under its time
                detailFor: i => Usage.minuteApps(root.hour, i).slice(0, 3).map(e => `${Usage.nameOf(e.id)} ${Usage.duration(e.value)}`).join("\n")
            }
        }

        // On what
        Card {
            SegmentedButtons {
                Layout.alignment: Qt.AlignHCenter
                value: root.view
                options: [
                    {
                        text: Tr.tr("Apps"),
                        value: "apps"
                    },
                    {
                        text: Tr.tr("Websites"),
                        value: "sites"
                    },
                    {
                        text: Tr.tr("Categories"),
                        value: "categories"
                    }
                ]
                onPicked: v => root.view = v
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.listed.length === 0
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("Nothing recorded in this hour")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }

            Repeater {
                model: Math.min(root.listed.length, 20)

                AppRow {
                    required property int index
                    readonly property var modelData: root.listed[index] ?? {
                        id: "",
                        value: 0
                    }

                    Layout.fillWidth: true
                    appId: root.view === "categories" ? "" : modelData.id
                    label: root.view === "categories" ? Usage.categoryName(modelData.id) : Usage.nameOf(modelData.id)
                    symbol: root.view === "categories" ? Usage.categoryIcon(modelData.id) : Usage.symbolOf(modelData.id)
                    fraction: modelData.value / Math.max(1, root.listed[0]?.value ?? 1)
                    detail: `${Usage.duration(modelData.value)} · ${Math.round(modelData.value / Math.max(1, root.totalSecs) * 100)}%`
                    clickable: root.view !== "categories" && !modelData.id.startsWith("__")
                    onActivated: {
                        root.nState.selectedUsage = modelData.id;
                        root.nState.openSubPage(1);
                    }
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
            Layout.fillWidth: true
            elide: Text.ElideRight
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
