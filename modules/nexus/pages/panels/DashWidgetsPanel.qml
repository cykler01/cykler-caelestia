pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard
import qs.modules.nexus.common

// Settings > Panels > Dashboard > Widgets. The home page is a grid of tiles edited right on the
// dashboard (modules/dashboard/DashGrid.qml); this only says how, and keeps the grid's size and a
// way back to the default layout
PageBase {
    id: root

    title: Tr.tr("Widgets")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Layout")
        }

        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: hint.implicitHeight + Tokens.padding.large * 2

            RowLayout {
                id: hint

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: "touch_app"
                    color: Colours.palette.m3primary
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Edit the home page right on the dashboard: hold any tile, or press the pencil on the shortcuts tile. Drag tiles to move them, drag a corner to resize, and drag new cards, quick toggles, sliders and widgets in from the tray underneath.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                }
            }
        }

        SectionHeader {
            text: Tr.tr("Grid")
        }

        StepperRow {
            first: true
            // SEARCH: grid width cells across dashboard
            label: Tr.tr("Columns")
            subtext: Tr.tr("How many cells across the home page is")
            value: Config.dashboard.gridColumns
            from: Math.max(4, ...Config.dashboard.grid.values.map(e => e.x + e.w))
            to: 16
            stepSize: 1
            onMoved: v => GlobalConfig.dashboard.gridColumns = Math.round(v)
        }

        StepperRow {
            last: true
            // SEARCH: grid height cells down dashboard
            label: Tr.tr("Rows")
            subtext: Tr.tr("How many cells down the home page is")
            value: Config.dashboard.gridRows
            from: Math.max(2, ...Config.dashboard.grid.values.map(e => e.y + e.h))
            to: 12
            stepSize: 1
            onMoved: v => GlobalConfig.dashboard.gridRows = Math.round(v)
        }

        TextButton {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: Tokens.spacing.medium
            text: Tr.tr("Reset layout")
            type: TextButton.Tonal
            onClicked: DashTiles.resetLayout()
        }
    }
}
