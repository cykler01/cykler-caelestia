pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

// NOTE(fork): where the Performance tab's process viewer button sits. A real Config property
// would need a plugin rebuild for what's otherwise a pure QML feature, so this is its own small
// JSON store instead, the same pattern services/LockGreeting.qml already uses.
Singleton {
    id: root

    readonly property string path: `${Paths.config}/performance-prefs.json`
    readonly property list<string> corners: ["topLeft", "topRight", "bottomLeft", "bottomRight"]
    readonly property string defaultCorner: "topRight"

    property bool loaded
    property string corner: root.defaultCorner

    function setCorner(value: string): void {
        const next = root.corners.includes(value) ? value : root.defaultCorner;
        if (root.corner === next)
            return;
        root.corner = next;
        root.write();
    }

    function write(): void {
        storage.setText(JSON.stringify({
            corner: root.corner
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
                const data = JSON.parse(text());
                root.corner = root.corners.includes(data.corner) ? data.corner : root.defaultCorner;
            } catch (e) {
                root.corner = root.defaultCorner;
            }
            root.loaded = true;
        }
        onLoadFailed: err => {
            root.corner = root.defaultCorner;
            root.loaded = true;
            if (err === FileViewError.FileNotFound)
                Qt.callLater(() => setText("{}"));
        }
    }
}
