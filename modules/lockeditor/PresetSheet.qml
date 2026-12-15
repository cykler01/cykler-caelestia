pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.lock.canvas

// The presets sheet: every ready-made lock screen (LockPresets) and the ones the user saved from
// the editor, each as a live miniature of itself drawn by the same canvas the lock uses. Picking
// one replaces what's being edited, which Undo brings back. The layout being edited can be saved
// as a preset of its own with the field at the top
StyledRect {
    id: root

    required property size screenSize
    // The layout being edited, saved as a user preset by the field at the top
    property var currentElements: []

    property bool saving: false
    property string presetName: ""
    property string confirmingDelete: ""

    // Three to a row, as big as fits in most of the screen's width
    readonly property real tileWidth: Math.floor(Math.max(160, Math.min(340, (root.screenSize.width * 0.8 - Tokens.padding.extraLarge * 2 - Tokens.spacing.large * 2) / 3)))
    readonly property real thumbHeight: Math.round(root.screenSize.height * root.thumbScale)
    readonly property real thumbScale: root.tileWidth / Math.max(1, root.screenSize.width)
    readonly property string wallpaper: (Config.lock.wallpaper ?? "") !== "" ? Config.lock.wallpaper : Wallpapers.current

    signal picked(id: string)
    signal dismissed

    function suggestedName(): string {
        const n = LockPresets.userPresets.length;
        return n === 0 ? Tr.tr("My lock screen") : Tr.tr("My lock screen %1").arg(n + 1);
    }

    function beginSave(): void {
        root.saving = true;
        root.presetName = root.suggestedName();
        Qt.callLater(() => nameField.forceActiveFocus());
    }

    function saveCurrent(): void {
        if (!root.saving)
            return;
        const name = root.presetName.trim() || root.suggestedName();
        LockPresets.saveUserPreset(name, root.currentElements);
        root.saving = false;
        root.presetName = "";
    }

    function removePreset(id: string): void {
        LockPresets.deleteUserPreset(id);
        if (root.confirmingDelete === id)
            root.confirmingDelete = "";
    }

    implicitWidth: root.tileWidth * 3 + Tokens.spacing.large * 2 + Tokens.padding.extraLarge * 2
    implicitHeight: Math.min(column.implicitHeight + Tokens.padding.extraLarge * 2, root.screenSize.height * 0.85)
    radius: Tokens.rounding.extraLarge
    color: Colours.palette.m3surfaceContainer

    // An outline rather than a drop shadow: a shadow would have the whole sheet, live previews and
    // all, redrawn through a layer every time any of them changed
    border.width: 1
    border.color: Colours.palette.m3outlineVariant

    MouseArea {
        anchors.fill: parent
    }

    Flickable {
        id: flick

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraLarge
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column

            width: flick.width
            spacing: Tokens.spacing.medium

            // The title, with the close button pinned to the right edge
            Item {
                Layout.fillWidth: true
                implicitHeight: Math.max(heading.implicitHeight, closeButton.implicitHeight)

                ColumnLayout {
                    id: heading

                    anchors.left: parent.left
                    anchors.right: closeButton.left
                    anchors.rightMargin: Tokens.spacing.medium
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Start from a preset")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.headline.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Replaces the current layout. Undo brings it back.")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }
                }

                EditorButton {
                    id: closeButton

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    tone: "plain"
                    onActivated: root.dismissed()
                }
            }

            // Save the layout being edited as one's own preset
            RowLayout {
                Layout.fillWidth: true
                visible: !root.saving
                spacing: Tokens.spacing.medium

                EditorButton {
                    icon: "bookmark_add"
                    text: Tr.tr("Save this layout as a preset")
                    onActivated: root.beginSave()
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Keeps a copy of what's being edited now, to come back to later.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.WordWrap
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.saving
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: nameField

                    Layout.fillWidth: true
                    verticalPadding: Tokens.padding.small
                    text: root.presetName
                    placeholderText: Tr.tr("Preset name")
                    onTextEdited: root.presetName = text
                    onEditingFinished: root.saveCurrent()
                }

                EditorButton {
                    icon: "check"
                    text: Tr.tr("Save")
                    tone: "primary"
                    onActivated: root.saveCurrent()
                }

                EditorButton {
                    icon: "close"
                    tone: "plain"
                    onActivated: {
                        root.saving = false;
                        root.presetName = "";
                    }
                }
            }

            // Saved by the user from this editor
            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.small
                visible: LockPresets.userPresets.length > 0
                text: Tr.tr("Your presets")
                color: Colours.palette.m3primary
                font: Tokens.font.label.large
            }

            GridLayout {
                Layout.fillWidth: true
                visible: LockPresets.userPresets.length > 0
                columns: 3
                rowSpacing: Tokens.spacing.large
                columnSpacing: Tokens.spacing.large

                Repeater {
                    model: LockPresets.userPresets.map(p => ({
                            id: p.id,
                            name: p.name,
                            note: Tr.tr("Saved from your own lock screen"),
                            user: true
                        }))

                    PresetTile {}
                }
            }

            // The ready-made presets shipped with the shell
            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.small
                visible: LockPresets.userPresets.length > 0
                text: Tr.tr("Built-in presets")
                color: Colours.palette.m3primary
                font: Tokens.font.label.large
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 3
                rowSpacing: Tokens.spacing.large
                columnSpacing: Tokens.spacing.large

                Repeater {
                    model: LockPresets.list

                    PresetTile {}
                }
            }
        }
    }

    // One preset, with its live miniature and name
    component PresetTile: Item {
        id: tile

        required property var modelData

        readonly property bool removable: tile.modelData.user === true
        readonly property bool confirming: root.confirmingDelete === tile.modelData.id

        Layout.alignment: Qt.AlignTop
        implicitWidth: root.tileWidth
        implicitHeight: tileColumn.implicitHeight

        ColumnLayout {
            id: tileColumn

            width: parent.width
            spacing: Tokens.spacing.small

            // The preset at the screen's own size over the lock's wallpaper, shrunk to the tile
            ClipRect {
                id: thumb

                Layout.preferredWidth: root.tileWidth
                Layout.preferredHeight: root.thumbHeight
                radius: Tokens.rounding.large

                Image {
                    anchors.fill: parent
                    source: root.wallpaper
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    // Small, so it comes out as soft as the lock's blur
                    sourceSize: Qt.size(96, 54)
                    smooth: true
                }

                Rectangle {
                    anchors.fill: parent
                    color: Colours.palette.m3scrim
                    opacity: 0.4
                }

                // Drawn into a texture a couple of times the tile's size and mipmapped down
                // from there, so text and edges come out smooth rather than as broken pixels
                LockCanvas {
                    width: root.screenSize.width
                    height: root.screenSize.height
                    scale: root.thumbScale
                    transformOrigin: Item.TopLeft
                    elements: LockPresets.build(tile.modelData.id)
                    enabled: false

                    layer.enabled: true
                    layer.smooth: true
                    layer.mipmap: true
                    layer.textureSize: Qt.size(Math.round(root.tileWidth * 2), Math.round(root.thumbHeight * 2))
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.extraSmall
                text: tile.modelData.name
                color: tileState.containsMouse ? Colours.palette.m3primary : Colours.palette.m3onSurface
                font: Tokens.font.title.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: tile.modelData.note
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }

        // An outline round the picture while pointed at
        Rectangle {
            width: root.tileWidth
            height: root.thumbHeight
            radius: Tokens.rounding.large
            color: "transparent"
            border.width: 3
            border.color: Colours.palette.m3primary
            opacity: tileState.containsMouse ? 1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        MouseArea {
            id: tileState

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (!tile.confirming)
                    root.picked(tile.modelData.id);
            }
        }

        // Delete a saved preset, from the corner of its picture
        StyledRect {
            visible: tile.removable
            x: root.tileWidth - width - Tokens.spacing.small
            y: Tokens.spacing.small
            implicitWidth: 30
            implicitHeight: 30
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.85)

            MaterialIcon {
                anchors.centerIn: parent
                text: "delete"
                color: delState.containsMouse ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.small
            }

            StateLayer {
                id: delState

                radius: parent.radius
                onClicked: root.confirmingDelete = tile.modelData.id
            }
        }

        // Are you sure, over the picture so it can't be hit by accident
        StyledRect {
            visible: tile.confirming
            width: root.tileWidth
            height: root.thumbHeight
            radius: Tokens.rounding.large
            color: Qt.alpha(Colours.palette.m3scrim, 0.85)

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width - Tokens.padding.medium * 2, 260)
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Remove this preset?")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.label.large
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Tokens.spacing.small

                    MiniButton {
                        label: Tr.tr("Keep")
                        onActivated: root.confirmingDelete = ""
                    }

                    MiniButton {
                        label: Tr.tr("Remove")
                        tone: "error"
                        onActivated: root.removePreset(tile.modelData.id)
                    }
                }
            }
        }
    }

    component MiniButton: StyledRect {
        id: mini

        property string label
        property string tone: "tonal"

        signal activated

        implicitWidth: labelText.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: 30
        radius: Tokens.rounding.full
        color: mini.tone === "error" ? Colours.palette.m3error : Colours.palette.m3secondaryContainer

        StyledText {
            id: labelText

            anchors.centerIn: parent
            text: mini.label
            color: mini.tone === "error" ? Colours.palette.m3onError : Colours.palette.m3onSecondaryContainer
            font: Tokens.font.label.medium
        }

        StateLayer {
            radius: mini.radius
            onClicked: mini.activated()
        }
    }
}
