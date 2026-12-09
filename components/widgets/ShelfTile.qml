pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): one file on the drop shelf (services/Shelf.qml): its thumbnail or icon, dragged out
// to hand the file to whatever it is dropped on. Hovering it uncovers a cross to take it off the
// shelf. Shared by the notch's shelf bubble and the desktop shelf card.
Item {
    id: root

    required property var item
    // The name under the tile, where there is room for one
    property bool showName
    property real size: 40

    readonly property bool hovered: hover.hovered

    implicitWidth: root.size
    implicitHeight: root.size + (root.showName ? nameText.implicitHeight + Tokens.spacing.extraSmall : 0)

    // A real drag out of the shell, as a file manager's would be: it carries the file's uri, and
    // only ever offers a copy, so nothing that takes it can move the file out from under the shelf
    Drag.active: drag.active
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction
    Drag.proposedAction: Qt.CopyAction
    Drag.mimeData: ({
            "text/uri-list": Shelf.uriList([root.item.path]),
            "text/plain": root.item.path
        })
    Drag.imageSource: root.item.isImage ? Shelf.uriFor(root.item.path) : ""
    Drag.onDragStarted: Shelf.draggingOut = true
    Drag.onDragFinished: Shelf.draggingOut = false

    HoverHandler {
        id: hover

        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    }

    DragHandler {
        id: drag

        target: null
    }

    StyledRect {
        id: plate

        width: root.size
        height: root.size
        anchors.horizontalCenter: parent.horizontalCenter
        radius: Tokens.rounding.small
        color: root.hovered ? Colours.tPalette.m3surfaceContainerHighest : "transparent"
        clip: true

        // A picture is shown as itself; anything else, or a picture that would not load, as a glyph
        Image {
            id: thumb

            anchors.fill: parent

            visible: root.item.isImage && status !== Image.Error
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: root.size * 2
            sourceSize.height: root.size * 2
            source: root.item.isImage ? Shelf.uriFor(root.item.path) : ""
            opacity: drag.active ? 0.4 : 1
        }

        MaterialIcon {
            anchors.centerIn: parent

            visible: !thumb.visible
            text: Shelf.glyphFor(root.item)
            color: Colours.palette.m3primary
            fill: 1
            opacity: drag.active ? 0.4 : 1
            fontStyle: Tokens.font.icon.builders.large.scale(Math.max(0.6, root.size / 48)).build()
        }
    }

    StyledRect {
        anchors.top: plate.top
        anchors.right: plate.right
        anchors.margins: -2

        visible: root.hovered && !drag.active
        implicitWidth: 16
        implicitHeight: 16
        radius: Tokens.rounding.full
        color: Colours.palette.m3errorContainer

        MaterialIcon {
            anchors.centerIn: parent
            text: "close"
            color: Colours.palette.m3onErrorContainer
            fontStyle: Tokens.font.icon.builders.small.scale(0.75).build()
        }

        TapHandler {
            onTapped: Shelf.remove(root.item.path)
        }
    }

    StyledText {
        id: nameText

        anchors.top: plate.bottom
        anchors.topMargin: Tokens.spacing.extraSmall
        anchors.horizontalCenter: parent.horizontalCenter

        visible: root.showName
        width: Math.max(root.size, root.width)
        horizontalAlignment: Text.AlignHCenter
        text: root.item.name
        elide: Text.ElideMiddle
        maximumLineCount: 1
        color: Colours.palette.m3onSurface
        font: Tokens.font.label.small
    }
}
