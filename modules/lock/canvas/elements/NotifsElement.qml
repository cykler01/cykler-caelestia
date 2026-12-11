import QtQuick
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.lock

// NOTE(fork): the lock screen's notification dock as an element of its own, filling its box, so
// notifications can be read and cleared on any layout rather than only one whose widget column
// happens to hold them (WidgetsElement.qml). The dock itself, with its clear-all and the dino game
// when it's empty, is the same one the widget column draws (NotifDock.qml)
Item {
    id: root

    property real s: 1
    property var opts: ({})
    property var lock: null

    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.extraLarge
        color: (root.opts.card ?? true) ? Colours.tPalette.m3surfaceContainer : "transparent"
        clip: true

        NotifDock {
            lock: root.lock
        }
    }
}
