pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): one plugin in the store (Nexus -> Plugins). The whole card opens its details; the
// button installs it, or opens its settings once it is installed
ConnectedRect {
    id: root

    required property var plugin
    readonly property bool installed: PluginCatalog.installed(plugin.id)
    readonly property color tint: plugin.tint

    signal opened

    first: true
    last: true
    searchLabel: plugin.name
    Layout.fillWidth: true
    implicitHeight: Math.max(176, content.implicitHeight + Tokens.padding.large * 2)
    clip: true

    // A wash of the plugin's colour from the top corner, so the cards don't all read the same
    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.extraLarge
        opacity: 0.12
        gradient: Gradient {
            orientation: Gradient.Horizontal

            GradientStop {
                position: 0
                color: root.tint
            }
            GradientStop {
                position: 0.7
                color: "transparent"
            }
        }
    }

    StateLayer {
        radius: Tokens.rounding.extraLarge
        onClicked: root.opened()
    }

    ColumnLayout {
        id: content

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Rectangle {
                implicitWidth: 52
                implicitHeight: 52
                radius: Tokens.rounding.large
                color: Qt.alpha(root.tint, 0.22)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.plugin.icon
                    color: root.tint
                    fill: 1
                    fontStyle: Tokens.font.icon.extraLarge
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.plugin.name
                    font: Tokens.font.title.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: PluginCatalog.categoryName(root.plugin.category)
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.medium
                }
            }

            // Installed badge
            Rectangle {
                visible: root.installed
                implicitWidth: badge.implicitWidth + Tokens.padding.medium * 2
                implicitHeight: badge.implicitHeight + Tokens.padding.extraSmall * 2
                radius: height / 2
                color: Colours.palette.m3tertiaryContainer

                RowLayout {
                    id: badge

                    anchors.centerIn: parent
                    spacing: 4

                    MaterialIcon {
                        text: "check"
                        color: Colours.palette.m3onTertiaryContainer
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledText {
                        text: Tr.tr("Installed")
                        color: Colours.palette.m3onTertiaryContainer
                        font: Tokens.font.label.medium
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.fillHeight: true
            text: root.plugin.summary
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Built in")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }

            TextButton {
                text: root.installed ? Tr.tr("Settings") : Tr.tr("Install")
                type: root.installed ? TextButton.Tonal : TextButton.Filled
                disabled: !root.installed && !PluginCatalog.available(root.plugin.id)
                onClicked: {
                    if (root.installed) {
                        root.opened();
                    } else {
                        PluginCatalog.setInstalled(root.plugin.id, true);
                        // NOTE(fork): Wormhole builds in the background and says when it finishes
                        if (root.plugin.id !== "wormhole")
                            Toaster.toast(Tr.tr("%1 installed").arg(root.plugin.name), root.plugin.summary, root.plugin.icon, Toast.Success);
                    }
                }
            }
        }
    }
}
