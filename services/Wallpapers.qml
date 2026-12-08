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

    property bool showPreview: false
    readonly property string current: showPreview ? previewPath : actualCurrent
    property string previewPath
    property string actualCurrent
    property bool previewColourLock
    property bool pendingPreviewClear

    function getCategoryFor(w: FileSystemEntry): string {
        let category = w.parentDir.slice(Paths.wallsdir.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function setRandom(): void {
        Quickshell.execDetached(["caelestia", "wallpaper", "-r", ...smartArg]);
    }

    function setWallpaper(path: string): void {
        actualCurrent = path;
        // NOTE(fork): a wallpaper with a colour mode of its own gets it (WallpaperModes.qml)
        Quickshell.execDetached(WallpaperModes.wallpaperCommand(path));
    }

    function preview(path: string): void {
        previewPath = path;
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

    list: wallpapers.entries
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
            return root.list.map(w => w.path).join("\n");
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
        }
        onLoadFailed: {
            root.actualCurrent = root.fallback;
            root.previewColourLock = false;
            Quickshell.execDetached(["caelestia", "wallpaper", "-f", root.fallback, ...root.smartArg]);
        }
    }

    FileSystemModel {
        id: wallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Images | FileSystemModel.Videos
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
