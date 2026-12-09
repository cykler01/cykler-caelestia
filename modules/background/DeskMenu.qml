pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services

// NOTE(fork): the desktop's right-click menu. Most of it opens the desktop editor (DeskEditor.qml),
// on the page that does the job: the desktop and its widgets, or the settings of one of the shell's
// panels. Changing the wallpaper is the exception and still goes to the launcher's wallpaper
// switcher, the same one a press and hold on the wallpaper opens. A press anywhere off the menu
// puts it away
Item {
    id: root

    property bool open
    property point at

    // The editor page the choice opens on: "" for the desktop itself, "widgets", one of the panels
    // ("utilities", "taskbar", "dashboard", "sidebar"), or "wallpaper" for the launcher's switcher
    signal chosen(page: string)

    function popup(x: real, y: real): void {
        root.at = Qt.point(x, y);
        root.open = true;
    }

    visible: menu.opacity > 0

    MouseArea {
        anchors.fill: parent
        enabled: root.open
        acceptedButtons: Qt.AllButtons
        onPressed: root.open = false
    }

    StyledRect {
        id: menu

        // Opens down and to the right of the pointer, turned back where that would leave the screen
        x: Math.max(Tokens.padding.small, Math.min(root.at.x, root.width - width - Tokens.padding.small))
        y: Math.max(Tokens.padding.small, Math.min(root.at.y, root.height - height - Tokens.padding.small))
        implicitWidth: Math.max(220, column.implicitWidth + Tokens.padding.extraSmall * 2)
        implicitHeight: column.implicitHeight + Tokens.padding.extraSmall * 2
        width: implicitWidth
        height: implicitHeight
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerLow
        enabled: root.open
        opacity: root.open ? 1 : 0
        transformOrigin: Item.TopLeft
        scale: root.open ? 1 : 0.92

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Elevation {
            anchors.fill: parent
            z: -1
            radius: parent.radius
            level: 2
        }

        ColumnLayout {
            id: column

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall
            spacing: 0

            Entry {
                icon: "edit"
                text: Tr.tr("Edit desktop")
                page: ""
            }

            Entry {
                icon: "widgets"
                text: Tr.tr("Add widgets")
                page: "widgets"
            }

            Entry {
                icon: "subtitles"
                text: Tr.tr("Desktop text")
                page: "text"
            }

            Divider {}

            Entry {
                icon: "construction"
                text: Tr.tr("Customise utilities")
                page: "utilities"
            }

            Entry {
                icon: "dock_to_bottom"
                text: Tr.tr("Customise taskbar")
                page: "taskbar"
            }

            Entry {
                icon: "dashboard"
                text: Tr.tr("Customise dashboard")
                page: "dashboard"
            }

            Entry {
                icon: "dock_to_right"
                text: Tr.tr("Customise sidebar")
                page: "sidebar"
            }

            Divider {}

            Entry {
                icon: "wallpaper"
                text: Tr.tr("Change wallpaper")
                page: "wallpaper"
            }
        }
    }

    component Divider: Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.medium
        Layout.rightMargin: Tokens.padding.medium
        Layout.topMargin: Tokens.padding.extraSmall
        Layout.bottomMargin: Tokens.padding.extraSmall
        implicitHeight: 1
        color: Colours.palette.m3outlineVariant
    }

    component Entry: Item {
        id: entry

        required property string icon
        required property string text
        required property string page

        Layout.fillWidth: true
        implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: row.implicitHeight + Tokens.padding.small * 2

        StateLayer {
            radius: Tokens.rounding.medium
            onClicked: {
                root.open = false;
                root.chosen(entry.page);
            }
        }

        RowLayout {
            id: row

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.medium
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: entry.icon
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                text: entry.text
                font: Tokens.font.body.medium
            }
        }
    }
}
