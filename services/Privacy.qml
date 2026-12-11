pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.services

// NOTE(fork): which apps have the microphone and the camera right now, so the notch can say when
// one starts or stops using them (see NotchIsland).
//
// The microphone comes from pipewire: an app's recording stream linked to a real input device. Recording from a speaker's monitor (the shell's own visualiser, desktop audio in a
// recorder) is not the microphone, so it does not count.
//
// The camera does not go through pipewire for most apps - browsers and Discord open /dev/video*
// themselves - so it is watched at the device: inotify says when one is opened or closed, and the
// processes holding it open a moment later are the ones using it. Probes that open and close a
// device straight away (listing cameras) are gone by then and are not reported.
Singleton {
    id: root

    // The apps using each, as last settled
    property list<string> micApps: []
    property list<string> cameraApps: []

    // Whatever is already recording when the shell starts is the state of things, not news
    property bool ready

    // Processes that capture as plumbing rather than for an app: the shell itself, and pipewire's
    // own filter chains feeding a virtual microphone (the app recording from that one still counts)
    readonly property list<string> plumbing: ["qs", "quickshell", "pipewire", "wireplumber"]

    readonly property list<string> micNow: {
        const apps = [];
        for (const group of Pipewire.linkGroups.values) {
            const from = group.source;
            const to = group.target;
            // Not the group's state: it only reads as tracked for groups something has bound, and
            // a link existing at all is what says an app is recording
            if (!from || !to)
                continue;
            // From an input device (not a speaker's monitor, not another app) into an app's stream
            if (from.isStream || from.isSink || !from.audio || !to.isStream)
                continue;
            if (root.plumbing.includes(to.properties["application.process.binary"] ?? ""))
                continue;

            const name = Audio.getStreamName(to);
            if (!apps.includes(name))
                apps.push(name);
        }
        return apps;
    }

    signal micStarted(app: string)
    signal micStopped(app: string)
    signal cameraStarted(app: string)
    signal cameraStopped(app: string)

    // Calls started for each app that was not using it last time, and stopped for each that no
    // longer is
    function settle(now: list<string>, before: list<string>, started: var, stopped: var): void {
        if (!root.ready)
            return;
        for (const app of now)
            if (!before.includes(app))
                started(app);
        for (const app of before)
            if (!now.includes(app))
                stopped(app);
    }

    function prettyName(binary: string): string {
        if (root.plumbing.includes(binary))
            return "";
        return binary.charAt(0).toUpperCase() + binary.slice(1);
    }

    // Streams come and go in quick pairs while an app sets up, so the list is let settle first
    onMicNowChanged: micSettle.restart()

    // Binds the streams so their properties (which app, which binary) can be read
    PwObjectTracker {
        objects: Pipewire.nodes.values.filter(n => n.isStream)
    }

    Timer {
        id: micSettle

        interval: 300
        onTriggered: {
            const now = [...root.micNow];
            root.settle(now, root.micApps, app => root.micStarted(app), app => root.micStopped(app));
            root.micApps = now;
        }
    }

    // Says which camera device was just opened or closed, for as long as the shell runs
    Process {
        running: true
        command: ["sh", "-c", "exec inotifywait -m -q -e open,close --format %w /dev/video*"]
        stdout: SplitParser {
            onRead: cameraSettle.restart()
        }
    }

    Timer {
        id: cameraSettle

        interval: 400
        // A scan already under way may have looked before this change, so another one follows it
        onTriggered: {
            if (cameraScan.running)
                restart();
            else
                cameraScan.running = true;
        }
    }

    // Who holds a camera device open, by executable name
    Process {
        id: cameraScan

        running: true
        command: ["sh", "-c", "for p in $(find /proc/[0-9]*/fd -lname '/dev/video*' 2>/dev/null | cut -d/ -f3 | sort -u); do basename \"$(readlink /proc/$p/exe)\"; done | sort -u"]
        stdout: StdioCollector {
            onStreamFinished: {
                const now = [...new Set(text.split("\n").filter(b => b).map(b => root.prettyName(b)))];
                root.settle(now, root.cameraApps, app => root.cameraStarted(app), app => root.cameraStopped(app));
                root.cameraApps = now;
            }
        }
    }

    Timer {
        interval: 2000
        running: true
        onTriggered: root.ready = true
    }
}
