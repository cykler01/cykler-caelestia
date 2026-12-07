pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// NOTE(fork): the session's colour temperature, through hyprsunset (hyprland-plugins). The daemon
// takes the gamma ramp over and holds it, so a temperature change goes through
// `hyprctl hyprsunset temperature` rather than a restart: restarting drops the ramp for a frame and
// the whole screen flashes white. The choice is kept in the shell's state so it comes back on the
// next login - modules/ServiceLoader.qml loads this up front for exactly that.
Singleton {
    id: root

    // Hyprland's own useful range: below this the ramp stops being a warm white and becomes orange,
    // and 6500K is the unmodified screen
    readonly property int minTemperature: 2000
    readonly property int maxTemperature: 6500
    readonly property int step: 100

    // Whether hyprsunset is installed. The settings row says so rather than the toggle doing nothing
    property bool available: false
    property bool active: false
    property int temperature: 4000
    // A temperature waiting for the hyprctl before it to finish, so a slider pulled across the range
    // sends one call per settle rather than one per pixel
    property int queuedTemperature: -1

    function setEnabled(on: bool): void {
        // Nothing to switch on without the daemon, and a switch that reads on while the screen stays
        // cold would be lying about it. The settings row says why instead
        if (on && !root.available)
            return;

        if (on === root.active)
            return;

        root.active = on;
        root.save();

        if (on)
            root.apply();
        else
            root.drop();
    }

    function toggle(): void {
        root.setEnabled(!root.active);
    }

    function setTemperature(kelvin: int): void {
        const next = Math.max(root.minTemperature, Math.min(root.maxTemperature, Math.round(kelvin)));
        if (next === root.temperature)
            return;

        root.temperature = next;
        root.save();

        if (root.active)
            root.send(next);
    }

    // Puts the ramp on. The daemon is only started when it is not already holding one, so a
    // temperature that changed while the shell was loading does not restart it
    function apply(): void {
        if (!root.available)
            return;

        if (daemon.running) {
            root.send(root.temperature);
            return;
        }

        daemon.command = ["hyprsunset", "-t", String(root.temperature)];
        daemon.running = true;
    }

    function drop(): void {
        root.queuedTemperature = -1;
        ipc.running = false;
        // Killing the daemon hands gamma back to the compositor on its way out, which is what makes
        // this an off switch rather than a temperature of 6500K
        daemon.running = false;
    }

    function send(kelvin: int): void {
        if (!root.available)
            return;

        if (ipc.running) {
            root.queuedTemperature = kelvin;
            return;
        }

        root.queuedTemperature = -1;
        ipc.command = ["hyprctl", "hyprsunset", "temperature", String(kelvin)];
        ipc.running = true;
    }

    // Only ever called for a choice the user made, so this never writes the defaults over a saved
    // state on its own - including in the first moments after start, before that state has been read
    function save(): void {
        saveTimer.restart();
    }

    Component.onCompleted: check.running = true

    FileView {
        id: state

        printErrors: false
        path: `${Paths.state}/night-mode.json`
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (typeof data.temperature === "number")
                    root.temperature = Math.max(root.minTemperature, Math.min(root.maxTemperature, data.temperature));
                if (data.active === true)
                    root.active = true;
            } catch (e) {
                // Nothing saved yet, or unreadable: the defaults stand
            }

            if (root.active)
                root.apply();
        }
    }

    Timer {
        id: saveTimer

        interval: 300
        onTriggered: state.setText(JSON.stringify({
            active: root.active,
            temperature: root.temperature
        }))
    }

    Process {
        id: check

        command: ["sh", "-c", "command -v hyprsunset >/dev/null 2>&1"]
        onExited: code => {
            root.available = code === 0;

            if (!root.available) {
                root.active = false;
                return;
            }

            if (root.active)
                root.apply();
        }
    }

    // Holds the gamma ramp for as long as it runs
    Process {
        id: daemon

        onExited: code => {
            // hyprsunset exits on its own when the compositor goes away; anything else while it was
            // meant to be on leaves the switch reading off rather than lying about it
            if (root.active && code !== 0) {
                console.warn(`[HyprSunset] daemon exited with code ${code}`);
                root.setEnabled(false);
            }
        }
    }

    // The live temperature, which does not disturb the ramp
    Process {
        id: ipc

        onExited: code => {
            if (code !== 0)
                console.warn(`[HyprSunset] hyprctl rejected temperature ${root.temperature}`);

            // The temperature that arrived while this call was in flight; only the latest matters
            if (root.queuedTemperature >= 0) {
                const next = root.queuedTemperature;
                root.queuedTemperature = -1;
                ipc.command = ["hyprctl", "hyprsunset", "temperature", String(next)];
                ipc.running = true;
            }
        }
    }

    IpcHandler {
        function toggle(): void {
            root.toggle();
        }

        function on(): void {
            root.setEnabled(true);
        }

        function off(): void {
            root.setEnabled(false);
        }

        function setTemperature(kelvin: int): void {
            root.setTemperature(kelvin);
        }

        target: "nightMode"
    }
}
