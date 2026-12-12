import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services

// NOTE(fork): asks to keep a display change that was just applied, as a box in the middle of
// Nexus rather than a bar on the monitors page. Anything applied has to be confirmed: a mode the
// hardware cannot show leaves a black screen with no way to undo it from the UI, so it reverts by
// itself when the countdown runs out. Over every page, so moving away does not hide the question.
Item {
    id: root

    anchors.fill: parent
    z: 5
    opacity: Monitors.confirming ? 1 : 0
    visible: opacity > 0

    Behavior on opacity {
        Anim {}
    }

    // Dims the window and swallows clicks, so nothing else changes while it asks
    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.large
        color: Qt.alpha(Colours.palette.m3scrim, 0.45)
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
    }

    StyledRect {
        id: card

        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.padding.extraLarge * 2, 420)
        implicitHeight: layout.implicitHeight + Tokens.padding.extraLarge * 2
        radius: Tokens.rounding.extraLarge
        color: Colours.palette.m3surfaceContainerHigh
        scale: Monitors.confirming ? 1 : 0.92

        Behavior on scale {
            Anim {}
        }

        ColumnLayout {
            id: layout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.extraLarge
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "timer"
                fontStyle: Tokens.font.icon.large
                color: Colours.palette.m3primary
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("Keep these display settings?")
                font: Tokens.font.title.medium
                color: Colours.palette.m3onSurface
                wrapMode: Text.WordWrap
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("Reverting in %1s").arg(Monitors.confirmSecondsLeft)
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                Layout.topMargin: Tokens.spacing.small
                spacing: Tokens.spacing.small

                TextButton {
                    type: TextButton.Text
                    isRound: true
                    horizontalPadding: Tokens.padding.large
                    text: Tr.tr("Revert")
                    onClicked: Monitors.revertChanges()
                }

                TextButton {
                    type: TextButton.Filled
                    isRound: true
                    horizontalPadding: Tokens.padding.large
                    text: Tr.tr("Keep")
                    onClicked: Monitors.keepChanges()
                }
            }
        }
    }
}
