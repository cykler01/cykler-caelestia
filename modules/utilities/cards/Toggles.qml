pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.bar.popouts as BarPopouts
import "../../../utils/toggleRows.js" as ToggleRows

StyledRect {
    id: root

    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts

    readonly property var quickToggles: {
        const seenIds = new Set();

        return Config.utilities.quickToggles.values.filter(item => {
            if (!item.enabled || seenIds.has(item.id))
                return false;

            // TODO: hide wallpaper playing toggle if wallpaper is live

            if (item.id === "vpn")
                return GlobalConfig.utilities.vpn.selectedProvider.length > 0;

            seenIds.add(item.id);
            return true;
        });
    }
    readonly property int columns: Math.max(1, Config.utilities.cards.toggleColumns)
    readonly property var rows: ToggleRows.pack(quickToggles, columns)

    implicitHeight: layout.implicitHeight + Tokens.padding.extraLargeIncreased

    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        StyledText {
            text: Tr.tr("Quick toggles")
            font: Tokens.font.body.medium
        }

        Repeater {
            model: root.rows

            QuickToggleRow {
                required property var modelData

                model: modelData
            }
        }
    }

    component QuickToggleRow: ButtonRow {
        property alias model: repeater.model

        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Repeater {
            id: repeater

            delegate: DelegateChooser {
                role: "id"

                DelegateChoice {
                    roleValue: "wifi"
                    delegate: Toggle {
                        icon: "wifi"
                        checked: Nmcli.wifiEnabled
                        onClicked: Nmcli.toggleWifi()
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: Toggle {
                        icon: "bluetooth"
                        checked: Bluetooth.defaultAdapter?.enabled ?? false
                        onClicked: {
                            const adapter = Bluetooth.defaultAdapter;
                            if (adapter)
                                adapter.enabled = !adapter.enabled;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "mic"
                    delegate: Toggle {
                        icon: "mic"
                        checked: !Audio.sourceMuted
                        onClicked: {
                            const audio = Audio.source?.audio;
                            if (audio)
                                audio.muted = !audio.muted;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "timer"
                    delegate: Toggle {
                        icon: "timer"
                        // Not a switch: pressing it opens the panel the clocks are set in, and it stays lit while
                        // that panel is open or either of them has something to show. Pressing it is not what makes `checked`
                        // true, so it must not light up on the press and wait for a change that never comes
                        // (see optimistic in ButtonBase) - that left it lit with no timer behind it, and dark with one
                        checked: CountdownTimer.active || Stopwatch.active || (root.screenState.sidebar && root.screenState.timerPane)
                        optimistic: false
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: {
                            root.screenState.timerPane = true;
                            root.screenState.sidebar = true;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "settings"
                    delegate: Toggle {
                        icon: "settings"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            WindowFactory.create();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "lock"
                    delegate: Toggle {
                        icon: "lock"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            ShellState.lockSession();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "gameMode"
                    delegate: Toggle {
                        icon: "gamepad"
                        // NOTE(fork): game mode is the fork's persistent GameMode service, not upstream's
                        // RuntimeState.gameMode, so that it survives restarts as it did before
                        checked: GameMode.enabled
                        onClicked: GameMode.enabled = !GameMode.enabled
                    }
                }
                DelegateChoice {
                    roleValue: "keepAwake"
                    delegate: CaffeineButton {}
                }
                DelegateChoice {
                    roleValue: "wallpaperPlaying"
                    delegate: Toggle {
                        icon: "smart_display"
                        checked: PersistentState.wallpaperPlaying
                        onClicked: PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying
                    }
                }
                DelegateChoice {
                    roleValue: "dnd"
                    delegate: Toggle {
                        icon: "notifications_off"
                        checked: PersistentState.doNotDisturb
                        onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
                    }
                }
                DelegateChoice {
                    roleValue: "vpn"
                    delegate: Toggle {
                        icon: "vpn_key"
                        checked: VPN.connected && VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        enabled: !VPN.connecting && !VPN.disconnecting
                        isToggle: VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: VPN.toggle()
                    }
                }
            }
        }
    }

    component Toggle: IconButton {
        required property var modelData

        fillWeight: ToggleRows.spanOf(modelData, root.columns)
        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        fillWidth: true
        isToggle: true
        isRound: true
        shapeMorph: true
    }

    // The coffee button. Each press holds off the lock and sleep for longer - 5, 10 and 30 minutes, then an hour -
    // and the press after the last switches it off. The time left sits next to the cup while it runs, so a second
    // press does not leave you guessing what was set
    component CaffeineButton: IconTextButton {
        required property var modelData

        readonly property bool active: IdleInhibitor.caffeineActive

        fillWeight: ToggleRows.spanOf(modelData, root.columns)
        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        fillWidth: true
        isToggle: true
        isRound: true
        shapeMorph: true
        // Every press changes what the label says, so there is no state to flip ahead of the service: the button
        // shows what is actually running (the same reason the timer button turns optimism off)
        optimistic: false
        icon: "coffee"
        label.visible: active
        text: active ? Tr.tr("%1m").arg(IdleInhibitor.caffeineRemainingMins) : ""
        checked: active
        onClicked: IdleInhibitor.cycleCaffeine()
    }
}
