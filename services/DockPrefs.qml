pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// NOTE(fork): the dock's settings (modules/dock). Kept in a small JSON store of its own rather than
// as Config properties, which would need a plugin rebuild for what is otherwise a QML feature, the
// same as services/PerformancePrefs.qml.
//
// enabled: off until turned on in Nexus → Panels → Dock
// style:   "attached" grows out of the bottom of the frame like the other panels; "floating" is a
//          pill of its own a little above the edge
// windows: "hide" gets out of the way whenever a window is over it; "reserve" keeps the space
//          free, so tiled windows sit above it. Either way a floating window over it puts it away
Singleton {
    id: root

    readonly property string path: `${Paths.config}/dock-prefs.json`
    readonly property list<string> styles: ["attached", "floating"]
    readonly property list<string> windowModes: ["hide", "reserve"]

    property bool loaded
    property bool enabled: false
    property string style: "attached"
    property string windows: "hide"

    function setEnabled(value: bool): void {
        if (root.enabled === value)
            return;
        root.enabled = value;
        root.write();
    }

    function setStyle(value: string): void {
        const next = root.styles.includes(value) ? value : root.styles[0];
        if (root.style === next)
            return;
        root.style = next;
        root.write();
    }

    function setWindows(value: string): void {
        const next = root.windowModes.includes(value) ? value : root.windowModes[0];
        if (root.windows === next)
            return;
        root.windows = next;
        root.write();
    }

    function apply(data: var): void {
        root.enabled = data?.enabled === true;
        root.style = root.styles.includes(data?.style) ? data.style : root.styles[0];
        root.windows = root.windowModes.includes(data?.windows) ? data.windows : root.windowModes[0];
    }

    function write(): void {
        storage.setText(JSON.stringify({
            enabled: root.enabled,
            style: root.style,
            windows: root.windows
        }, null, 4) + "\n");
    }

    FileView {
        id: storage

        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root.apply(JSON.parse(text()));
            } catch (e) {
                root.apply({});
            }
            root.loaded = true;
        }
        onLoadFailed: err => {
            root.apply({});
            root.loaded = true;
        }
    }
}
