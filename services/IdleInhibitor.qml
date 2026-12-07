pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: root

    // 0 = off, 1 = prevent sleep (display off/suspend), 2 = also prevent lock
    readonly property int off: 0
    readonly property int preventSleepMode: 1
    readonly property int preventLockAndSleepMode: 2

    property alias mode: props.mode
    readonly property bool active: mode > root.off
    readonly property bool preventSleep: mode >= root.preventSleepMode
    readonly property bool preventLock: mode >= root.preventLockAndSleepMode
    // Only the strongest mode uses the real Wayland idle-inhibitor (it can't
    // selectively allow lock while blocking sleep), so weaker modes fall back
    // to modules/IdleMonitors.qml gating individual idle actions instead
    readonly property bool enabled: mode >= root.preventLockAndSleepMode
    readonly property alias enabledSince: props.enabledSince

    // Caffeine: the strongest mode, held on by a countdown rather than until it is switched off by hand. The
    // utilities panel's coffee button steps through these lengths in minutes, and the press after the last one
    // switches it off
    readonly property list<int> caffeineDurations: [5, 10, 30, 60]
    readonly property bool caffeineActive: props.caffeineUntil > 0
    // Whole minutes left, rounded up, so the last stretch still reads as a minute rather than dropping to zero early
    property int caffeineRemainingMins: 0

    // One press of the coffee button: five minutes, then ten, thirty and an hour, and the press after that
    // switches it off
    function cycleCaffeine(): void {
        const step = root.caffeineActive ? props.caffeineStep + 1 : 0;
        if (step >= root.caffeineDurations.length) {
            props.mode = root.off;
            root.stopCaffeine();
            return;
        }

        props.mode = root.preventLockAndSleepMode;
        props.caffeineStep = step;
        props.caffeineUntil = Date.now() + root.caffeineDurations[step] * 60000;
        root.caffeineRemainingMins = root.caffeineDurations[step];
    }

    // Forgets the countdown without touching the mode, for when it has already been switched off
    function stopCaffeine(): void {
        props.caffeineUntil = 0;
        props.caffeineStep = -1;
        root.caffeineRemainingMins = 0;
    }

    onModeChanged: {
        // Reads props.mode, not the derived `active`: bindings that depend on mode are not
        // re-evaluated before this handler runs, so `active` here is still the previous mode's
        // value and turning a mode on for the first time never stamped a start time
        if (props.mode > root.off)
            props.enabledSince = new Date();

        // The countdown only exists to switch off what it switched on, so choosing another mode by hand cancels
        // it; leaving it to run would switch that choice off later
        if (props.mode !== root.preventLockAndSleepMode)
            root.stopCaffeine();
    }

    PersistentProperties {
        id: props

        property int mode: 0
        property date enabledSince
        // When the caffeine countdown ends, as Date.now() milliseconds, and which of the lengths it was set to
        property real caffeineUntil: 0
        property int caffeineStep: -1

        reloadableId: "idleInhibitor"
    }

    Timer {
        // What is left is read off the clock each second rather than counted in beats, so the label stays right
        // when the shell was busy or the machine slept
        interval: 1000
        repeat: true
        running: root.caffeineActive
        triggeredOnStart: true

        onTriggered: {
            const left = props.caffeineUntil - Date.now();
            if (left > 0) {
                root.caffeineRemainingMins = Math.ceil(left / 60000);
                return;
            }

            props.mode = root.off;
            root.stopCaffeine();
        }
    }

    IdleInhibitor {
        enabled: root.enabled
        window: PanelWindow {
            implicitWidth: 0
            implicitHeight: 0
            color: "transparent"
            mask: Region {}
        }
    }

    // NOTE(fork): closing the lid is logind's business, not an idle timeout, so the Wayland
    // inhibitor above never touched it and a closed lid still suspended. While keep awake is on in
    // either mode, a logind lock on the lid switch stops that. `cat` holds the lock for as long as
    // its stdin stays open, which is as long as this process runs, so switching keep awake off
    // (or the shell going away for any reason) closes the pipe and lets the lock go - nothing is
    // left behind holding it
    Process {
        running: root.active
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=handle-lid-switch", "--who=Caelestia", "--why=Keep awake is on", "--mode=block", "cat"]
        onExited: code => {
            if (code !== 0 && root.active)
                console.warn(`systemd-inhibit exited with code ${code}; closing the lid may still suspend`);
        }
    }

    IpcHandler {
        function getMode(): int {
            return props.mode;
        }

        function setMode(newMode: int): void {
            props.mode = Math.max(0, Math.min(2, newMode));
        }

        function cycle(): void {
            props.mode = (props.mode + 1) % 3;
        }

        target: "idleInhibitor"
    }
}
