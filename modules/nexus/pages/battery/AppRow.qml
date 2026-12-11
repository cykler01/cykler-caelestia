import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): one app, website or category in the screen time and battery use lists: its icon and
// name, a bar for its share against the largest, and a figure on the right. Clickable ones open
// the app's or site's own page
Item {
    id: root

    // An app id, a "site:<domain>" id, or "" for a category (which sets label and symbol instead)
    property string appId
    property string label: Usage.nameOf(root.appId)
    property string symbol: Usage.symbolOf(root.appId)
    // 0..1 of the bar
    required property real fraction
    required property string detail
    // NOTE(fork): a second line under the name, for when it was used ("3 visits · last at 14:32")
    property string subtext
    property bool clickable

    signal activated

    implicitHeight: row.implicitHeight + Tokens.padding.small * 2

    StateLayer {
        anchors.fill: parent
        anchors.leftMargin: -Tokens.padding.small
        anchors.rightMargin: -Tokens.padding.small
        radius: Tokens.rounding.medium
        enabled: root.clickable
        disabled: !root.clickable
        onClicked: root.activated()
    }

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.medium

        Item {
            implicitWidth: 32
            implicitHeight: 32

            IconImage {
                id: appIcon

                anchors.fill: parent
                visible: source.toString() !== ""
                asynchronous: true
                source: root.appId ? Usage.iconSource(root.appId) : ""
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: !appIcon.visible
                text: root.symbol
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.icon.large
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            RowLayout {
                Layout.fillWidth: true

                StyledText {
                    Layout.fillWidth: true
                    text: root.label
                    elide: Text.ElideRight
                    font: Tokens.font.body.small
                }

                StyledText {
                    text: root.detail
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: -Tokens.spacing.extraSmall
                visible: root.subtext !== ""
                text: root.subtext
                elide: Text.ElideRight
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: 6
                radius: 3
                color: Colours.palette.m3surfaceContainerHighest

                StyledRect {
                    // NOTE(fork): the share is what animates, not the width: a width follows the
                    // row being laid out too, so a row that was just made used to grow its bar
                    // from nothing each time the list was read again
                    property real shown: Math.max(0.02, Math.min(1, root.fraction))

                    width: parent.width * shown
                    height: parent.height
                    radius: 3
                    color: Colours.palette.m3primary

                    Behavior on shown {
                        Anim {}
                    }
                }
            }
        }

        MaterialIcon {
            visible: root.clickable
            text: "chevron_right"
            color: Colours.palette.m3outline
            font: Tokens.font.icon.medium
        }
    }
}
