import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): the drag select plugin (plugins.dragSelect). Dragging across the bare wallpaper draws a
// selection box like the one on other desktops. It selects nothing: it is only there to be played
// with. Driven by the wallpaper's MouseArea in Background.qml, which calls begin/update/end
Item {
    id: root

    property bool dragging
    property real startX
    property real startY
    property real endX
    property real endY

    function begin(x: real, y: real): void {
        startX = endX = x;
        startY = endY = y;
    }

    function update(x: real, y: real): void {
        endX = Math.max(0, Math.min(width, x));
        endY = Math.max(0, Math.min(height, y));
        dragging = true;
    }

    function end(): void {
        dragging = false;
    }

    StyledRect {
        x: Math.min(root.startX, root.endX)
        y: Math.min(root.startY, root.endY)
        width: Math.abs(root.endX - root.startX)
        height: Math.abs(root.endY - root.startY)

        radius: Tokens.rounding.extraSmall
        color: Qt.alpha(Colours.palette.m3primary, 0.18)
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3primary, 0.85)

        // Shows at once when the drag starts and fades out once it is let go, where it was left
        opacity: root.dragging ? 1 : 0

        Behavior on opacity {
            enabled: !root.dragging && PowerSaving.animations

            NumberAnimation {
                duration: Tokens.anim.durations.normal
                easing.type: Easing.OutCubic
            }
        }
    }
}
