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
    // NOTE(fork): the websites under the category each is in, the categories largest first: a
    // header for each ({ header: true, id: category, value }) and its sites after it
    readonly property real siteSecs: root.sites.reduce((a, e) => a + e.value, 0)
    readonly property var siteRows: {
        const groups = {};
        for (const e of root.sites) {
            const cat = Usage.categoryOf(e.id);
            (groups[cat] = groups[cat] ?? {
                    id: cat,
                    value: 0,
                    sites: []
                }).sites.push(e);
            groups[cat].value += e.value;
        }
        const out = [];
        for (const g of Object.values(groups).sort((a, b) => b.value - a.value)) {
            out.push({
                header: true,
                id: g.id,
                value: g.value
            });
            for (const e of g.sites)
                out.push(e);
        }
        return out;
    }
    readonly property var listed: root.view === "sites" ? root.siteRows : root.view === "categories" ? root.categories : root.apps
    // How many rows show before "Show all", never ending on a category's header with none of its
    // websites under it
    readonly property int shownCount: {
        let n = Math.min(root.listed.length, root.view === "sites" ? 14 : 8);
        while (n > 0 && root.listed[n - 1]?.header)
            n--;
        return n;
    }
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
            model: Math.min(root.listed.length, root.showAll ? 80 : root.shownCount)

            ColumnLayout {
                id: entry

                required property int index
                readonly property var modelData: root.listed[index] ?? {
                    id: "",
                    value: 0
                }
                readonly property bool header: modelData.header ?? false

                Layout.fillWidth: true
                spacing: 0

                // A category's name over its websites, with its colour, its total and its share
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: entry.index > 0 ? Tokens.spacing.medium : 0
                    visible: entry.header
                    spacing: Tokens.spacing.small

                    StyledRect {
                        implicitWidth: 10
                        implicitHeight: 10
                        radius: 5
                        color: Usage.categoryColour(entry.modelData.id)
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Usage.categoryName(entry.modelData.id)
                        elide: Text.ElideRight
                        font: Tokens.font.label.large
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    StyledText {
                        text: `${Usage.duration(entry.modelData.value)} · ${Math.round(entry.modelData.value / Math.max(1, root.siteSecs) * 100)}%`
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.medium
                    }
                }

                AppRow {
                    Layout.fillWidth: true
                    visible: !entry.header
                    appId: root.view === "categories" || entry.header ? "" : entry.modelData.id
                    label: root.view === "categories" || entry.header ? Usage.categoryName(entry.modelData.id) : Usage.nameOf(entry.modelData.id)
                    symbol: root.view === "categories" || entry.header ? Usage.categoryIcon(entry.modelData.id) : Usage.symbolOf(entry.modelData.id)
                    // Websites against the largest website, not against their category's header
                    fraction: entry.modelData.value / Math.max(1, root.view === "sites" ? (root.sites[0]?.value ?? 1) : (root.listed[0]?.value ?? 1))
                    detail: root.view === "categories" ? `${Usage.duration(entry.modelData.value)} · ${Math.round(entry.modelData.value / Math.max(1, root.totalSecs) * 100)}%` : Usage.duration(entry.modelData.value)
                    subtext: root.view === "sites" && !entry.header ? Usage.whenText(entry.modelData.id, root.range) : ""
                    clickable: root.view !== "categories" && !entry.header && !entry.modelData.id.startsWith("__")
                    onActivated: root.opened(entry.modelData.id)
                }
            }
        }

        TextButton {
            Layout.alignment: Qt.AlignHCenter
            visible: root.listed.length > root.shownCount
            type: TextButton.Text
            text: root.showAll ? Tr.tr("Show less") : Tr.tr("Show all %1").arg(root.listed.length)
            onClicked: root.showAll = !root.showAll
        }
    }
}
