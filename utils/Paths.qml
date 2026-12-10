pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config

Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string pictures: Quickshell.env("XDG_PICTURES_DIR") || `${home}/Pictures`
    readonly property string videos: Quickshell.env("XDG_VIDEOS_DIR") || `${home}/Videos`
    readonly property string desktop: Quickshell.env("XDG_DESKTOP_DIR") || `${home}/Desktop`
    readonly property string documents: Quickshell.env("XDG_DOCUMENTS_DIR") || `${home}/Documents`

    readonly property string data: `${Quickshell.env("XDG_DATA_HOME") || `${home}/.local/share`}/caelestia`
    readonly property string state: `${Quickshell.env("XDG_STATE_HOME") || `${home}/.local/state`}/caelestia`
    readonly property string cache: `${Quickshell.env("XDG_CACHE_HOME") || `${home}/.cache`}/caelestia`
    readonly property string config: `${Quickshell.env("XDG_CONFIG_HOME") || `${home}/.config`}/caelestia`

    // Session scoped: /run is wiped on reboot and on logout, so state kept here
    // does not outlive the compositor session it belongs to.
    readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    readonly property string imagecache: `${cache}/imagecache`
    readonly property string notifimagecache: `${imagecache}/notifs`
    readonly property string assetsdir: `${data}/assets`
    readonly property string wallsdir: Quickshell.env("CAELESTIA_WALLPAPERS_DIR") || absolutePath(GlobalConfig.paths.wallpaperDir)
    readonly property string recsdir: Quickshell.env("CAELESTIA_RECORDINGS_DIR") || `${videos}/Recordings`
    readonly property string musicdir: absolutePath(GlobalConfig.paths.musicDir)
    readonly property string libdir: Quickshell.env("CAELESTIA_LIB_DIR") || "/usr/lib/caelestia"

    function toLocalFile(path: url): string {
        path = Qt.resolvedUrl(path);
        return path.toString() ? CUtils.toLocalFile(path) : "";
    }

    function absolutePath(path: string): string {
        // `root:` refers to the shell's own directory, e.g. root:/assets/dino.png
        if (path.startsWith("root:/"))
            return Quickshell.shellPath(path.slice(6));

        return toLocalFile(path.replace(/~|(\$({?)HOME(}?))+/, home));
    }

    function shortenHome(path: string): string {
        return path.replace(home, "~");
    }

    // The folder a file sits in. For handing to a file manager, which wants a directory
    // and errors out ("trying to open a file as a folder") when given the file itself.
    function parentDir(path: string): string {
        const cut = path.lastIndexOf("/");
        if (cut < 0)
            return path;
        // Keep the slash for a file at the root, or this returns an empty string
        return cut === 0 ? "/" : path.slice(0, cut);
    }
}
