pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services
import qs.modules.background

// --- Drop shelf: the same shelf the notch carries (services/Shelf.qml), out on the desktop. Drop
// files on it to park them, drag them back off into whatever wants them. A grid of tiles with their
// names, or a slim strip of tiles alone ---
WidgetCard {
    id: root

    readonly property bool strip: root.variant === "strip"
    property bool dropHovered

    title: Shelf.count > 0 ? Tr.tr("Shelf · %1").arg(Shelf.count) : Tr.tr("Shelf")
    icon: "inventory_2"
    padding: root.strip ? Tokens.padding.large : Tokens.padding.largeIncreased

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: Shelf.count === 0 || root.dropHovered ? (root.strip ? 52 : 110) : tiles.implicitHeight

        // Where to drop, while the shelf is empty or something is on its way in
        StyledRect {
            anchors.fill: parent

            visible: Shelf.count === 0 || root.dropHovered
            radius: Tokens.rounding.large
            color: root.dropHovered ? Qt.alpha(Colours.palette.m3primary, 0.18) : "transparent"
            border.width: 2
            border.color: root.dropHovered ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3outline, 0.6)

            RowLayout {
                anchors.centerIn: parent
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: root.dropHovered ? "move_to_inbox" : "file_open"
                    color: root.dropHovered ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                }

                StyledText {
                    text: root.dropHovered ? Tr.tr("Let go to shelve") : Tr.tr("Drop files here")
                    color: root.dropHovered ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.large
                }
            }
        }

        Flow {
            id: tiles

            anchors.left: parent.left
            anchors.right: parent.right

            visible: Shelf.count > 0 && !root.dropHovered
            spacing: root.strip ? Tokens.spacing.small : Tokens.spacing.medium
            clip: true

            Repeater {
                model: Shelf.items.slice().reverse()

                ShelfTile {
                    required property var modelData

                    item: modelData
                    size: root.strip ? 40 : 56
                    showName: !root.strip
                    width: root.strip ? 40 : 72
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: Shelf.count > 0 && !root.strip
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Drag a file out to use it")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }

        IconButton {
            icon: "delete_sweep"
            type: IconButton.Text
            padding: Tokens.padding.extraSmall / 2
            font: Tokens.font.icon.small
            onClicked: Shelf.clear()
        }
    }

    DropArea {
        parent: root
        anchors.fill: parent
        enabled: !root.preview
        keys: ["text/uri-list"]

        onEntered: drag => {
            if (Shelf.draggingOut) {
                drag.accepted = false;
                return;
            }
            root.dropHovered = true;
        }
        onExited: root.dropHovered = false
        onDropped: drop => {
            root.dropHovered = false;
            if (Shelf.draggingOut || !drop.hasUrls)
                return;
            Shelf.add(drop.urls);
            // A copy, never a move: the file stays where it was, the shelf only points at it
            drop.accept(Qt.CopyAction);
        }
    }
}
