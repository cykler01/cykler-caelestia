pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services
import qs.utils

// NOTE(fork): the desktop's right-click menu. What it shows, and in what order, is the
// background.deskMenu list, set in Nexus > Panels > Right-click menu; the entries themselves are in
// utils/DeskMenuCatalog.qml and Background.qml carries out the one picked. By default it is the
// desktop editor's pages (DeskEditor.qml) and the launcher's wallpaper switcher; screen tools, apps,
// lock and the session menu can be switched on. A press anywhere off the menu puts it away
Item {
    id: root

    property bool open
    property point at

    // The id of the entry picked, one of DeskMenuCatalog's. Background.qml carries it out
    signal chosen(entryId: string)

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

            // Built from background.deskMenu, in its order, through DeskMenuCatalog
            Repeater {
                model: DeskMenuCatalog.shown(Config.background.deskMenu.values)

                Loader {
                    id: slot

                    required property string modelData

                    Layout.fillWidth: true
                    sourceComponent: slot.modelData === "divider" ? dividerComp : entryComp

                    Component {
                        id: dividerComp

                        Divider {}
                    }

                    Component {
                        id: entryComp

                        Entry {
                            entryId: slot.modelData
                        }
                    }
                }
            }
        }
    }

    // Screen tools take their picture of the screen as they start, so they wait for the menu to
    // have faded out of it first
    Timer {
        id: deferred

        property string entryId

        interval: 220
        onTriggered: root.chosen(entryId)
    }

    component Divider: Item {
        implicitHeight: 1 + Tokens.padding.extraSmall * 2

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.padding.medium
            implicitHeight: 1
            color: Colours.palette.m3outlineVariant
        }
    }

    component Entry: Item {
        id: entry

        required property string entryId

        implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: row.implicitHeight + Tokens.padding.small * 2

        StateLayer {
            radius: Tokens.rounding.medium
            onClicked: {
                root.open = false;
                if (DeskMenuCatalog.capturesScreen(entry.entryId)) {
                    deferred.entryId = entry.entryId;
                    deferred.restart();
                } else {
                    root.chosen(entry.entryId);
                }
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
                text: DeskMenuCatalog.iconFor(entry.entryId)
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                text: DeskMenuCatalog.labelFor(entry.entryId)
                font: Tokens.font.body.medium
            }
        }
    }
}
