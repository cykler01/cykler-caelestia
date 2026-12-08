pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.dashboard

// NOTE(fork): the tiles the dashboard can have and doesn't yet, in the desk editor's drawer, each
// drawn as it really looks (the dashboard's own tile, in DashGrid's preview mode) rather than as an
// icon and a name. A tap puts it on the dashboard in the first place it fits; from there it is moved
// and resized on the dashboard itself. The dashboard is in another window, so tiles can't be dragged
// across to it
ColumnLayout {
    id: root

    required property var screenState

    property string group: "cards"
    // Tiles are drawn as large as two side by side allow, and never larger than on the dashboard
    readonly property real slot: (root.width - Tokens.spacing.medium) / 2

    readonly property var available: {
        const on = Config.dashboard.grid.values.map(e => e.id);
        return DashTiles.allIds.filter(id => DashTiles.groupOf(id) === root.group && !on.includes(id));
    }

    spacing: Tokens.spacing.small

    // The groups, as the dashboard's own tray has them, two by two. A Flow here, sized by the
    // column it sits in, sent the layout round in circles and froze the shell
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        rowSpacing: Tokens.spacing.extraSmall
        columnSpacing: Tokens.spacing.extraSmall

        Repeater {
            model: DashTiles.groups

            StyledRect {
                id: tab

                required property var modelData
                readonly property bool current: root.group === modelData.id

                Layout.fillWidth: true
                implicitWidth: tabRow.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: 34
                radius: height / 2
                color: tab.current ? Colours.palette.m3secondaryContainer : "transparent"

                Behavior on color {
                    CAnim {}
                }

                StateLayer {
                    radius: tab.radius
                    color: tab.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                    onClicked: root.group = tab.modelData.id
                }

                RowLayout {
                    id: tabRow

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        text: tab.modelData.icon
                        color: tab.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledText {
                        text: tab.modelData.name
                        color: tab.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.large
                    }
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.small
        text: root.available.length > 0 ? Tr.tr("Drag one onto the dashboard, or tap it to drop it in the first free space") : Tr.tr("Everything here is on the dashboard already")
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.small
        wrapMode: Text.Wrap
    }

    // Kept out of the column's own layout pass for the same reason: the column only reads the
    // height the tiles came to at the width it was given
    Item {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.small
        implicitHeight: tiles.implicitHeight

        Flow {
            id: tiles

            width: parent.width
            spacing: Tokens.spacing.medium

            Repeater {
                model: root.available

                Item {
                    id: entry

                    required property string modelData
                    readonly property var info: DashTiles.info(modelData)
                readonly property real shrink: Math.min(1, root.slot / Math.max(1, preview.implicitWidth))

                    implicitWidth: Math.max(preview.width * entry.shrink, label.implicitWidth)
                    implicitHeight: preview.height * entry.shrink + Tokens.spacing.small + label.implicitHeight

                    // The tile itself, shrunk; nothing in it can be pressed from here
                    Item {
                        id: frame

                        width: preview.width * entry.shrink
                        height: preview.height * entry.shrink
                        scale: area.dragging ? 0.9 : area.pressed ? 0.95 : area.containsMouse ? 1.03 : 1
                        opacity: area.dragging ? 0.4 : 1

                        Behavior on scale {
                            Anim {
                                type: Anim.FastSpatial
                            }
                        }

                        DashGrid {
                            id: preview

                            width: implicitWidth
                            height: gridHeight
                            scale: entry.shrink
                            transformOrigin: Item.TopLeft
                            enabled: false
                            screenState: root.screenState
                            facePicker: null
                            previewId: entry.modelData
                        }

                        StyledRect {
                            anchors.fill: parent
                            anchors.margins: -Tokens.spacing.extraSmall
                            radius: Tokens.rounding.large
                            color: "transparent"
                            border.width: 2
                            border.color: Colours.palette.m3primary
                            opacity: area.containsMouse ? 1 : 0

                            Behavior on opacity {
                                Anim {
                                    type: Anim.FastEffects
                                }
                            }
                        }

                        // Tapped, it goes in the first place it fits; dragged, it goes where it is
                        // dropped on the dashboard. The button being held keeps the pointer here even
                        // over the dashboard's window, so this passes it on (ScreenState.deskDrag*)
                        MouseArea {
                            id: area

                            property point press
                            property bool dragging

                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: area.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            onPressed: e => area.press = Qt.point(e.x, e.y)
                            onPositionChanged: e => {
                                const s = root.screenState;
                                if (!area.pressed || !s)
                                    return;
                                if (!area.dragging) {
                                    if (Math.hypot(e.x - area.press.x, e.y - area.press.y) < 6)
                                        return;
                                    area.dragging = true;
                                    s.deskDragGrab = Qt.point(area.press.x / width, area.press.y / height);
                                    s.deskDragPos = area.mapToItem(null, e.x, e.y);
                                    s.deskDragId = entry.modelData;
                                    return;
                                }
                                s.deskDragPos = area.mapToItem(null, e.x, e.y);
                            }
                            onReleased: {
                                const s = root.screenState;
                                if (area.dragging) {
                                    area.dragging = false;
                                    if (s) {
                                        s.deskDragDropped();
                                        s.deskDragId = "";
                                    }
                                    return;
                                }
                                if (!DashTiles.add(entry.modelData))
                                    Toaster.toast(Tr.tr("No room for %1").arg(entry.info.name), Tr.tr("Make the grid bigger, or take a tile off first"), "grid_off", Toast.Warning);
                            }
                            onCanceled: {
                                area.dragging = false;
                                if (root.screenState)
                                    root.screenState.deskDragId = "";
                            }
                        }
                    }

                    StyledText {
                        id: label

                        anchors.top: frame.bottom
                        anchors.topMargin: Tokens.spacing.small
                        text: entry.info.name
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.medium
                    }
                }
            }
        }
    }
}
