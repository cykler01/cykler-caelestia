pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.festive
import qs.modules.nexus.common
import qs.modules.nexus.pages.plugins

// NOTE(fork): the plugin store. What is switched on sits under Installed, everything else under
// Browse, and each card opens that plugin's own page (PluginDetailPage, sub-page 1) with its
// settings. Every plugin ships with the shell; see plugins/PluginCatalog.qml
PageBase {
    id: root

    property string category: "all"

    // The festive plugins live in the banner at the top, so the grids and the category chips leave them out
    readonly property var festive: PluginCatalog.plugins.filter(p => p.category === "festive")
    readonly property var categories: PluginCatalog.categories.filter(c => c.id !== "festive")
    readonly property var shown: PluginCatalog.plugins.filter(p => p.category !== "festive" && (category === "all" || p.category === category))
    readonly property var installedList: shown.filter(p => PluginCatalog.installed(p.id))
    readonly property var browseList: shown.filter(p => !PluginCatalog.installed(p.id))
    readonly property int installedCount: PluginCatalog.plugins.filter(p => PluginCatalog.installed(p.id)).length
    readonly property int columns: width >= 620 ? 2 : 1

    function open(id: string): void {
        PluginCatalog.selected = id;
        root.nState.openSubPage(1);
    }

    title: Tr.tr("Plugins")

    Component.onCompleted: Scheduling.refresh()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        // Festive pack
        StyledRect {
            id: hero

            Layout.fillWidth: true
            implicitHeight: heroContent.implicitHeight + Tokens.padding.extraLarge * 2 + 30
            radius: Tokens.rounding.extraLarge
            clip: true
            gradient: Gradient {
                orientation: Gradient.Horizontal

                GradientStop {
                    position: 0
                    color: "#123524"
                }
                GradientStop {
                    position: 0.55
                    color: "#1d2a3d"
                }
                GradientStop {
                    position: 1
                    color: "#4a1622"
                }
            }

            // A few flakes drifting down the banner
            Repeater {
                model: 18

                MaterialIcon {
                    id: flake

                    required property int index
                    readonly property real seed: ((index * 7919) % 1000) / 1000

                    x: seed * hero.width
                    text: "ac_unit"
                    color: "white"
                    opacity: 0.12 + seed * 0.25
                    scale: 0.5 + seed * 0.8
                    fontStyle: Tokens.font.icon.small

                    NumberAnimation on y {
                        from: -20
                        to: hero.height + 10
                        duration: 7000 + flake.seed * 9000
                        loops: Animation.Infinite
                        running: PowerSaving.animations
                    }

                    NumberAnimation on rotation {
                        from: 0
                        to: 360
                        duration: 9000 + flake.seed * 6000
                        loops: Animation.Infinite
                        running: PowerSaving.animations
                    }
                }
            }

            LightString {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: Tokens.padding.large
                y: 0
                sag: 8
                bulbSize: 7
                colours: "classic"
                pattern: "twinkle"
                animate: PowerSaving.animations
            }

            ColumnLayout {
                id: heroContent

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.padding.extraLarge
                spacing: Tokens.spacing.large

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    StyledText {
                        text: Tr.tr("FESTIVE PACK")
                        color: "#ffcf6e"
                        font: Tokens.font.label.medium
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Deck the desktop")
                        color: "white"
                        font: Tokens.font.headline.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Snow that settles on your widgets, and lights strung across the screen and round this window.")
                        color: Qt.rgba(1, 1, 1, 0.75)
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }
                }

                // The pack's plugins, each opening its own page
                GridLayout {
                    Layout.fillWidth: true
                    columns: root.columns
                    columnSpacing: Tokens.spacing.small
                    rowSpacing: Tokens.spacing.small

                    Repeater {
                        model: root.festive

                        FestiveTile {}
                    }
                }
            }
        }

        // Categories and a count
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            spacing: Tokens.spacing.small

            Repeater {
                model: root.categories

                TextButton {
                    required property var modelData

                    text: modelData.name
                    isToggle: true
                    checked: root.category === modelData.id
                    type: TextButton.Tonal
                    onClicked: root.category = modelData.id
                }
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                // TRANSLATORS: %1 = plugins switched on, %2 = plugins there are
                text: Tr.tr("%1 of %2 installed").arg(root.installedCount).arg(PluginCatalog.plugins.length)
                color: Colours.palette.m3outline
                font: Tokens.font.label.medium
            }
        }

        SectionHeader {
            text: Tr.tr("Installed")
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.installedList.length > 0
            columns: root.columns
            columnSpacing: Tokens.spacing.small
            rowSpacing: Tokens.spacing.small

            Repeater {
                model: root.installedList

                PluginCard {
                    required property var modelData

                    plugin: modelData
                    onOpened: root.open(modelData.id)
                }
            }
        }

        EmptyNote {
            visible: root.installedList.length === 0
            icon: "extension_off"
            text: Tr.tr("Nothing installed here yet. Pick something from below.")
        }

        SectionHeader {
            text: Tr.tr("Browse")
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.browseList.length > 0
            columns: root.columns
            columnSpacing: Tokens.spacing.small
            rowSpacing: Tokens.spacing.small

            Repeater {
                model: root.browseList

                PluginCard {
                    required property var modelData

                    plugin: modelData
                    onOpened: root.open(modelData.id)
                }
            }
        }

        EmptyNote {
            visible: root.browseList.length === 0
            icon: "celebration"
            text: Tr.tr("You've installed everything here.")
        }
    }

    component FestiveTile: Rectangle {
        id: tile

        required property var modelData
        readonly property bool installed: PluginCatalog.installed(modelData.id)

        Layout.fillWidth: true
        implicitHeight: tileRow.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.large
        color: Qt.rgba(1, 1, 1, 0.08)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)

        StateLayer {
            radius: tile.radius
            color: "white"
            onClicked: root.open(tile.modelData.id)
        }

        RowLayout {
            id: tileRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.medium

            Rectangle {
                implicitWidth: 40
                implicitHeight: 40
                radius: Tokens.rounding.medium
                color: Qt.alpha(tile.modelData.tint, 0.25)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: tile.modelData.icon
                    color: tile.modelData.tint
                    fill: 1
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: tile.modelData.name
                    color: "white"
                    font: Tokens.font.title.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: tile.installed ? Tr.tr("Installed") : Tr.tr("Not installed")
                    color: tile.installed ? "#ffcf6e" : Qt.rgba(1, 1, 1, 0.6)
                    font: Tokens.font.label.medium
                    elide: Text.ElideRight
                }
            }

            MaterialIcon {
                text: "chevron_right"
                color: Qt.rgba(1, 1, 1, 0.7)
            }
        }
    }

    component EmptyNote: ConnectedRect {
        id: note

        property string icon
        property string text

        Layout.fillWidth: true
        first: true
        last: true
        implicitHeight: noteRow.implicitHeight + Tokens.padding.large * 2

        RowLayout {
            id: noteRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: note.icon
                color: Colours.palette.m3outline
            }

            StyledText {
                Layout.fillWidth: true
                text: note.text
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }
        }
    }
}
