pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services

// NOTE(fork): charge limit. Writes the firmware's end-of-charge threshold file in sysfs, so the
// battery stops charging at a set level. Only some laptops have that file: where it is missing
// nothing here runs, and the card in Power & battery stays hidden. The file belongs to root, so a
// write goes through pkexec and the shell's own polkit prompt. The saved limit is put back once at
// startup, and only when the firmware has lost it, so a normal login asks for nothing.
Singleton {
    id: root

    // { enabled, limit } in the shell's config
    readonly property var cfg: GlobalConfig.general.battery.chargeLimit
    // This battery's sysfs directory, as UPower names it (e.g. /sys/.../power_supply/BAT0)
    readonly property string dir: UPower.displayDevice.nativePath
    // The end-of-charge file this driver exposes, and the matching start one where it has both.
    // The names differ by driver; empty means the firmware has neither
    property string endFile: ""
    property string startFile: ""
    // What the end file holds now, what was last written, and whether the probe has run
    property int current: -1
    property int wanted: -1
    property bool checked: false
    // The startup restore has been tried, so a refused write is not asked for again on every probe
    property bool synced: false

    // Hidden everywhere the firmware has no threshold file
    readonly property bool supported: root.checked && root.endFile !== ""
    readonly property bool enabled: root.cfg.enabled
    readonly property int limit: root.cfg.limit

    // End first in each pair, so the first match wins when a driver has both naming schemes
    readonly property string probeScript: "d=$1; for f in charge_control_end_threshold charge_stop_threshold charge_control_start_threshold charge_start_threshold; do if [ -r \"$d/$f\" ]; then echo \"$f=$(cat \"$d/$f\")\"; fi; done"

    function clamp(value: int): int {
        return Math.max(50, Math.min(100, Math.round(value / 5) * 5));
    }

    function refresh(): void {
        if (root.dir === "")
            return;

        probe.command = ["sh", "-c", root.probeScript, "probe", root.dir];
        probe.running = true;
    }

    // Reads the probe's "name=value" lines. A driver with both naming schemes is reported twice;
    // the first of each pair is the one used
    function readProbe(text: string): void {
        let end = "";
        let start = "";
        let value = -1;

        for (const line of text.trim().split("\n")) {
            const eq = line.indexOf("=");
            if (eq <= 0)
                continue;

            const name = line.slice(0, eq).trim();
            const number = parseInt(line.slice(eq + 1).trim());
            if (isNaN(number))
                continue;

            if (name === "charge_control_end_threshold" || name === "charge_stop_threshold") {
                if (end === "") {
                    end = name;
                    value = number;
                }
            } else if (start === "") {
                start = name;
            }
        }

        root.endFile = end;
        root.startFile = start;
        root.current = value;
        root.checked = true;

        // A write that finished with an error, or did not land, says so once
        if (!writeProc.running && root.wanted >= 0) {
            if (value !== root.wanted)
                Toaster.toast(Tr.tr("Charge limit not set"), Tr.tr("The laptop refused the change"), "battery_alert", Toast.Error);
            root.wanted = -1;
        }

        if (!root.synced) {
            root.synced = true;
            root.restore();
        }
    }

    // Puts the saved limit back after a restart, when the firmware starts over at 100. Skipped
    // while the feature is off, so switching it off never asks for a password at login
    function restore(): void {
        if (root.enabled && root.supported && root.current !== root.limit)
            root.apply();
    }

    // Writes the end threshold, and a start one five points under it where the driver has both -
    // a start above the end stops the battery charging at all. 100 and 0 put a stock full charge
    // back. The files belong to root, so the write goes through pkexec, and the shell's own
    // polkit agent shows the prompt
    function apply(): void {
        if (!root.supported)
            return;

        const stop = root.enabled ? root.limit : 100;
        const start = root.enabled ? Math.max(0, root.limit - 5) : 0;

        let command = `printf '%s\\n' ${stop} > '${root.dir}/${root.endFile}'`;
        if (root.startFile !== "")
            command += ` && printf '%s\\n' ${start} > '${root.dir}/${root.startFile}'`;

        root.wanted = stop;
        writeProc.command = ["pkexec", "/bin/sh", "-c", command];
        writeProc.running = true;
    }

    function setEnabled(on: bool): void {
        root.cfg.enabled = on;
        root.apply();
    }

    function setLimit(value: int): void {
        root.cfg.limit = root.clamp(value);
        if (root.enabled)
            root.apply();
    }

    onDirChanged: {
        root.checked = false;
        root.refresh();
    }

    Component.onCompleted: root.refresh()

    Process {
        id: probe

        stdout: StdioCollector {
            onStreamFinished: root.readProbe(text)
        }
    }

    Process {
        id: writeProc

        onExited: code => {
            if (code !== 0) {
                root.wanted = -1;
                Toaster.toast(Tr.tr("Charge limit not set"), Tr.tr("The password prompt was dismissed, or the firmware refused the change"), "battery_alert", Toast.Error);
                return;
            }
            // Read the files back, so the card shows what the firmware holds rather than what was asked for
            confirmTimer.restart();
        }
    }

    Timer {
        id: confirmTimer

        interval: 1500
        onTriggered: root.refresh()
    }
}
