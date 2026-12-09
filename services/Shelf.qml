pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// NOTE(fork): a drop shelf - somewhere to park files on the way from one place to another. Files
// dragged onto the notch (or the desktop shelf card) are held here by path, nothing is copied or
// moved, and dragged back out of either of them into whatever wants them.
//
// One list for the whole shell, so the notch on every monitor and the desktop card show the same
// files, and it is saved so the shelf survives a restart. A file that has gone by the time the
// shell starts again is dropped from it.
Singleton {
    id: root

    // [{ path, name, mime, isDir, isImage }]
    property var items: []
    readonly property int count: items.length

    // Set while a file is being dragged out of the shelf, so the shell's own drop targets do not
    // take it as a file arriving and offer to shelve it again
    property bool draggingOut

    // Brought up on request (`caelestia shell shelf peek`): with windows open the notch is tucked
    // into the bar and there is no other way to reach the shelf to drag something out of it
    property bool peek
    // How many of the notches' shelf bubbles the pointer is over: the shelf stays asked up while
    // it is being used, and goes back a few seconds after the pointer leaves it
    property int hoverRefs

    // Paths still to be looked at once the `file` call already running has answered
    property var pendingProbe: []

    function has(path: string): bool {
        return root.items.some(i => i.path === path);
    }

    // Takes urls as a drop hands them over: file:// urls, or plain paths
    function add(urls: var): void {
        const paths = [];
        for (const u of Array.from(urls ?? [])) {
            const s = u.toString();
            const path = s.startsWith("file://") ? Paths.toLocalFile(s) : s.startsWith("/") ? s : "";
            if (path && !root.has(path) && !paths.includes(path))
                paths.push(path);
        }
        if (paths.length === 0)
            return;

        // Up straight away under a guessed type, filled in once `file` has had a look
        root.items = root.items.concat(paths.map(p => root.entry(p, "")));
        root.save();
        root.probe(paths);
    }

    function remove(path: string): void {
        root.items = root.items.filter(i => i.path !== path);
        root.save();
    }

    function clear(): void {
        root.items = [];
        root.save();
    }

    // What a drag out hands over: a uri list, each path percent-encoded part by part so a # or a
    // space in a name survives
    function uriFor(path: string): string {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    function uriList(paths: var): string {
        return paths.map(p => root.uriFor(p)).join("\r\n") + "\r\n";
    }

    // A Material Symbols glyph for what a file is, for anything without a picture of its own
    function glyphFor(item: var): string {
        const mime = item.mime ?? "";
        const name = (item.name ?? "").toLowerCase();
        if (item.isDir)
            return "folder";
        if (mime.startsWith("image/"))
            return "image";
        if (mime.startsWith("video/"))
            return "movie";
        if (mime.startsWith("audio/"))
            return "music_note";
        if (mime === "application/pdf")
            return "picture_as_pdf";
        if (/zip|tar|compressed|x-7z|x-rar|x-xz|gzip|bzip/.test(mime))
            return "folder_zip";
        if (/\.(qml|js|ts|py|sh|fish|c|cpp|h|hpp|rs|go|java|json|toml|ya?ml|lua|css|html)$/.test(name))
            return "code";
        if (mime.startsWith("text/") || /document|msword|opendocument|rtf/.test(mime))
            return "description";
        return "draft";
    }

    function entry(path: string, mime: string): var {
        const name = path.slice(path.lastIndexOf("/") + 1) || path;
        return {
            path: path,
            name: name,
            mime: mime,
            isDir: mime === "inode/directory",
            isImage: mime ? mime.startsWith("image/") : Images.isValidImageByName(name.toLowerCase())
        };
    }

    // Asks `file` what each path is. One call for the lot; it answers a line per path, in order,
    // and anything it cannot open has gone and is taken off the shelf
    function probe(paths: var): void {
        if (paths.length === 0)
            return;
        if (probeProc.running) {
            root.pendingProbe = root.pendingProbe.concat(paths);
            return;
        }
        probeProc.paths = paths;
        probeProc.command = ["file", "-b", "-L", "--mime-type", "--"].concat(paths);
        probeProc.running = true;
    }

    function save(): void {
        store.setText(JSON.stringify({
            paths: root.items.map(i => i.path)
        }));
    }

    Process {
        id: probeProc

        property var paths: []

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                const found = {};
                probeProc.paths.forEach((p, i) => found[p] = (lines[i] ?? "").trim());

                const before = root.items.length;
                root.items = root.items.filter(i => !(i.path in found) || /^[\w.+-]+\/[\w.+-]+$/.test(found[i.path])).map(i => i.path in found ? root.entry(i.path, found[i.path]) : i);
                if (root.items.length !== before)
                    root.save();

                if (root.pendingProbe.length > 0) {
                    const next = root.pendingProbe;
                    root.pendingProbe = [];
                    root.probe(next);
                }
            }
        }
    }

    FileView {
        id: store

        path: `${Paths.state}/shelf.json`
        printErrors: false
        onLoaded: {
            try {
                const paths = (JSON.parse(text()).paths ?? []).filter(p => typeof p === "string" && p.startsWith("/"));
                root.items = paths.map(p => root.entry(p, ""));
                root.probe(paths);
            } catch (e) {
                // Nothing shelved yet
            }
        }
    }

    Timer {
        running: root.peek && root.hoverRefs <= 0 && !root.draggingOut
        interval: 5000
        onTriggered: root.peek = false
    }

    IpcHandler {
        function peek(): void {
            root.peek = !root.peek;
        }

        function clear(): void {
            root.clear();
        }

        function add(path: string): void {
            root.add([path]);
        }

        function list(): string {
            return root.items.map(i => i.path).join("\n");
        }

        target: "shelf"
    }
}
