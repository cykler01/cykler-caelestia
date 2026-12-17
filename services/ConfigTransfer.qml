pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.utils

// NOTE(fork): exports and imports the shell config folder through
// scripts/caelestia-config.py. Used by Nexus -> Configs.
Singleton {
    id: root

    readonly property string scriptPath: Quickshell.shellPath("scripts/caelestia-config.py")
    readonly property string configPath: Paths.config

    // "idle" | "exporting" | "importing" | "done" | "error"
    property string state: "idle"
    property string operation: ""
    property string errorText
    property string lastExport
    property string lastImport
    property string lastBackup

    readonly property bool busy: state === "exporting" || state === "importing"

    function reset(): void {
        state = "idle";
        operation = "";
        errorText = "";
        lastExport = "";
        lastImport = "";
        lastBackup = "";
    }

    function exportTo(folder: string): void {
        if (busy)
            return;
        reset();
        operation = "export";
        state = "exporting";
        proc.command = ["python3", scriptPath, "export", folder];
        proc.running = true;
    }

    function importFrom(archive: string): void {
        if (busy)
            return;
        reset();
        operation = "import";
        state = "importing";
        proc.command = ["python3", scriptPath, "import", archive];
        proc.running = true;
    }

    Process {
        id: proc

        property string errBuf: ""

        onRunningChanged: if (running) errBuf = ""

        stdout: SplitParser {
            onRead: line => {
                const i = line.indexOf(":");
                if (i < 0)
                    return;

                const key = line.slice(0, i);
                const value = line.slice(i + 1);
                if (key === "EXPORTED")
                    root.lastExport = value;
                else if (key === "IMPORTED")
                    root.lastImport = value;
                else if (key === "BACKUP")
                    root.lastBackup = value;
                else if (key === "ERROR")
                    root.errorText = value;
            }
        }

        stderr: SplitParser {
            onRead: line => proc.errBuf += (proc.errBuf ? " " : "") + line
        }

        onExited: (code, status) => {
            if (code !== 0) {
                root.state = "error";
                if (!root.errorText)
                    root.errorText = proc.errBuf.trim() || Tr.tr("Config transfer failed (exit code %1)").arg(code);
                Toaster.toast(Tr.tr("Config transfer failed"), root.errorText, "error", Toast.Error);
                return;
            }

            root.state = "done";
            if (root.operation === "export")
                Toaster.toast(Tr.tr("Configuration exported"), Paths.shortenHome(root.lastExport), "download", Toast.Success);
            else if (root.operation === "import")
                Toaster.toast(Tr.tr("Configuration imported"), Tr.tr("Restart the shell to load it"), "upload", Toast.Success);
        }
    }
}
