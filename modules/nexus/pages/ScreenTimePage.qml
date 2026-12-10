pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common
import qs.modules.nexus.pages.battery

// NOTE(fork): screen time, and which apps the battery went on, on a page of their own (both are
// recorded by daemons/UsageTracker.qml). An app or website opens its own page (UsageDetailPage), and
// an hour of today its own (UsageHourPage)
PageBase {
    id: root

    // Asks twice before wiping the record: the first press arms it for a few seconds
    property bool confirmClear

    function open(id: string): void {
        root.nState.selectedUsage = id;
        root.nState.openSubPage(1);
    }

    title: Tr.tr("Screen time")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        ScreenTime {
            visible: GlobalConfig.general.screenTime.enabled || Object.keys(Usage.days).length > 0
            onHourOpened: hour => {
                root.nState.selectedUsageHour = hour;
                root.nState.openSubPage(2);
            }
            onOpened: id => root.open(id)
        }

        AppPower {
            visible: UPower.displayDevice.isLaptopBattery && (GlobalConfig.general.screenTime.enabled || Object.keys(Usage.days).length > 0)
            onOpened: id => root.open(id)
        }

        SectionHeader {
            text: Tr.tr("Tracking")
        }

        ToggleRow {
            // SEARCH: screen time usage tracking record off disable
            first: true
            text: Tr.tr("Record screen time")
            subtext: Tr.tr("Keep track of the time spent in each app, and battery use per app. Off, nothing is recorded")
            checked: GlobalConfig.general.screenTime.enabled
            onToggled: GlobalConfig.general.screenTime.enabled = checked
        }

        ToggleRow {
            // SEARCH: websites sites domains browser firefox history
            text: Tr.tr("Record websites")
            subtext: Tr.tr("Also note which website a Firefox-based browser is on, by domain only (github.com, not the page)")
            enabled: GlobalConfig.general.screenTime.enabled
            checked: GlobalConfig.general.screenTime.websites
            onToggled: GlobalConfig.general.screenTime.websites = checked
        }

        RowButton {
            last: true
            icon: "delete"
            text: root.confirmClear ? Tr.tr("Press again to clear") : Tr.tr("Clear history")
            subtext: Tr.tr("Forget everything recorded so far")
            onClicked: {
                if (!root.confirmClear) {
                    root.confirmClear = true;
                    disarm.restart();
                    return;
                }
                root.confirmClear = false;
                Usage.clear();
            }

            Timer {
                id: disarm

                interval: 4000
                onTriggered: root.confirmClear = false
            }
        }
    }
}
