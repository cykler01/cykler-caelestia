pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Models
import qs.services
import qs.utils

Searcher {
    id: root

    readonly property string currentNamePath: `${Paths.state}/wallpaper/path.txt`
    readonly property list<string> smartArg: GlobalConfig.services.smartScheme ? [] : ["--no-smart"]
    readonly property string fallback: Quickshell.shellPath("assets/wallpaper.webp")
    readonly property string screenPathsPath: `${Paths.state}/wallpaper-screens.json`
    readonly property bool perScreen: GlobalConfig.background.perScreenWallpapers

    // NOTE(fork): image and video wallpapers are kept apart so the pickers can filter
    // between static and animated ones only
    readonly property list<FileSystemEntry> staticList: staticWallpapers.entries
    readonly property list<FileSystemEntry> animatedList: animatedWallpapers.entries
    property string wallpaperMode: "static"
    property bool _modeInitialised: false

    property bool showPreview: false
    readonly property string current: showPreview ? previewPath : actualCurrent
    property string previewPath
    property string actualCurrent
    property bool previewColourLock
    property bool pendingPreviewClear
    // Screen name -> path for the screens given a wallpaper of their own (see perScreen above)
    property var screenPaths: ({})
    // The screen a preview was picked on, so only it shows the preview while per-screen is on
    property string previewScreen
    // The screen a random pick was asked for, kept once path.txt says which wallpaper it landed on
    property string randomScreen

    function pathFor(screenName: string): string {
        if (!root.perScreen || !screenName)
            return root.actualCurrent;
        return root.screenPaths[screenName] ?? root.actualCurrent;
    }

    // What a background window on this screen shows, preview included
    function displayFor(screenName: string): string {
        if (!root.showPreview)
            return root.pathFor(screenName);
        // NOTE(fork): with per-screen wallpapers on, a preview from the launcher only shows on the
        // screen the launcher is open on, since that is the screen picking it will set
        if (root.perScreen && root.previewScreen !== "")
            return root.previewScreen === screenName ? root.previewPath : root.pathFor(screenName);
        return root.previewPath;
    }

    function getCategoryFor(w: FileSystemEntry): string {
        let category = w.parentDir.slice(Paths.wallsdir.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function isVideo(path: string): bool {
        return WallpaperModes.isVideoFile(path);
    }

    function setWallpaperMode(mode: string): void {
        if (mode === "static" || mode === "animated")
            root.wallpaperMode = mode;
    }

    function setRandom(screenName = ""): void {
        // NOTE(fork): with per-screen wallpapers on, a random pick is for the screen that asked for
        // it. Which wallpaper it lands on is only known once the CLI has written path.txt, so it is
        // kept there and applied to that screen then (see the FileView below)
        if (root.perScreen && screenName)
            root.randomScreen = screenName;
        Quickshell.execDetached(["caelestia", "wallpaper", "-r", ...smartArg]);
    }

    function setScreenWallpaper(path: string, screenName: string): void {
        const next = Object.assign({}, root.screenPaths);
        next[screenName] = path;
        root.screenPaths = next;
        screenStore.setText(JSON.stringify(next, null, 2));
    }

    function setWallpaper(path: string, screenName = ""): void {
        root.randomScreen = "";
        if (root.perScreen && screenName)
            root.setScreenWallpaper(path, screenName);

        actualCurrent = path;
        root.wallpaperMode = root.isVideo(path) ? "animated" : "static";
        root._modeInitialised = true;
        // NOTE(fork): a wallpaper with a colour mode of its own gets it (WallpaperModes.qml)
        Quickshell.execDetached(WallpaperModes.wallpaperCommand(path));
    }

    function preview(path: string, screenName = ""): void {
        previewPath = path;
        previewScreen = screenName;
        showPreview = true;

        // NOTE(fork): one run at a time; a wallpaper highlighted while one is going is picked up
        // when it ends (see getPreviewColoursProc). Setting running again mid-run did nothing, so
        // scrolling past wallpapers left the preview on whichever one the run had started with
        if (Colours.scheme === "dynamic" && !getPreviewColoursProc.running) {
            getPreviewColoursProc.path = path;
            getPreviewColoursProc.running = true;
        }
    }

    function stopPreview(): void {
        showPreview = false;
        previewScreen = "";
        if (previewColourLock)
            pendingPreviewClear = true;
        else
            Colours.showPreview = false;
    }

    onPreviewColourLockChanged: {
        if (!previewColourLock && pendingPreviewClear) {
            pendingPreviewClear = false;
            Colours.showPreview = false;
        }
    }

    list: root.wallpaperMode === "animated" ? root.animatedList : root.staticList
    key: "relativePath"
    useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    IpcHandler {
        function get(): string {
            return root.actualCurrent;
        }

        function set(path: string): void {
            root.setWallpaper(path);
        }

        function list(): string {
            return [...staticWallpapers.entries, ...animatedWallpapers.entries].map(w => w.path).join("\n");
        }

        target: "wallpaper"
    }

    FileView {
        path: root.currentNamePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let wall = text().trim();
            if (!wall) {
                wall = root.fallback;
                Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
            }
            root.actualCurrent = wall;
            root.previewColourLock = false;
            if (!root._modeInitialised) {
                root.wallpaperMode = root.isVideo(wall) ? "animated" : "static";
                root._modeInitialised = true;
            }

            // NOTE(fork): a random pick asked for by one screen is kept for it now that path.txt
            // says which wallpaper it settled on
            if (root.randomScreen) {
                const screen = root.randomScreen;
                root.randomScreen = "";
                if (root.perScreen)
                    root.setScreenWallpaper(wall, screen);
            }
        }
        onLoadFailed: {
            root.actualCurrent = root.fallback;
            root.previewColourLock = false;
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
        }
    }

    // NOTE(fork): per-screen wallpapers, by screen name. path.txt above stays the wallpaper for
    // every screen without one of its own, so turning the option off puts the shared one back
    FileView {
        id: screenStore

        path: root.screenPathsPath
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                const saved = JSON.parse(text() || "{}");
                root.screenPaths = saved && typeof saved === "object" && !Array.isArray(saved) ? saved : {};
            } catch (e) {
                root.screenPaths = {};
            }
        }
    }

    FileSystemModel {
        id: staticWallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Images
    }

    FileSystemModel {
        id: animatedWallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Videos
    }

    Process {
        id: getPreviewColoursProc

        // The wallpaper this run is for, fixed when it starts
        property string path

        command: ["caelestia", "wallpaper", "-p", path, ...root.smartArg]
        stdout: StdioCollector {
            onStreamFinished: {
                // NOTE(fork): a run can outlast the preview, and is slowest straight after boot when
                // nothing is cached yet. Turning the preview back on after it had closed left the shell
                // stuck on the preview's colours, so a wallpaper picked from the launcher came up in the
                // last scheme's mode
                if (!root.showPreview)
                    return;
                Colours.load(text, true);
                Colours.showPreview = true;
            }
        }
        onExited: {
            if (root.showPreview && root.previewPath !== path && Colours.scheme === "dynamic") {
                path = root.previewPath;
                running = true;
            }
        }
    }
}
