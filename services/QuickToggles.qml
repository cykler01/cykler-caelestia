pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.utils

// NOTE(fork): the quick toggles the dashboard grid can hold, each with its name, icon, state, what
// switching it does, and the settings page a hold on it opens. They drive the same services as the
// utilities panel's toggles and the desktop toggles card, so all of them show each other's changes
Singleton {
    id: root

    readonly property list<string> ids: ["wifi", "bluetooth", "sound", "mic", "dnd", "awake", "game", "nightLight", "darkMode", "vpn"]

    function isOn(id: string): bool {
        switch (id) {
        case "wifi":
            return Nmcli.wifiEnabled;
        case "bluetooth":
            return Bluetooth.defaultAdapter?.enabled ?? false;
        case "sound":
            return !Audio.silent;
        case "mic":
            return !Audio.sourceMuted;
        case "dnd":
            return PersistentState.doNotDisturb;
        case "awake":
            return IdleInhibitor.active;
        case "game":
            return GameMode.enabled;
        case "nightLight":
            return HyprSunset.active;
        case "darkMode":
            return !Colours.currentLight;
        case "vpn":
            return VPN.connected;
        }
        return false;
    }

    // Nothing to switch: no Bluetooth adapter, no audio device, or no VPN set up
    function isAvailable(id: string): bool {
        switch (id) {
        case "bluetooth":
            return !!Bluetooth.defaultAdapter;
        case "sound":
            return !!Audio.sink?.audio;
        case "mic":
            return !!Audio.source?.audio;
        case "nightLight":
            return HyprSunset.available;
        case "vpn":
            return GlobalConfig.utilities.vpn.selectedProvider.length > 0 && !VPN.connecting && !VPN.disconnecting;
        }
        return true;
    }

    function toggle(id: string): void {
        switch (id) {
        case "wifi":
            Nmcli.toggleWifi();
            break;
        case "bluetooth":
            {
                const adapter = Bluetooth.defaultAdapter;
                if (adapter)
                    adapter.enabled = !adapter.enabled;
                break;
            }
        case "sound":
            Audio.toggleMuted();
            break;
        case "mic":
            {
                const audio = Audio.source?.audio;
                if (audio)
                    audio.muted = !audio.muted;
                break;
            }
        case "dnd":
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
            break;
        case "awake":
            IdleInhibitor.mode = IdleInhibitor.active ? IdleInhibitor.off : IdleInhibitor.preventLockAndSleepMode;
            break;
        case "game":
            GameMode.enabled = !GameMode.enabled;
            break;
        case "nightLight":
            HyprSunset.toggle();
            break;
        case "darkMode":
            Colours.setMode(Colours.currentLight ? "dark" : "light");
            break;
        case "vpn":
            VPN.toggle();
            break;
        }
    }

    function icon(id: string): string {
        const on = root.isOn(id);
        switch (id) {
        case "wifi":
            return on ? "wifi" : "wifi_off";
        case "bluetooth":
            return on ? "bluetooth" : "bluetooth_disabled";
        case "sound":
            return on ? "volume_up" : "volume_off";
        case "mic":
            return on ? "mic" : "mic_off";
        case "dnd":
            return "do_not_disturb_on";
        case "awake":
            return "coffee";
        case "game":
            return "sports_esports";
        case "nightLight":
            return "bedtime";
        case "darkMode":
            return on ? "dark_mode" : "light_mode";
        case "vpn":
            return "vpn_key";
        }
        return "toggle_on";
    }

    function name(id: string): string {
        switch (id) {
        case "wifi":
            return Tr.tr("Wi-Fi");
        case "bluetooth":
            return Tr.tr("Bluetooth");
        case "sound":
            return Tr.tr("Sound");
        case "mic":
            return Tr.tr("Microphone");
        case "dnd":
            return Tr.tr("Do not disturb");
        case "awake":
            return Tr.trCtx("Keep awake", "idle inhibitor");
        case "game":
            return Tr.tr("Game mode");
        case "nightLight":
            return Tr.tr("Night light");
        case "darkMode":
            return Tr.tr("Dark mode");
        case "vpn":
            return Tr.tr("VPN");
        }
        return id;
    }

    // What a wide tile says under the name: the network or the level where there is one
    function status(id: string): string {
        if (!root.isAvailable(id) && id !== "vpn")
            return Tr.tr("Unavailable");
        const on = root.isOn(id);
        if (id === "wifi" && on && Nmcli.active)
            return Nmcli.active.ssid;
        if (id === "bluetooth" && on) {
            const connected = [...Bluetooth.devices.values].filter(d => d.state === BluetoothDeviceState.Connected).length;
            // TRANSLATORS: %1 = how many Bluetooth devices are connected
            return connected > 0 ? Tr.tr("%1 connected").arg(connected) : Tr.tr("On");
        }
        if (id === "sound")
            return on ? Strings.percentOne(Audio.volume) : Tr.tr("Muted");
        if (id === "mic")
            return on ? Strings.percentOne(Audio.sourceVolume) : Tr.tr("Muted");
        return on ? Tr.tr("On") : Tr.tr("Off");
    }

    // The Nexus page a hold on the toggle opens
    function detailPage(id: string): string {
        switch (id) {
        case "wifi":
        case "vpn":
            return "network";
        case "bluetooth":
            return "bluetooth";
        case "sound":
        case "mic":
            return "audio";
        case "dnd":
            return "services";
        case "awake":
        case "game":
            return "power";
        }
        return "";
    }
}
