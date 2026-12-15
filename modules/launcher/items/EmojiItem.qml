import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): a row of the launcher's emoji picker: the glyph itself where the other rows have their
// icon, then its names and tags
Item {
    id: root

    required property var modelData
    required property var list

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.modelData?.onClicked(root.list)
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        Item {
            id: glyphBox

            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: Math.max(implicitHeight, glyph.implicitWidth)
            implicitHeight: parent.height

            StyledText {
                id: glyph

                anchors.centerIn: parent
                text: root.modelData?.glyph ?? ""
                font.pointSize: Tokens.font.body.medium.pointSize * 1.6
            }
        }

        StyledText {
            anchors.left: glyphBox.right
            anchors.right: parent.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.verticalCenter: parent.verticalCenter

            text: root.modelData?.text ?? ""
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }
    }
}
