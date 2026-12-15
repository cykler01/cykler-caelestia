import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): one app in the dock. A dot under it for each open window (up to three), the one with
// focus drawn longer. A click brings the app up, or starts it when nothing of it is open; clicking
// it again while it has focus goes on to its next window. A middle click starts another one
Item {
    id: root

    required property var dock
    required property var item
    required property real size

    readonly property int windowCount: root.item?.windows?.length ?? 0
    readonly property bool focused: root.item?.windows?.some(w => (w.focusHistoryID ?? -1) === 0) ?? false
    readonly property string iconName: root.item?.entry?.icon ?? DesktopEntries.heuristicLookup(root.item?.className ?? "")?.icon ?? ""

    implicitWidth: root.size + Tokens.padding.small * 2
    implicitHeight: root.size + Tokens.padding.small * 2

    StateLayer {
        radius: Tokens.rounding.large
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: event => {
            if (event.button === Qt.MiddleButton)
                root.dock.launchNew(root.item.key);
            else
                root.dock.activate(root.item.key);
        }
    }

    IconImage {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -Tokens.padding.small / 2
        implicitSize: root.size
        asynchronous: true
        source: Quickshell.iconPath(root.iconName, "application-x-executable")
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 1
        spacing: 3

        Repeater {
            model: Math.min(3, root.windowCount)

            StyledRect {
                required property int index

                readonly property bool active: root.focused && index === 0

                implicitWidth: active ? 12 : 5
                implicitHeight: 5
                radius: 2.5
                color: active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant

                Behavior on implicitWidth {
                    Anim {}
                }
            }
        }
    }
}
