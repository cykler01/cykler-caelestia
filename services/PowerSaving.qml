pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import qs.services

// Shell features to pause while the machine should be left alone, so saving power and gaming get
// more than a slower CPU governor. Controlled from Power & battery > Power Saver; game mode asks
// for the same quiet shell from the utilities panel.
Singleton {
    id: root

    readonly property var pm: GlobalConfig.general.battery.powerManagement
    // Unplugged. One place for the whole shell to ask, so the decorative-motion rules all agree.
    readonly property bool onBattery: UPower.onBattery
    readonly property bool powerSaver: PowerProfiles.profile === PowerProfile.PowerSaver
    // Game mode is the shell's own switch rather than a power profile, so it gets the same savings
    // whether the machine is charging or not
    readonly property bool gameMode: GameMode.enabled

    // Stops the performance graph's background recording; the dashboard shows the original cards
    readonly property bool pauseGraph: root.gameMode || (root.powerSaver && root.pm.pauseGraphInPowerSaver)
    // Stops audio capture for the notch, dashboard and wallpaper visualisers
    readonly property bool pauseVisualisers: root.gameMode || (root.powerSaver && root.pm.pauseVisualisersInPowerSaver)
    // A live wallpaper is a full-screen video loop, so it goes with the visualisers
    readonly property bool pauseWallpaper: root.gameMode || (root.powerSaver && root.pm.pauseVisualisersInPowerSaver)

    // The visual effects the current power settings (Power & battery > plug state, profile, thresholds) have
    // switched off. BatteryMonitor sets these along with the matching Hyprland options, and the shell's own
    // animations, blur and shadows follow them, so a "no blur / no animations" battery setting also applies to the
    // shell and not just to windows. Rounding is deliberately not among them: it only ever affects windows. Game
    // mode switches them all off on top, since effects behind a game are only GPU time nobody sees. Everything
    // defaults to on.
    property bool batteryAnimations: true
    property bool batteryBlur: true
    property bool batteryShadows: true

    readonly property bool animations: root.batteryAnimations && !root.gameMode
    readonly property bool blur: root.batteryBlur && !root.gameMode
    readonly property bool shadows: root.batteryShadows && !root.gameMode

    // How often decorative motion (spinning covers, drifting shapes, the visualiser ring) is redrawn. These are slow
    // movements, so nothing is lost at 30 a second, and each redraw of a layered shape is what it costs; on battery
    // or in Power Saver it drops to 15, and game mode asks for less still
    readonly property int fps: root.gameMode ? 10 : (root.onBattery || root.powerSaver ? 15 : 30)
    readonly property int frameMs: Math.round(1000 / root.fps)

    // How many times slower the system readings (CPU, memory, disk, GPU, network) are polled on battery or in Power
    // Saver. Game mode slows them furthest: each poll is a /proc read or an nvidia-smi run, and neither belongs in
    // the frame budget of a game
    readonly property int pollSlowdown: root.gameMode ? 6 : (root.onBattery || root.powerSaver ? 3 : 1)

    function applyEffects(settings: var): void {
        if (settings.disableAnimations === "disable")
            root.batteryAnimations = false;
        else if (settings.disableAnimations === "enable")
            root.batteryAnimations = true;

        if (settings.disableBlur === "disable")
            root.batteryBlur = false;
        else if (settings.disableBlur === "enable")
            root.batteryBlur = true;

        if (settings.disableShadows === "disable")
            root.batteryShadows = false;
        else if (settings.disableShadows === "enable")
            root.batteryShadows = true;
    }

    Binding { target: Cpu; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: Memory; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: Storage; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: Gpu; property: "slowdown"; value: root.pollSlowdown }
    Binding { target: NetworkUsage; property: "slowdown"; value: root.pollSlowdown }
}
