import QtQuick
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    anchors.centerIn: parent

    // NOTE(fork): in a tile taller than it is wide the icon sits above the reading rather than beside
    // it, which in a narrow tile was squeezed into a strip with the description cut short
    readonly property bool tall: (root.parent?.height ?? 0) > (root.parent?.width ?? 0) * 1.1
    readonly property real gap: root.tall ? Tokens.spacing.small : Tokens.spacing.largeIncreased

    implicitWidth: root.tall ? Math.max(icon.implicitWidth, info.implicitWidth) : icon.implicitWidth + info.implicitWidth + root.gap
    implicitHeight: (root.tall ? icon.implicitHeight + info.implicitHeight + root.gap : Math.max(icon.implicitHeight, info.implicitHeight)) + Tokens.padding.largeIncreased * 2

    Component.onCompleted: Weather.reload()

    MaterialIcon {
        id: icon

        x: root.tall ? (root.width - width) / 2 : 0
        y: root.tall ? (root.height - icon.implicitHeight - info.implicitHeight - root.gap) / 2 : (root.height - height) / 2

        animate: true
        text: Weather.icon
        color: Colours.palette.m3secondary
        fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.6).build()
    }

    Column {
        id: info

        x: root.tall ? (root.width - width) / 2 : icon.implicitWidth + root.gap
        y: root.tall ? icon.y + icon.implicitHeight + root.gap : (root.height - height) / 2

        spacing: Tokens.spacing.extraSmall

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter

            animate: true
            text: Weather.temp
            color: Colours.palette.m3primary
            font: Tokens.font.headline.builders.medium.width(110).weight(Font.DemiBold).build()
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter

            animate: true
            text: Weather.description
            font: Tokens.font.body.small

            elide: Text.ElideRight
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            horizontalAlignment: Text.AlignHCenter
            width: Math.min(implicitWidth, root.parent.width - (root.tall ? 0 : icon.implicitWidth + root.gap) - Tokens.padding.extraLargeIncreased)
        }
    }
}
