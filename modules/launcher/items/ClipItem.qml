pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property string entryId
    required property string preview
    required property bool isImage
    required property bool pinned
    required property string ageText
    required property string ttlText
    property string filePath: ""
    required property var list

    readonly property bool isCurrent: ListView.isCurrentItem
    readonly property bool hasThumbnail: root.isImage && root.filePath.length > 0

    function onClicked(): void {
        const autoPaste = root.list?.screenState?.launcherClipboardMode ?? false;
        if (root.list?.screenState)
            root.list.screenState.launcher = false;
        if (autoPaste)
            Clipboard.pasteItem(root.entryId);
        else
            Clipboard.copyItem(root.entryId);
    }

    function metaText(): string {
        if (root.pinned)
            return root.ageText ? `${root.ageText} · ${Tr.tr("Pinned")}` : Tr.tr("Pinned");
        return [root.ageText, root.ttlText].filter(s => s.length > 0).join(" · ");
    }

    implicitHeight: root.hasThumbnail ? Math.round(Tokens.sizes.launcher.itemHeight * 1.65) : Tokens.sizes.launcher.itemHeight
    anchors.left: parent?.left
    anchors.right: parent?.right

    Keys.enabled: root.isCurrent
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.onClicked();
            event.accepted = true;
        } else if (event.key === Qt.Key_Delete) {
            Clipboard.removeItem(root.entryId);
            event.accepted = true;
        } else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_P) {
            Clipboard.togglePin(root.entryId);
            event.accepted = true;
        }
    }

    StateLayer {
        id: stateLayer

        radius: Tokens.rounding.large
        onClicked: root.onClicked()
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.topMargin: Tokens.padding.small
        anchors.bottomMargin: Tokens.padding.small

        StyledRect {
            id: thumbFrame

            visible: root.hasThumbnail
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: root.hasThumbnail ? Math.round(height * 1.45) : 0
            height: parent.height
            radius: Tokens.rounding.normal
            color: Colours.palette.m3surfaceContainerHigh
            clip: true

            Image {
                anchors.fill: parent
                source: root.hasThumbnail ? `file://${root.filePath}` : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                sourceSize.width: 240
                sourceSize.height: 160
            }
        }

        MaterialIcon {
            id: icon

            visible: !root.hasThumbnail
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.isImage ? "image" : "content_paste"
            fill: root.pinned ? 1 : 0
            color: root.pinned ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.builders.large.scale(1.3).build()
        }

        Item {
            anchors.left: root.hasThumbnail ? thumbFrame.right : icon.right
            anchors.right: actionRow.left
            anchors.leftMargin: Tokens.spacing.medium
            anchors.rightMargin: Tokens.spacing.small
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: previewText.implicitHeight + metaLabel.implicitHeight

            StyledText {
                id: previewText

                text: root.hasThumbnail ? Tr.tr("Image") : root.preview
                font: Tokens.font.body.medium
                elide: Text.ElideRight
                width: parent.width
            }

            StyledText {
                id: metaLabel

                text: root.metaText()
                font: Tokens.font.body.small
                color: root.pinned ? Colours.palette.m3primary : Colours.palette.m3outline
                elide: Text.ElideRight
                width: parent.width
                anchors.top: previewText.bottom
            }
        }

        Row {
            id: actionRow

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.extraSmall
            visible: stateLayer.containsMouse || root.isCurrent || root.pinned

            IconButton {
                icon: "keep"
                isToggle: true
                checked: root.pinned
                implicitWidth: 28
                implicitHeight: 28
                onClicked: Clipboard.togglePin(root.entryId)
            }

            IconButton {
                icon: "delete"
                implicitWidth: 28
                implicitHeight: 28
                visible: stateLayer.containsMouse || root.isCurrent
                onClicked: Clipboard.removeItem(root.entryId)
            }
        }
    }
}