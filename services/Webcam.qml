pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

// NOTE(fork): the webcam mirror's state. It is a plugin, so nothing opens unless it is switched on
// in Nexus -> Plugins; the launcher action, the right-click menu entry and the utilities button all
// follow that switch. The window itself is modules/webcam/WebcamWindow.qml
Singleton {
    id: root

    // Whether the mirror is on screen
    property bool open: false
    // The screen it is on, empty while it is closed
    property string screenName: ""

    // Opens it on the focused screen, or closes it when it is already up
    function toggle(): void {
        if (root.open) {
            root.close();
            return;
        }

        root.openOn(Hypr.focusedMonitor?.name ?? "");
    }

    function openOn(name: string): void {
        if (!GlobalConfig.plugins.webcam.enabled)
            return;

        root.screenName = name || (Quickshell.screens[0]?.name ?? "");
        root.open = true;
    }

    function close(): void {
        root.open = false;
        root.screenName = "";
    }

    // Switching the plugin off takes the window away; do not bring it back on when it is switched on
    Connections {
        function onEnabledChanged(): void {
            if (!GlobalConfig.plugins.webcam.enabled)
                root.close();
        }

        target: GlobalConfig.plugins.webcam
    }
}
