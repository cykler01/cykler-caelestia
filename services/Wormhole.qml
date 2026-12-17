pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.services

// NOTE(fork): drives the Desktop portals (Wormhole) plugin. Wormhole is AstraSuite's Material 3
// xdg-desktop-portal backend, so file pickers, screen sharing, app choosers, permissions and the
// other portal dialogs match the shell's colours, fonts and shapes. The shell keeps its own
// screenshot and colour picker. assets/wormhole-portal.sh builds it into ~/.local and writes the
// portal preference; this keeps the state and runs that script.
Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("assets/wormhole-portal.sh")

    property bool checked
    property bool installed
    property bool configured
    property string portalService: "inactive"
    property bool sourceCached
    property string binary
    // "idle" | "checking" | "working"
    property string state: "idle"
    property string errorText
    property string action
    property list<string> log: []

    readonly property bool busy: state === "checking" || state === "working"
    // Selected and installed means the dialog portal requests are answered by Wormhole; the shell
    // keeps its own screenshot region picker and colour picker
    readonly property bool ready: installed && configured && binary !== ""

    // NOTE(fork): Wormhole's dialogs (camera permission prompts, file pickers, app choosers,
    // screen sharing, ...) all have class wormhole and would tile otherwise. Float and centre them
    // while the plugin is on. A Hyprland config reload drops runtime rules, so declare it again
    // after one.
    function applyWindowRule(): void {
        Hypr.extras.batchMessage([`eval hl.window_rule({ name = "caelestia-wormhole-dialog", match = { class = "^(wormhole)$" }, float = true, center = true, enabled = ${root.ready} })`]);
    }

    onReadyChanged: root.applyWindowRule()

    function refresh(): void {
        if (root.state === "working")
            return;
        root.state = "checking";
        statusProc.running = true;
    }

    function install(): void {
        root.run("--install");
    }

    function remove(): void {
        root.run("--remove");
    }

    function setEnabled(on: bool): void {
        root.run(on ? "--enable" : "--disable");
    }

    function restart(): void {
        root.run("--restart");
    }

    function run(argument: string): void {
        if (root.busy)
            return;

        root.errorText = "";
        root.log = [];
        root.action = argument;
        root.state = "working";
        if (argument === "--install")
            Toaster.toast(Tr.tr("Installing Wormhole"), Tr.tr("Building from source. This can take a few minutes."), "hub", Toast.Info);
        actionProc.command = ["bash", root.script, argument];
        actionProc.running = true;
    }

    Component.onCompleted: {
        root.refresh();
        root.applyWindowRule();
    }

    Connections {
        function onConfigReloaded(): void {
            root.applyWindowRule();
        }

        target: Hypr
    }

    Process {
        id: statusProc

        command: ["bash", root.script, "--status"]

        stdout: SplitParser {
            onRead: line => {
                const i = line.indexOf("=");
                if (i < 0)
                    return;

                const key = line.slice(0, i);
                const value = line.slice(i + 1);
                if (key === "installed")
                    root.installed = value === "1";
                else if (key === "configured")
                    root.configured = value === "1";
                else if (key === "portalService")
                    root.portalService = value || "inactive";
                else if (key === "source")
                    root.sourceCached = value === "1";
                else if (key === "binary")
                    root.binary = value;
            }
        }

        onExited: code => {
            if (root.state !== "checking")
                return;
            root.checked = true;
            if (code !== 0)
                root.errorText = Tr.tr("Could not read the Wormhole portal status.");
            root.state = "idle";
        }
    }

    Process {
        id: actionProc

        stdout: SplitParser {
            onRead: line => root.log = [...root.log, line].slice(-24)
        }

        // CMake and the compiler report failures on stderr
        stderr: SplitParser {
            onRead: line => root.log = [...root.log, line].slice(-24)
        }

        onExited: code => {
            const argument = root.action;
            if (code !== 0) {
                const lines = root.log.filter(l => l.trim().length > 0);
                const last = lines.length > 0 ? lines[lines.length - 1] : "";
                root.errorText = last.startsWith("ERROR: ") ? last.slice(7) : last || Tr.tr("The Wormhole setup did not finish. Check that git, CMake, a C++ compiler and the Qt 6, PipeWire and Wayland development packages are installed.");
                Toaster.toast(Tr.tr("Wormhole setup failed"), root.errorText, "error", Toast.Error);
            } else if (argument === "--install") {
                Toaster.toast(Tr.tr("Wormhole installed"), Tr.tr("Desktop portals now use the Wormhole dialogs"), "hub", Toast.Success);
            } else if (argument === "--remove") {
                Toaster.toast(Tr.tr("Wormhole removed"), Tr.tr("Desktop portals go back to what they used before"), "hub", Toast.Info);
            } else if (argument === "--enable") {
                Toaster.toast(Tr.tr("Wormhole selected"), Tr.tr("Desktop portals now use the Wormhole dialogs"), "hub", Toast.Success);
            } else if (argument === "--disable") {
                Toaster.toast(Tr.tr("Wormhole deselected"), Tr.tr("Desktop portals go back to what they used before"), "hub", Toast.Info);
            } else if (argument === "--restart") {
                Toaster.toast(Tr.tr("Desktop portals restarted"), Tr.tr("Open apps again to pick up the Wormhole dialogs"), "hub", Toast.Info);
            }
            root.action = "";
            root.state = "idle";
            root.refresh();
        }
    }
}
