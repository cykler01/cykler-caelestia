import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// NOTE(fork): keeps the login screen (sddm/cykler-caelestia) in the shell's colours and on its
// wallpaper. The greeter runs before anyone logs in, so it can't read either itself; sync-sddm.sh
// copies them into the theme's per-account folder. It ran once when the theme was installed and
// then only from an old Hyprland wallpaper script, so the greeter stayed on whatever was up then.
// Now it follows every palette or wallpaper change, a few seconds after things settle. The script
// does nothing when the theme isn't the current one or isn't writable.
Scope {
    id: root

    function sync(): void {
        settle.restart();
    }

    FileView {
        path: `${Paths.state}/scheme.json`
        watchChanges: true
        onFileChanged: root.sync()
    }

    FileView {
        path: `${Paths.state}/wallpaper/path.txt`
        watchChanges: true
        onFileChanged: root.sync()
    }

    Timer {
        id: settle

        interval: 3000
        onTriggered: {
            run.running = false;
            run.running = true;
        }
    }

    Process {
        id: run

        command: ["bash", Quickshell.shellPath("sddm/sync-sddm.sh")]
    }

    // Catches up on anything changed while the shell wasn't running
    Component.onCompleted: root.sync()
}
