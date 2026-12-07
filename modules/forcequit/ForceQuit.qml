pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Caelestia
import Caelestia.I18n
import qs.components.containers
import qs.components.misc
import qs.services

// NOTE(fork): click a window to force quit it. Covers every screen, outlines whichever window is
// under the cursor in the error colour with its name and PID, and kills that window's process
// outright (SIGKILL) on a left click. Escape or a right click backs out.
//
// Opened by the `caelestia:forceQuit` global shortcut or `caelestia shell forcequit open`
Scope {
    LazyLoader {
        id: root

        property bool closing

        function open(): void {
            if (root.activeAsync && !root.closing)
                return;
            // Window positions only reach lastIpcObject when something asks, so ask now
            Hyprland.refreshToplevels();
            root.closing = false;
            root.activeAsync = true;
        }

        function close(): void {
            root.closing = true;
        }

        function kill(pid: int, name: string): void {
            killer.name = name;
            killer.command = ["kill", "-KILL", String(pid)];
            killer.running = true;
            root.close();
        }

        Variants {
            model: Screens.screens

            StyledWindow {
                id: win

                required property ShellScreen modelData

                screen: modelData
                name: "force-quit"
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: root.closing ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
                mask: root.closing ? empty : null

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                Region {
                    id: empty
                }

                Picker {
                    loader: root
                    screen: win.modelData
                }
            }
        }
    }

    // Out here rather than in the picker, which is unloaded as soon as it has faded
    Process {
        id: killer

        property string name

        onExited: code => { // qmllint disable signal-handler-parameters
            if (code === 0)
                Toaster.toast(Tr.tr("Force quit %1").arg(killer.name), "", "dangerous", Toast.Success);
            else
                Toaster.toast(Tr.tr("Couldn't force quit %1").arg(killer.name), Tr.tr("It may belong to another user"), "error", Toast.Error);
        }
    }

    IpcHandler {
        function open(): void {
            root.open();
        }

        target: "forcequit"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "forceQuit"
        description: "Click a window to force quit it"
        onPressed: root.open()
    }
}
