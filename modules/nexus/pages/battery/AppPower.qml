pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// NOTE(fork): which apps the battery went on, today or this week, as a share of what was used on
// battery. Linux keeps no per-app power figures, so this is the tracker's estimate (see
// scripts/caelestia-usage-tracker.py): each app's CPU time, with the screen and the rest of the
// hardware put down to the app that was on screen
StyledRect {
    id: root

    // "day" or "week"
    property string range: "day"

    readonly property var apps: Usage.totals(root.range, "power")
    readonly property real totalWh: root.apps.reduce((a, e) => a + e.value, 0)
    readonly property real avgWatts: Usage.averageWatts(root.range)

    // Opens an app's page
    signal opened(id: string)

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2
    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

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
                    text: Tr.tr("Battery use by app")
                    font: Tokens.font.body.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: root.totalWh > 0 ? (root.avgWatts >= 0 ? Tr.tr("%1 Wh used on battery, %2 on average · each app's figure is its average draw while it was running").arg(root.totalWh.toFixed(1)).arg(Usage.formatWatts(root.avgWatts)) : Tr.tr("%1 Wh used on battery").arg(root.totalWh.toFixed(1))) : Tr.tr("Nothing yet: this fills in while running on battery")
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

        // NOTE(fork): by count, so a new reading of the record keeps the rows (see UsageBars)
        Repeater {
            id: powerRows

            readonly property var shown: root.apps.filter(e => e.value / Math.max(1e-9, root.totalWh) >= 0.005).slice(0, 10)

            model: powerRows.shown.length

            AppRow {
                required property int index
                readonly property var modelData: powerRows.shown[index] ?? {
                    id: "",
                    value: 0
                }

                Layout.fillWidth: true
                appId: modelData.id
                fraction: modelData.value / Math.max(1e-9, root.apps[0]?.value ?? 1)
                // Its average draw while it was running, then its share of everything used
                detail: {
                    const w = Usage.wattsFor(modelData.id, root.range);
                    const pct = `${Math.max(1, Math.round(modelData.value / root.totalWh * 100))}%`;
                    return w >= 0 ? `${Usage.formatWatts(w)} · ${pct}` : pct;
                }
                clickable: !modelData.id.startsWith("__")
                onActivated: root.opened(modelData.id)
            }
        }
    }
}
