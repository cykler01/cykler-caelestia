pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.utils

// NOTE(fork): the shell's colours follow the album art of whatever is playing. A scheme is worked
// out from the cover the same way one is from a wallpaper (`caelestia wallpaper -p`, in the current
// light or dark mode), and laid over the wallpaper's while music plays - the shell's own panels only,
// nothing is written to the saved scheme, so apps, the terminal and Hyprland keep the wallpaper's
// colours and everything goes back to them a few seconds after playback stops.
//
// Off until switched on, in Nexus under Wallpaper & style or with
// `caelestia shell albumColours toggle`.
Singleton {
    id: root

    property bool enabled

    // Whether something is playing, the in-shell player or an MPRIS one
    readonly property bool playing: Music.playing || (Players.active?.isPlaying ?? false)
    // The cover to work from: a local path, an http(s) url, or "" for none
    readonly property string art: {
        if (Music.playing)
            return Music.coverPath ?? "";
        return Players.getArtUrl(Players.active) ?? "";
    }

    // The art the palette currently laid over the shell was made from, or "" while none is
    property string appliedArt
    // Schemes already worked out, by art, so going back to a track does not ask again
    property var schemes: ({})

    readonly property string cacheDir: `${Paths.cache}/album-colours`

    function setEnabled(on: bool): void {
        root.enabled = on;
        store.setText(JSON.stringify({
            enabled: on
        }));
        root.update();
    }

    // Lays the scheme for the current art over the shell, or takes the overlay away when there is
    // nothing to show. Called a moment after anything changes, so a skip through a playlist does
    // not set off a scheme for every track on the way
    function update(): void {
        if (!root.enabled || !root.playing || !root.art) {
            if (!root.enabled || !root.art)
                root.clear();
            else
                releaseTimer.restart();
            return;
        }
        releaseTimer.stop();

        const key = `${root.art}\n${Colours.currentLight ? "light" : "dark"}`;
        if (root.schemes[key]) {
            root.apply(root.art, root.schemes[key]);
            return;
        }
        if (genProc.running) {
            genProc.again = true;
            return;
        }

        let src = root.art;
        if (src.startsWith("file://"))
            src = Paths.toLocalFile(src);
        if (!src.startsWith("/") && !/^https?:\/\//.test(src))
            return;

        genProc.art = root.art;
        genProc.key = key;
        // A remote cover is fetched into the cache first: the scheme generator wants a file
        genProc.command = ["sh", "-c", 'src=$1; out=$2; case "$src" in http://*|https://*) mkdir -p "${out%/*}" && curl -fsSL -m 10 -o "$out" "$src" || exit 1; src=$out;; esac; exec caelestia wallpaper -N -p "$src"', "sh", src, `${root.cacheDir}/cover-${Qt.md5(root.art)}`];
        genProc.running = true;
    }

    function apply(art: string, data: string): void {
        Colours.loadAlbum(data);
        Colours.albumActive = true;
        root.appliedArt = art;
    }

    function clear(): void {
        releaseTimer.stop();
        Colours.albumActive = false;
        root.appliedArt = "";
    }

    onArtChanged: debounce.restart()
    onPlayingChanged: debounce.restart()
    onEnabledChanged: debounce.restart()

    // The mode switched while an album's colours were up: they are worked out again in the new one
    Connections {
        function onCurrentLightChanged(): void {
            debounce.restart();
        }

        target: Colours
    }

    Timer {
        id: debounce

        interval: 400
        onTriggered: root.update()
    }

    // Paused or stopped: the wallpaper's colours come back, but not for a short pause
    Timer {
        id: releaseTimer

        interval: 6000
        onTriggered: root.clear()
    }

    Process {
        id: genProc

        property string art
        property string key
        property bool again

        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (!out.startsWith("{"))
                    return;
                try {
                    JSON.parse(out);
                } catch (e) {
                    return;
                }
                const s = Object.assign({}, root.schemes);
                s[genProc.key] = out;
                root.schemes = s;
                // Still the track this was for, and still wanted
                if (root.enabled && root.playing && root.art === genProc.art)
                    root.apply(genProc.art, out);
            }
        }

        onRunningChanged: {
            if (!running && again) {
                again = false;
                debounce.restart();
            }
        }
    }

    FileView {
        id: store

        path: `${Paths.state}/album-colours.json`
        printErrors: false
        onLoaded: {
            try {
                root.enabled = JSON.parse(text()).enabled === true;
            } catch (e) {
                // Never switched on
            }
        }
    }

    IpcHandler {
        function toggle(): void {
            root.setEnabled(!root.enabled);
        }

        function on(): void {
            root.setEnabled(true);
        }

        function off(): void {
            root.setEnabled(false);
        }

        // What it is working from and whether its colours are up, for checking on it
        function status(): string {
            return JSON.stringify({
                enabled: root.enabled,
                playing: root.playing,
                art: root.art,
                applied: Colours.albumActive,
                primary: Colours.palette.m3primary.toString()
            });
        }

        target: "albumColours"
    }
}
