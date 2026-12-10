pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

// NOTE(fork): how long the screen was in use today or this week, when, and on what: by app, by
// website, or by category, from what daemons/UsageTracker.qml records (Usage.qml reads it back).
// An app or a site opens its own page (UsageDetailPage.qml), and so does an hour of today, by
// double-clicking its bar (UsageHourPage.qml)
StyledRect {
    id: root

    // "day" or "week"
    property string range: "day"
    // "apps", "sites" or "categories"
    property string view: "apps"
    property bool showAll

    // Opens an app's or site's page
    signal opened(id: string)
    // Opens an hour of today's page
    signal hourOpened(hour: int)

    readonly property var apps: Usage.totals(root.range, "screen")
    readonly property var sites: Usage.totals(root.range, "sites")
    readonly property var categories: Usage.categoryTotals(root.range)
    readonly property var listed: root.view === "sites" ? root.sites : root.view === "categories" ? root.categories : root.apps
    readonly property real totalSecs: root.apps.reduce((a, e) => a + e.value, 0)

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2
    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

    onViewChanged: root.showAll = false
    onRangeChanged: root.showAll = false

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
                    text: Tr.tr("Screen time")
                    font: Tokens.font.body.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.totalSecs > 0 ? (root.range === "week" ? Tr.tr("%1 in all, about %2 a day").arg(Usage.duration(root.totalSecs)).arg(Usage.duration(root.totalSecs / 7)) : Tr.tr("%1 today").arg(Usage.duration(root.totalSecs))) : Tr.tr("Nothing recorded yet")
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

        // When: each hour of today, or each day of the week. An hour double-clicked opens its page
        UsageBars {
            Layout.fillWidth: true
            bars: Usage.bars(root.range)
            interactive: root.range === "day"
            onBarDoubleClicked: i => root.hourOpened(i)
        }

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
            wrapMode: Text.Wrap
            text: root.view === "sites" ? (GlobalConfig.general.screenTime.websites ? Tr.tr("No websites yet: these come from Firefox and browsers built on it") : Tr.tr("Website tracking is off")) : Tr.tr("Nothing recorded yet")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }

        // NOTE(fork): by count, so a new reading of the record keeps the rows (see UsageBars)
        Repeater {
            model: Math.min(root.listed.length, root.showAll ? 50 : 8)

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
                detail: root.view === "categories" ? `${Usage.duration(modelData.value)} · ${Math.round(modelData.value / Math.max(1, root.totalSecs) * 100)}%` : Usage.duration(modelData.value)
                clickable: root.view !== "categories" && !modelData.id.startsWith("__")
                onActivated: root.opened(modelData.id)
            }
        }

        TextButton {
            Layout.alignment: Qt.AlignHCenter
            visible: root.listed.length > 8
            type: TextButton.Text
            text: root.showAll ? Tr.tr("Show less") : Tr.tr("Show all %1").arg(root.listed.length)
            onClicked: root.showAll = !root.showAll
        }
    }
}
