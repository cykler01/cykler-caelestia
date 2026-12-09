pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services
import qs.utils

// NOTE(fork): a light or dark colour scheme pinned to a wallpaper. Smart scheme picks the mode from
// how bright a wallpaper is, which doesn't always suit it; a wallpaper with a mode of its own gets
// that mode whenever it is put up, whichever way it is (Nexus, the launcher, `caelestia wallpaper`,
// a random pick). Wallpapers without one are left to smart scheme as before.
//
// Kept by wallpaper path in the state dir.
Singleton {
    id: root

    // { path: "dark" | "light" }
    property var modes: ({})

    readonly property string currentMode: root.modeFor(Wallpapers.actualCurrent)
    readonly property list<string> videoExtensions: ["mp4", "webm", "mkv", "mov", "m4v", "avi"]

    // "auto", "dark" or "light"
    function modeFor(path: string): string {
        return root.modes[path] ?? "auto";
    }

    // Smart scheme keeps its pick for each wallpaper in a cache file
    // (~/.cache/caelestia/wallpapers/<sha256>/smart.json). Writing the pinned mode in there means
    // everything that asks smart scheme gets it: putting the wallpaper up, a random pick, and the
    // launcher's colour preview, which otherwise showed the wallpaper in the mode smart scheme
    // guessed. Auto takes the mode back out, so smart scheme works it out afresh
    function pinSmart(path: string, mode: string): void {
        if (!path || !mode || root.isVideoFile(path))
            return;

        Quickshell.execDetached(["python3", "-c", `
import hashlib, json, os, sys
path, mode = sys.argv[1], sys.argv[2]
sha = hashlib.sha256()
with open(path, "rb") as f:
    for chunk in iter(lambda: f.read(65536), b""):
        sha.update(chunk)
cache = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "caelestia", "wallpapers", sha.hexdigest(), "smart.json")
try:
    opts = json.load(open(cache))
except Exception:
    opts = None
if mode in ("dark", "light"):
    if opts is None:
        opts = {"variant": "tonalspot"}
    opts["mode"] = mode
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    json.dump(opts, open(cache, "w"))
elif opts is not None:
    os.remove(cache)
`, path, mode]);
    }

    function setMode(path: string, mode: string): void {
        root.pinSmart(path, mode);
        const next = Object.assign({}, root.modes);
        if (mode === "dark" || mode === "light")
            next[path] = mode;
        else
            delete next[path];
        root.modes = next;
        store.setText(JSON.stringify(root.modes, null, 2));

        if (path !== Wallpapers.actualCurrent)
            return;
        if (root.isVideoFile(path))
            return;
        if (mode === "dark" || mode === "light")
            Quickshell.execDetached(["caelestia", "scheme", "set", "-m", mode]);
        else
            // Back to auto: let smart scheme decide for this wallpaper again
            Quickshell.execDetached(root.wallpaperCommand(path));
    }

    // The command that puts up a wallpaper, with its own mode applied straight after when it has
    // one, so smart scheme's pick never shows in between

    function isVideoFile(path: string): bool {
        const ext = path.split(".").pop()?.toLowerCase() ?? "";
        return root.videoExtensions.includes(ext);
    }

    function wallpaperCommand(path: string): list<string> {
        const mode = root.modes[path];
        const statePath = `${Paths.state}/wallpaper/path.txt`;
        const stateDir = `${Paths.state}/wallpaper`;
        const frameDir = `${Paths.cache}/wallpaper`;
        const framePath = `${frameDir}/video-frame.jpg`;
        const smartArgs = Wallpapers.smartArg.map(a => JSON.stringify(a)).join(" ");
        if (root.isVideoFile(path)) {
            const applyFrame = mode
                ? `caelestia wallpaper -f ${JSON.stringify(framePath)} --no-smart && caelestia scheme set -m "$2"`
                : `caelestia wallpaper -f ${JSON.stringify(framePath)} ${smartArgs}`;
            const fallbackMode = mode ? ` || caelestia scheme set -m "$2"` : "";
            const writeVideoPath = `printf '%s' "$1" > ${JSON.stringify(statePath)}`;
            const extract = `ffmpeg -loglevel error -y -ss 1 -i "$1" -frames:v 1 ${JSON.stringify(framePath)} 2>/dev/null || ffmpeg -loglevel error -y -ss 0 -i "$1" -frames:v 1 ${JSON.stringify(framePath)}`;
            const frameStep = `(command -v ffmpeg >/dev/null 2>&1 && (${extract}) && ${applyFrame})${fallbackMode} || true`;
            const cmd = [
                `mkdir -p ${JSON.stringify(stateDir)} ${JSON.stringify(frameDir)}`,
                writeVideoPath,
                frameStep,
                writeVideoPath
            ].join(" && ");
            return mode ? ["sh", "-c", cmd, "sh", path, mode] : ["sh", "-c", cmd, "sh", path];
        }
        if (!mode)
            return ["caelestia", "wallpaper", "-f", path, ...Wallpapers.smartArg];
        return ["sh", "-c", "caelestia wallpaper -f \"$1\" --no-smart && caelestia scheme set -m \"$2\"", "sh", path, mode];
    }

    function load(): void {
        try {
            const saved = JSON.parse(store.text() || "{}");
            root.modes = saved && typeof saved === "object" && !Array.isArray(saved) ? saved : {};
            // The cache can be cleared, or a pin made before this kept it there too
            for (const path in root.modes)
                root.pinSmart(path, root.modes[path]);
        } catch (e) {
            root.modes = {};
        }
    }

    Component.onCompleted: root.load()

    // A wallpaper put up some other way (a random pick, the CLI) went through smart scheme; once that
    // has settled, put the wallpaper's own mode back if it picked the other one
    Connections {
        function onActualCurrentChanged(): void {
            enforce.restart();
        }

        target: Wallpapers
    }

    Timer {
        id: enforce

        interval: 2500
        onTriggered: {
            const mode = root.modes[Wallpapers.actualCurrent];
            if (mode && Colours.currentLight !== (mode === "light"))
                Quickshell.execDetached(["caelestia", "scheme", "set", "-m", mode]);
        }
    }

    FileView {
        id: store

        path: `${Paths.state}/wallpaper-modes.json`
        printErrors: false
        blockLoading: true
        onLoaded: root.load()
    }
}
