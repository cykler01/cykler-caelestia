pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// A row of choices with one selected, e.g. Off / Keep / On or Today / 7 days (fork feature).
// The selection is drawn from `value` rather than any toggle state of its own, so it always
// matches the setting even when the selected choice is clicked again.
//
// NOTE(fork): one track with a single selection pill that slides from choice to choice, the way
// Material's segmented control moves. It used to be a row of separate buttons, each changing its own
// colour and corners when the selection moved: the colours crossfaded (two half-lit choices at once
// for a moment) while the corners jumped straight from tight to round, which flashed a square-cornered
// button mid-switch. With one pill there is only ever one selection to draw
Item {
    id: root

    // [{ text, icon?, value }]
    required property var options
    property string value
    property bool fillWidth

    signal picked(value: string)

    readonly property int selectedIndex: {
        for (let i = 0; i < root.options.length; i++)
            if (root.options[i].value === root.value)
                return i;
        return -1;
    }
    // itemAt() says nothing when the choices are made, so the count is read to look again once they are
    readonly property Item selectedItem: repeater.count > 0 && root.selectedIndex >= 0 ? repeater.itemAt(root.selectedIndex) : null

    readonly property real inset: Tokens.padding.extraSmall / 2

    implicitWidth: row.implicitWidth + root.inset * 2
    implicitHeight: row.implicitHeight + root.inset * 2

    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.full
        color: Colours.tPalette.m3surfaceContainerHigh
    }

    // The selection. Placed over its choice by binding to where that choice is, so a row that is
    // still being laid out simply lands the pill once it is; it only glides once it has been shown
    StyledRect {
        id: pill

        property bool placed

        x: root.selectedItem ? row.x + root.selectedItem.x : 0
        y: row.y
        width: root.selectedItem?.width ?? 0
        height: row.height
        radius: Tokens.rounding.full
        color: Colours.palette.m3primary
        visible: root.selectedItem !== null && width > 0

        onVisibleChanged: if (visible)
            Qt.callLater(() => pill.placed = true)

        Behavior on x {
            enabled: pill.placed

            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on width {
            enabled: pill.placed

            Anim {
                type: Anim.FastSpatial
            }
        }
    }

    RowLayout {
        id: row

        anchors.fill: parent
        anchors.margins: root.inset
        spacing: 0

        Repeater {
            id: repeater

            model: root.options

            Item {
                id: choice

                required property var modelData
                required property int index
                readonly property bool selected: root.selectedIndex === index
                readonly property color onColour: choice.selected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant

                Layout.fillWidth: root.fillWidth
                Layout.fillHeight: true
                implicitWidth: content.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: content.implicitHeight + Tokens.padding.small * 2

                StateLayer {
                    radius: Tokens.rounding.full
                    color: choice.onColour
                    onClicked: root.picked(choice.modelData.value)
                }

                RowLayout {
                    id: content

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        visible: !!choice.modelData.icon
                        text: choice.modelData.icon ?? ""
                        color: choice.onColour
                        fill: choice.selected ? 1 : 0
                        fontStyle: Tokens.font.icon.small

                        Behavior on fill {
                            Anim {
                                type: Anim.FastEffects
                            }
                        }
                    }

                    StyledText {
                        text: choice.modelData.text
                        color: choice.onColour
                        font: Tokens.font.body.small
                    }
                }
            }
        }
    }
}
