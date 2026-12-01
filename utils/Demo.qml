pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Stand-ins for filming the shell without showing where it is: the Wi-Fi network's name, the
// weather's town, and the networks and devices on Nexus's nearby map. Only what is shown changes; nothing is written anywhere, and the real
// values come straight back when it is off. (For the calendar, see scripts/calendar-demo.py,
// which swaps the real calendars for a demo one in GNOME Calendar itself.)
//
// Starts on with CAELESTIA_DEMO=1 in the shell's environment, and toggles while running:
//
//   caelestia shell demo toggle      (or: qs -c caelestia ipc call demo toggle)
Singleton {
    id: root

    property bool on: Quickshell.env("CAELESTIA_DEMO") === "1"

    readonly property string city: "Reykjavík"
    readonly property string wifiName: "ubiquity"

    // The real network name, or its stand-in while the demo is on
    function ssid(real: string): string {
        return on && real ? wifiName : real;
    }

    // ---- The nearby map (modules/nexus/common/NearbyMap.qml) ----------------------------------
    //
    // Made-up networks and devices in the shapes the map reads off Nmcli and Quickshell.Bluetooth.
    // Plain objects, so a change replaces the list rather than editing one in place. Every few
    // seconds a "scan" nudges the signals and lets a couple of passers-by come and go. BSSIDs and
    // addresses are locally administered (02:...), so they cannot belong to anything real.

    // [{ ssid, bssid, strength, frequency, security, isSecure, active }]
    property var wifiNets: []
    property list<string> savedWifi: []
    // [{ address, name, deviceName, icon, connected, paired, trusted, pairing, battery, batteryAvailable }]
    property var btDevices: []
    property bool scanning

    readonly property var baseWifi: [
        ["ubiquity", 5180, "WPA2", 84],
        ["Hearth", 2437, "WPA2", 70],
        ["Kestrel 6E", 6115, "WPA3", 63],
        ["NETGEAR-Ember", 5745, "WPA2 WPA3", 56],
        ["Juniper-Guest", 2412, "", 49],
        ["Cobalt", 5500, "WPA2", 44],
        ["Moonbeam", 2462, "WPA2", 38],
        ["Orchard Lane", 5220, "WPA2", 33],
        ["Printer-Setup-4F", 2437, "", 24],
        ["Library Guest", 2412, "", 18]
    ]
    // Come and go between scans
    readonly property var passingWifi: [["Driftwood Hotspot", 2437, "WPA2", 29], ["Tram-WiFi", 2412, "", 21]]

    readonly property var baseBt: [
        ["Pixel Buds Pro", "audio-headphones", true, 0.72],
        ["MX Master 3S", "input-mouse", true, 0.9],
        ["Living Room TV", "video-display", false, 0],
        ["Soundcore Motion+", "audio-speaker", false, 0],
        ["Keychron K2", "input-keyboard", false, 0],
        ["Galaxy Watch6", "phone", false, 0]
    ]
    readonly property var passingBt: [["Jordan's Phone", "phone", false, 0], ["Bose QC45", "audio-headphones", false, 0]]

    function fakeMac(s: string): string {
        let h = 2166136261;
        for (let i = 0; i < s.length; i++)
            h = Math.imul(h ^ s.charCodeAt(i), 16777619);
        const bytes = [2];
        for (let i = 0; i < 5; i++) {
            h = Math.imul(h ^ (h >>> 13), 2654435761);
            bytes.push((h >>> 8) & 0xff);
        }
        return bytes.map(b => b.toString(16).padStart(2, "0").toUpperCase()).join(":");
    }

    function makeNet(n: var, active: bool): var {
        return {
            ssid: n[0],
            bssid: fakeMac(n[0]),
            frequency: n[1],
            security: n[2],
            isSecure: n[2].length > 0,
            strength: n[3],
            active
        };
    }

    function makeDev(d: var): var {
        return {
            address: fakeMac(d[0]),
            name: d[0],
            deviceName: d[0],
            icon: d[1],
            connected: d[2],
            paired: d[2],
            trusted: d[2],
            pairing: false,
            battery: d[3],
            batteryAvailable: d[2]
        };
    }

    function reset(): void {
        wifiNets = baseWifi.map((n, i) => makeNet(n, i === 0));
        savedWifi = ["ubiquity", "Hearth", "Library Guest"];
        btDevices = baseBt.map(makeDev);
    }

    // A scan: signals drift a little, and the passers-by may have moved on or turned up
    function rescan(): void {
        scanning = true;
        scanEnd.restart();
        const jitter = s => Math.max(5, Math.min(99, s + Math.round((Math.random() - 0.5) * 10)));
        const nets = wifiNets.filter(n => !passingWifi.some(p => p[0] === n.ssid) || Math.random() < 0.6).map(n => Object.assign({}, n, {
                strength: jitter(n.strength)
            }));
        for (const p of passingWifi)
            if (!nets.some(n => n.ssid === p[0]) && Math.random() < 0.35)
                nets.push(makeNet(p, false));
        wifiNets = nets;
        const devs = btDevices.filter(d => d.paired || !passingBt.some(p => p[0] === d.name) || Math.random() < 0.6);
        for (const p of passingBt)
            if (!devs.some(d => d.name === p[0]) && Math.random() < 0.35)
                devs.push(makeDev(p));
        btDevices = devs;
    }

    function connectWifi(ssid: string): void {
        wifiNets = wifiNets.map(n => Object.assign({}, n, {
                active: n.ssid === ssid
            }));
        if (!savedWifi.includes(ssid))
            savedWifi = [...savedWifi, ssid];
    }

    function disconnectWifi(): void {
        wifiNets = wifiNets.map(n => Object.assign({}, n, {
                active: false
            }));
    }

    function forgetWifi(ssid: string): void {
        savedWifi = savedWifi.filter(s => s !== ssid);
        wifiNets = wifiNets.map(n => n.ssid === ssid ? Object.assign({}, n, {
                active: false
            }) : n);
    }

    function setDevice(address: string, changes: var): void {
        btDevices = btDevices.map(d => d.address === address ? Object.assign({}, d, changes) : d);
    }

    // Pairing takes a moment, then the device is paired, trusted and connected
    function pairDevice(address: string): void {
        setDevice(address, {
            pairing: true
        });
        pairTimer.pending = [...pairTimer.pending, address];
        pairTimer.restart();
    }

    function toggleDevice(address: string): void {
        const d = btDevices.find(x => x.address === address);
        if (!d)
            return;
        if (!d.paired)
            pairDevice(address);
        else
            setDevice(address, {
                connected: !d.connected,
                batteryAvailable: !d.connected,
                battery: d.battery || 0.64
            });
    }

    function forgetDevice(address: string): void {
        setDevice(address, {
            paired: false,
            trusted: false,
            connected: false,
            batteryAvailable: false
        });
    }

    onOnChanged: {
        if (on)
            reset();
    }
    Component.onCompleted: {
        if (on)
            reset();
    }

    Timer {
        id: scanEnd

        interval: 2500
        onTriggered: root.scanning = false
    }

    Timer {
        id: pairTimer

        property var pending: []

        interval: 1800
        onTriggered: {
            for (const a of pending)
                root.setDevice(a, {
                    pairing: false,
                    paired: true,
                    trusted: true,
                    connected: true,
                    batteryAvailable: true,
                    battery: 0.81
                });
            pending = [];
        }
    }

    // The passers-by keep moving while nobody presses rescan
    Timer {
        running: root.on
        repeat: true
        interval: 9000
        onTriggered: root.rescan()
    }

    IpcHandler {
        target: "demo"

        function toggle(): void {
            root.on = !root.on;
        }

        function enable(): void {
            root.on = true;
        }

        function disable(): void {
            root.on = false;
        }

        function status(): bool {
            return root.on;
        }
    }
}
