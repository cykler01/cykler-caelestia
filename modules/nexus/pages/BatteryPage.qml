pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common
import qs.modules.nexus.pages.battery

PageBase {
    id: root

    // NOTE(fork): thresholds are a QVariantList in config, mirrored into a local
    // JS model for editing and written back on every change
    property list<var> thresholds: [...GlobalConfig.general.battery.powerManagement.thresholds]
    readonly property var pm: GlobalConfig.general.battery.powerManagement
    // No battery (a desktop PC): everything plug/unplug/threshold-driven is meaningless, since
    // those events never happen - only a plain profile picker and what each profile does apply
    readonly property bool hasBattery: UPower.displayDevice.isLaptopBattery
    // Which profile's behaviour the tabbed card is editing
    property string behaviourTab: "powerSaver"

    function idleKind(entry: var): string {
        const action = entry.idleAction;
        if (action === "lock")
            return "lock";
        if (action === "dpms off")
            return "display";
        if (String(action).toLowerCase().includes("suspend") || String(action).toLowerCase().includes("hibernate"))
            return "sleep";
        return "";
    }

    function idleTimeout(kind: string): int {
        const entry = GlobalConfig.general.idle.timeouts.find(e => root.idleKind(e) === kind);
        return !entry || entry.enabled === false ? 0 : entry.timeout;
    }

    function setIdleTimeout(kind: string, seconds: int): void {
        const list = GlobalConfig.general.idle.timeouts.map(e => Object.assign({}, e));
        const entry = list.find(e => root.idleKind(e) === kind);
        if (entry) {
            entry.enabled = seconds > 0;
            if (seconds > 0)
                entry.timeout = seconds;
        } else if (seconds > 0) {
            const defaults = {
                lock: {
                    idleAction: "lock"
                },
                display: {
                    idleAction: "dpms off",
                    returnAction: "dpms on"
                },
                sleep: {
                    idleAction: ["suspendThenHibernate"]
                }
            };
            list.push(Object.assign({
                timeout: seconds
            }, defaults[kind]));
        }
        GlobalConfig.general.idle.timeouts = list;
    }

    function saveThresholds(): void {
        GlobalConfig.general.battery.powerManagement.thresholds = root.thresholds;
    }

    title: Tr.tr("Power & battery")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        PowerStatusCard {}

        BatteryHistory {
            Layout.topMargin: Tokens.spacing.small
            visible: root.hasBattery
        }

        // NOTE(fork): charge limit. Only laptops whose firmware exposes a threshold file get this
        // section; nothing else can stop the charge (services/ChargeLimit.qml)
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery && ChargeLimit.supported
            spacing: Tokens.spacing.extraSmall / 2

            SectionHeader {
                text: Tr.tr("Charging")
            }

            ToggleRow {
                first: true
                text: Tr.tr("Limit the charge level")
                subtext: Tr.tr("Stop charging at the level below, to keep the battery healthy. The laptop's firmware must allow it")
                checked: ChargeLimit.enabled
                onToggled: ChargeLimit.setEnabled(checked)
            }

            StepperRow {
                last: true
                label: Tr.tr("Charge limit")
                // TRANSLATORS: % is the percent unit, leave it untranslated
                subtext: Tr.tr("Charging stops at this percentage (%)")
                value: ChargeLimit.limit
                from: 50
                to: 100
                stepSize: 5
                enabled: ChargeLimit.enabled
                onMoved: v => ChargeLimit.setLimit(Math.round(v))
            }
        }

        // General
        SectionHeader {
            text: Tr.tr("Power management")
        }

        NavRow {
            first: true
            last: !root.hasBattery
            icon: "notifications"
            text: Tr.tr("Notify when settings change")
            subtext: Tr.tr("Toast events, in Notifications settings")
            onClicked: root.nState.currentPageIdx = PageRegistry.indexOfKey("services")
        }

        // Plug/unplug/threshold-driven automation needs a battery to ever trigger at all
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery
            spacing: Tokens.spacing.extraSmall / 2

            ToggleRow {
                last: true
                // SEARCH: profile performance balanced saver
                text: Tr.tr("Automatic power management")
                subtext: Tr.tr("Switch profile when plugging in, unplugging or running low")
                checked: root.pm.enabled
                onToggled: root.pm.enabled = checked
            }

            // Independent of automatic power management: warns, then unloads the whole shell to save what is left
            SectionHeader {
                text: Tr.tr("Critical battery")
            }

            ToggleRow {
                first: true
                text: Tr.tr("Unload the shell at a critical level")
                subtext: Tr.tr("Warn, then shut the shell down (caelestia shell -k) to stop it using power. Plugging in cancels it")
                checked: GlobalConfig.general.battery.powerManagement.shellShutdown.enabled
                onToggled: GlobalConfig.general.battery.powerManagement.shellShutdown.enabled = checked
            }

            StepperRow {
                // SEARCH: low battery percentage shutdown
                label: Tr.tr("Critical level")
                // TRANSLATORS: % is the percent unit, leave it untranslated
                subtext: Tr.tr("Battery percentage at or below which the countdown starts (%)")
                value: GlobalConfig.general.battery.powerManagement.shellShutdown.level
                from: 1
                to: 30
                stepSize: 1
                onMoved: v => GlobalConfig.general.battery.powerManagement.shellShutdown.level = Math.round(v)
            }

            StepperRow {
                last: true
                label: Tr.tr("Warning time")
                // TRANSLATORS: s is the seconds unit, leave it untranslated
                subtext: Tr.tr("Seconds between the warning and the shell unloading (s)")
                value: GlobalConfig.general.battery.powerManagement.shellShutdown.delay
                from: 10
                to: 300
                stepSize: 10
                onMoved: v => GlobalConfig.general.battery.powerManagement.shellShutdown.delay = Math.round(v)
            }
        }

        // Everything in this block needs a battery, and only runs with automatic power
        // management on - the profile behaviours further down apply regardless of either
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.hasBattery
            spacing: Tokens.spacing.extraSmall / 2
            enabled: root.pm.enabled
            opacity: enabled ? 1 : 0.5

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            // Which profile plugging in and unplugging switch to: just the profile, what it does is
            // in Profile behaviours below
            SectionHeader {
                text: Tr.tr("Plugging in and out")
            }

            PowerProfileSelector {
                first: true
                label: Tr.tr("Profile when plugged in")
                subtext: Tr.tr("Previous goes back to the profile from before unplugging")
                showRestore: true
                showUnchanged: true
                value: root.pm.onCharging.setPowerProfile
                onProfileChanged: v => root.pm.onCharging.setPowerProfile = v
            }

            PowerProfileSelector {
                label: Tr.tr("Profile on battery")
                subtext: Tr.tr("Keep current leaves whatever profile is already active alone, rather than switching it")
                showUnchanged: true
                value: root.pm.onUnplugged.setPowerProfile === "restore" ? "" : root.pm.onUnplugged.setPowerProfile
                onProfileChanged: v => root.pm.onUnplugged.setPowerProfile = v
            }

            ToggleRow {
                last: true
                text: Tr.tr("Use battery level thresholds")
                subtext: Tr.tr("Also apply the threshold actions below as the battery drains")
                checked: root.pm.onUnplugged.evaluateThresholds
                onToggled: root.pm.onUnplugged.evaluateThresholds = checked
            }

            // Thresholds
            SectionHeader {
                text: Tr.tr("Battery level thresholds")
            }

            StyledText {
                Layout.fillWidth: true
                Layout.bottomMargin: Tokens.spacing.small
                text: Tr.tr("Actions applied automatically when the battery falls below a level, while on battery power")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            Repeater {
                model: root.thresholds

                ThresholdCard {
                    first: index === 0

                    onThresholdChanged: newData => {
                        const thresholds = [...root.thresholds];
                        thresholds[index] = newData;
                        root.thresholds = thresholds;
                        root.saveThresholds();
                    }
                    onRemoveRequested: {
                        const thresholds = [...root.thresholds];
                        thresholds.splice(index, 1);
                        root.thresholds = thresholds;
                        root.saveThresholds();
                    }
                }
            }

            AddThresholdButton {
                first: root.thresholds.length === 0
                last: true

                onClicked: {
                    const thresholds = [...root.thresholds,
                        {
                            level: 50,
                            setPowerProfile: "",
                            setRefreshRate: "auto",
                            disableAnimations: "",
                            disableBlur: "",
                            disableRounding: "",
                            disableShadows: ""
                        }
                    ];
                    root.thresholds = thresholds;
                    root.saveThresholds();
                }
            }
        }

        // NOTE(fork): what the shell stops running to save power, in one place: on battery, and
        // whenever Power Saver is on (picked by hand or switched to automatically, even with
        // automatic power management off)
        SectionHeader {
            text: Tr.tr("Saving power")
        }

        ToggleRow {
            visible: root.hasBattery
            first: true
            text: Tr.tr("Keep the notch visualiser moving on battery")
            subtext: Tr.tr("Off, the bars beside the track only move for a moment after it changes, then rest as dots")
            checked: root.pm.notchVisualiserOnBattery
            onToggled: root.pm.notchVisualiserOnBattery = checked
        }

        ToggleRow {
            first: !root.hasBattery
            text: Tr.tr("Pause the performance graph in Power Saver")
            subtext: Tr.tr("Stop recording usage history; the dashboard shows the original cards")
            checked: root.pm.pauseGraphInPowerSaver
            onToggled: root.pm.pauseGraphInPowerSaver = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Pause visualisers and live wallpaper in Power Saver")
            subtext: Tr.tr("Stop audio capture for the visualisers and freeze animated wallpapers")
            checked: root.pm.pauseVisualisersInPowerSaver
            onToggled: root.pm.pauseVisualisersInPowerSaver = checked
        }

        // Power profile behaviours: always available, battery or not, automatic management on
        // or off - this is what a manual switch (the card up top) applies too
        SectionHeader {
            text: Tr.tr("Profile behaviours")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: root.hasBattery ? Tr.tr("Applied whenever a profile is switched to, manually or automatically. The plugged in, battery and threshold settings above take priority over these") : Tr.tr("Applied whenever a profile is switched to, from the card at the top of this page")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        SegmentedButtons {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            fillWidth: true
            value: root.behaviourTab
            options: [
                {
                    text: Tr.tr("Power Saver"),
                    icon: "energy_savings_leaf",
                    value: "powerSaver"
                },
                {
                    text: Tr.tr("Balanced"),
                    icon: "balance",
                    value: "balanced"
                },
                {
                    text: Tr.tr("Performance"),
                    icon: "speed",
                    value: "performance"
                }
            ]
            onPicked: v => root.behaviourTab = v
        }

        RefreshRateSelector {
            first: true
            label: Tr.tr("Refresh rate")
            showRestore: true
            showUnchanged: true
            value: root.pm.profileBehaviors[root.behaviourTab].setRefreshRate
            onRateChanged: v => root.pm.profileBehaviors[root.behaviourTab].setRefreshRate = v
        }

        EffectRows {
            target: root.pm.profileBehaviors[root.behaviourTab]
            lastRow: true
        }

        // Screen & lock
        SectionHeader {
            text: Tr.tr("Screen & lock")
        }

        IdleTimeline {
            first: true
            lockMins: Math.round(root.idleTimeout("lock") / 60)
            displayMins: Math.round(root.idleTimeout("display") / 60)
            sleepMins: Math.round(root.idleTimeout("sleep") / 60)
            onChanged: (kind, minutes) => root.setIdleTimeout(kind, minutes * 60)
        }

        ToggleRow {
            last: true
            // SEARCH: caffeine idle inhibit stay awake
            text: Tr.tr("Keep awake")
            subtext: Tr.tr("Hold off all three for now, the same as the toggle in the utilities panel")
            checked: IdleInhibitor.enabled
            onToggled: IdleInhibitor.mode = checked ? IdleInhibitor.preventLockAndSleepMode : IdleInhibitor.off
        }

        Item {
            Layout.fillHeight: true
            Layout.fillWidth: true
        }
    }

    // The four visual effect rows shared by the plug states and profile behaviours
    component EffectRows: ColumnLayout {
        id: effects

        required property var target
        property bool lastRow

        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall / 2

        TriStateRow {
            label: Tr.tr("Animations")
            value: effects.target.disableAnimations
            onTriStateValueChanged: v => effects.target.disableAnimations = v
        }

        TriStateRow {
            label: Tr.tr("Blur")
            value: effects.target.disableBlur
            onTriStateValueChanged: v => effects.target.disableBlur = v
        }

        TriStateRow {
            label: Tr.tr("Rounding")
            value: effects.target.disableRounding
            onTriStateValueChanged: v => effects.target.disableRounding = v
        }

        TriStateRow {
            last: effects.lastRow
            label: Tr.tr("Shadows")
            value: effects.target.disableShadows
            onTriStateValueChanged: v => effects.target.disableShadows = v
        }
    }
}
