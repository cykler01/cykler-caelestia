import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.Config
import qs.services
import qs.utils

// NOTE(fork): screen time and battery use per app. The counting and the record are kept by
// scripts/caelestia-usage-tracker.py, which this keeps running and tells what it can't see for
// itself: the app on screen and its title (the title is how it tells which browser window, and so
// which website, is the focused one), and whether the screen is in use at all (no input for two
// minutes, unless something such as a video holds the screen on, or the session locked, is not in
// use). What it records is read back by the Screen time page in Nexus.
//
// Turned off in Nexus (general.screenTime.enabled), the tracker is not run at all, so nothing is
// recorded; what was recorded before is kept until cleared.
Scope {
    id: root

    readonly property bool enabled: GlobalConfig.general.screenTime.enabled
    readonly property bool sites: GlobalConfig.general.screenTime.websites
    readonly property string focus: Hypr.activeToplevel?.lastIpcObject?.class ?? ""
    readonly property string title: Hypr.activeToplevel?.title ?? ""
    readonly property bool active: !idle.isIdle && !ShellState.sessionLocked

    function send(): void {
        if (!tracker.running)
            return;
        // A title is one line as far as the tracker is concerned
        tracker.write(`focus ${root.focus}\ntitle ${root.title.replace(/\n/g, " ")}\nactive ${root.active ? 1 : 0}\nsites ${root.sites ? 1 : 0}\n`);
    }

    onFocusChanged: root.send()
    onTitleChanged: root.send()
    onActiveChanged: root.send()
    onSitesChanged: root.send()

    Connections {
        function onClearRequested(): void {
            if (tracker.running)
                tracker.write("clear\n");
            else
                Quickshell.execDetached(["sh", "-c", `printf '{"days":{}}' > "${Paths.state}/usage.json"`]);
        }

        target: Usage
    }

    IdleMonitor {
        id: idle

        timeout: 120
        respectInhibitors: true
    }

    Process {
        id: tracker

        running: root.enabled
        stdinEnabled: true
        command: ["python3", Quickshell.shellPath("scripts/caelestia-usage-tracker.py")]
        onStarted: root.send()
        // Back up after a crash, but not in a tight loop
        onExited: if (root.enabled)
            restart.start()
    }

    Timer {
        id: restart

        interval: 30000
        onTriggered: tracker.running = root.enabled
    }
}
