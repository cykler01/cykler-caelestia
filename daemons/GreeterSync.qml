import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// NOTE(fork): keeps the greetd login screen (greetd/README.md) looking like this account. When the
// colour scheme, the wallpaper, the config (which holds the lock screen's layout), the saved
// monitor layout or the profile picture changes, sync-greeter.sh copies them over to where the
// greeter can read them.
//
// Does nothing at all unless the greeter has been installed for this account, which is checked
// once at startup: no watching, no processes
Scope {
    id: root

    readonly property string dest: `${Quickshell.env("CAELESTIA_GREETER_ROOT") || "/var/lib/caelestia-greeter"}/users/${SysInfo.user}`
    property bool installed: false

    function changed(): void {
        if (root.installed)
            debounce.restart();
    }

    Process {
        running: true
        command: ["test", "-w", root.dest]
        onExited: code => { // qmllint disable signal-handler-parameters
            root.installed = code === 0;
            // Catches up on anything changed while the shell wasn't running
            if (root.installed)
                debounce.restart();
        }
    }

    // A wallpaper change rewrites the scheme too, and a settings page writes the config on every
    // change, so the copy waits for things to settle
    Timer {
        id: debounce

        interval: 10000
        onTriggered: {
            if (sync.running)
                restart();
            else
                sync.running = true;
        }
    }

    Process {
        id: sync

        // Installed beside the other runtime scripts; greetd/ when running from a checkout
        command: ["sh", "-c", "p=\"$1/scripts/sync-greeter.sh\"; [ -x \"$p\" ] || p=\"$1/greetd/sync-greeter.sh\"; exec \"$p\"", "sh", Quickshell.shellDir]
    }

    Variants {
        model: root.installed ? [`${Paths.state}/scheme.json`, `${Paths.state}/wallpaper/path.txt`, `${Paths.state}/monitors.json`, `${Paths.config}/shell.json`, `${Paths.config}/lock-greeting.json`, `${Paths.home}/.face`] : []

        FileView {
            required property string modelData

            path: modelData
            watchChanges: true
            printErrors: false
            onFileChanged: root.changed()
        }
    }
}
