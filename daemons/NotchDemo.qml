import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// NOTE(fork): puts everything the notch can show beside the clock and the music up at once, for
// seeing how it all fits together or filming it:
//
//   qs -c caelestia ipc call notchDemo start
//   qs -c caelestia ipc call notchDemo stop
//
// - a countdown (25 minutes) and the stopwatch, both real: stopping the demo resets them
// - a download: a placeholder .part file in the Downloads folder that grows for a couple of minutes,
//   which the downloads watcher picks up like a browser's; deleted again on stop
// - a recording: the indicators only (Recorder.demo), nothing is recorded
//
// Music is not faked: play something to have it in the picture.
Scope {
    id: root

    property bool running

    readonly property string partFile: `${Quickshell.env("XDG_DOWNLOAD_DIR") || Quickshell.env("HOME") + "/Downloads"}/caelestia-notch-demo.iso.part`

    function start(): void {
        root.running = true;
        CountdownTimer.start(25 * 60);
        Stopwatch.reset();
        Stopwatch.start();
        Recorder.demo = true;
        grow.running = true;
    }

    function stop(): void {
        root.running = false;
        CountdownTimer.reset();
        Stopwatch.reset();
        Recorder.demo = false;
        grow.running = false;
        Quickshell.execDetached(["rm", "-f", root.partFile]);
    }

    // Writes a little more every half second, so it looks like something arriving. Ends on its own
    // after about two minutes and removes the file, like a download finishing
    Process {
        id: grow

        command: ["sh", "-c", `f="$1"; mkdir -p "$(dirname "$f")"; : > "$f"; i=0; while [ $i -lt 240 ]; do head -c 262144 /dev/zero >> "$f"; sleep 0.5; i=$((i+1)); done; rm -f "$f"`, "sh", root.partFile]
    }

    IpcHandler {
        function start(): void {
            root.start();
        }

        function stop(): void {
            root.stop();
        }

        function toggle(): void {
            if (root.running)
                root.stop();
            else
                root.start();
        }

        target: "notchDemo"
    }
}
