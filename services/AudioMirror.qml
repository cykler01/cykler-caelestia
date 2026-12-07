pragma Singleton

import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.services
import qs.utils

// NOTE(fork): playing out of more than one device at once - speakers and a headset, a desk and a
// kitchen speaker - without giving up the device the output is actually set to.
//
// There is no combined device here and nothing is loaded into the audio daemon: each extra device
// gets a loopback of its own, capturing the monitor of whatever apps are playing into and handing
// it to that device. Which means:
//
//   - the output stays the output. Per-app routing, its volume and the picker all go on working on
//     the device they always did, and every extra one is a mirror of it rather than a slave of a
//     virtual sink that has taken the output's place
//   - the equalizer is upstream. While it is on, the default sink is its filter chain, so a mirror
//     carries the equalized sound rather than slipping past it
//   - the mirrors follow the output's volume and mute. They copy the output's monitor, which is
//     taken before its volume, so each mirror's stream is kept at the output's level instead
//   - nothing of ours outlives the shell. A loaded module would stay loaded after a crash, with
//     audio quietly going somewhere nobody asked for; these are processes we own, each started with
//     a parent-death signal so it goes when the shell does, however the shell goes. Any left from
//     an older shell are cleared before the first one starts
//
// Devices are remembered by name, so one that comes back (a dock, a speaker that was asleep) is
// picked up again on its own.
Singleton {
    id: root

    // The devices asked for, by node name, whether or not they are plugged in right now
    property var targets: []

    // What apps actually play into: the default sink, which is the equalizer's chain while that is
    // switched on
    readonly property PwNode primary: Audio.sink
    readonly property string primaryName: root.primary?.name ?? ""
    // The device the sound already ends up on. While the equalizer is on this is not the default
    // sink but the device its chain hands off to, and mirroring onto it would play it twice
    readonly property string deviceName: Audio.outputDevice?.name ?? ""

    // The devices that can be added: every output except the one already carrying the sound
    readonly property var available: Audio.sinks.filter(n => n.name !== root.deviceName && n.name !== root.primaryName)

    // "<source>\u0001<target>" per running mirror. The source is in the key rather than read inside
    // the delegate so that changing the output tears the loopbacks down and brings them back up
    // against the new one, which a changed command on a running process would not do
    readonly property var mirrors: {
        if (root.primaryName === "")
            return [];

        const out = [];
        for (const node of Audio.sinks) {
            if (node.name === root.primaryName || node.name === root.deviceName)
                continue;

            if (root.targets.includes(node.name))
                out.push(`${root.primaryName}\u0001${node.name}`);
        }
        return out;
    }
    readonly property int count: root.mirrors.length
    // A device that was asked for and is not there, so the settings can say so rather than leaving
    // a switch on with nothing behind it
    readonly property int waitingCount: root.targets.filter(name => name !== root.deviceName && name !== root.primaryName && !Audio.sinks.some(n => n.name === name)).length

    readonly property string nodePrefix: "caelestia-mirror"
    // Set once the loopbacks of an earlier shell have been cleared, so none is started before then
    property bool cleared

    // pw-loopback names its two ends "input.<name>" and "output.<name>"
    function nodeNameFor(target: string): string {
        return `${root.nodePrefix}-${target.replace(/[^A-Za-z0-9_.-]/g, "_")}`;
    }

    function isMirrorNode(node: PwNode): bool {
        const name = node?.name ?? "";
        return name.startsWith(`input.${root.nodePrefix}`) || name.startsWith(`output.${root.nodePrefix}`);
    }

    function isMirrored(node: PwNode): bool {
        return !!node && root.targets.includes(node.name);
    }

    function setMirrored(node: PwNode, on: bool): void {
        if (!node?.name)
            return;

        const has = root.targets.includes(node.name);
        if (on === has)
            return;

        root.targets = on ? [...root.targets, node.name] : root.targets.filter(n => n !== node.name);
        saveTimer.restart();
    }

    function toggle(node: PwNode): void {
        root.setMirrored(node, !root.isMirrored(node));
    }

    function clear(): void {
        if (root.targets.length === 0)
            return;

        root.targets = [];
        saveTimer.restart();
    }

    // Loopbacks left by an earlier shell keep playing: the ones started by the old wrapper outlived
    // it whenever it was killed outright, and stacked up a copy each time a device was switched off
    // and on again. They are cleared before any of ours start
    Process {
        command: ["pkill", "-f", `^pw-loopback -n ${root.nodePrefix}`]
        running: true
        onExited: root.cleared = true
    }

    // One loopback per mirror, each its own process
    Instantiator {
        active: root.cleared
        model: root.mirrors

        Scope {
            id: mirror

            required property string modelData
            readonly property var pair: mirror.modelData.split("\u0001")
            readonly property string nodeName: root.nodeNameFor(mirror.pair[1])
            // The loopback's playback end, the stream whose level is the mirror's volume
            readonly property PwNode stream: Pipewire.nodes.values.find(n => n.name === `output.${mirror.nodeName}`) ?? null
            readonly property bool streamReady: !!mirror.stream?.ready && !!mirror.stream?.audio

            // Kept at the output's level: set as the stream comes up, on every change to the output, and
            // whenever the stream's own level moves, since the session manager puts back the level it
            // last saved for a stream of that name just after the stream appears
            function follow(): void {
                if (!mirror.streamReady)
                    return;
                const audio = mirror.stream.audio;
                if (Math.abs(audio.volume - Audio.volume) > 0.005)
                    audio.volume = Audio.volume;
                if (audio.muted !== Audio.muted)
                    audio.muted = Audio.muted;
            }

            onStreamReadyChanged: mirror.follow()

            PwObjectTracker {
                objects: mirror.stream ? [mirror.stream] : []
            }

            Connections {
                function onVolumeChanged(): void {
                    mirror.follow();
                }

                function onMutedChanged(): void {
                    mirror.follow();
                }

                target: Audio
            }

            Connections {
                function onVolumeChanged(): void {
                    mirror.follow();
                }

                function onMutedChanged(): void {
                    mirror.follow();
                }

                target: mirror.streamReady ? mirror.stream.audio : null
            }

            Process {
                id: loopback

                // Run straight rather than under a shell, so stopping the Process stops the loopback
                // itself. The parent-death signal ends it if the shell dies without stopping it
                command: ["setpriv", "--pdeathsig", "TERM", "pw-loopback", "-n", mirror.nodeName, "-i", `stream.capture.sink=true target.object="${mirror.pair[0]}" node.description="Caelestia mirror"`, "-o", `target.object="${mirror.pair[1]}" node.description="Caelestia mirror"`]
                running: true

                Component.onDestruction: loopback.running = false
            }
        }
    }

    FileView {
        id: state

        printErrors: false
        path: `${Paths.state}/audio-mirror.json`
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (Array.isArray(data.targets))
                    root.targets = data.targets.filter(n => typeof n === "string");
            } catch (e) {
                // Nothing saved yet, or unreadable: nothing is mirrored
            }
        }
    }

    // Flicking a few switches in a row is one write, not one per switch
    Timer {
        id: saveTimer

        interval: 500
        onTriggered: state.setText(JSON.stringify({
            targets: root.targets
        }))
    }
}
