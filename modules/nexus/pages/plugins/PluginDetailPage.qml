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

// NOTE(fork): one plugin's page in the store: what it is, install or remove it, and its settings
// once it is installed. Which plugin is PluginCatalog.selected
PageBase {
    id: root

    readonly property var plugin: PluginCatalog.find(PluginCatalog.selected) ?? PluginCatalog.plugins[0]
    readonly property bool installed: PluginCatalog.installed(plugin.id)
    readonly property color tint: plugin.tint

    readonly property Component snowComp: Component {
        SnowSettings {}
    }
    readonly property Component lightsComp: Component {
        LightsSettings {}
    }
    readonly property Component schedulingComp: Component {
        SchedulingSettings {}
    }
    readonly property Component aiComp: Component {
        AiSettings {}
    }
    readonly property Component equalizerComp: Component {
        EqualizerSettings {}
    }
    readonly property Component qrComp: Component {
        QrSettings {}
    }
    readonly property Component webcamComp: Component {
        WebcamSettings {}
    }
    readonly property Component wormholeComp: Component {
        WormholeSettings {}
    }

    // What to say before it is installed, for the plugins with nothing to set
    readonly property var hints: ({
            supergfxctl: Tr.tr("Once installed, type the launcher's action prefix followed by gpu to switch modes."),
            phone: Tr.tr("Once installed, the phone card shows in the utilities panel. Pair your phone with KDE Connect first."),
            music: Tr.tr("Once installed, the music tab shows in the sidebar, playing what is in your music folder."),
            screentime: Tr.tr("Once installed, recording starts and a Screen time page shows in settings under Devices. Removing it stops recording; what was recorded is kept."),
            qrscan: Tr.tr("Once installed, use it from the launcher, the right-click menu, a hot corner or Super + Shift + Q. It needs zbar, which provides zbarimg."),
            webcam: Tr.tr("Once installed, open it from the launcher, the right-click menu or the utilities panel. It uses the default camera and only turns it on while the mirror is open."),
            wormhole: Tr.tr("Installing builds AstraSuite's Wormhole from source into ~/.local with CMake and selects it for desktop portals. It needs git, CMake, a C++ compiler and the Qt 6, PipeWire and Wayland development packages.")
        })

    title: plugin.name
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Header
        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            clip: true
            implicitHeight: header.implicitHeight + Tokens.padding.extraLarge * 2

            Rectangle {
                anchors.fill: parent
                radius: Tokens.rounding.extraLarge
                opacity: 0.16
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: root.tint
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }
            }

            ColumnLayout {
                id: header

                anchors.fill: parent
                anchors.margins: Tokens.padding.extraLarge
                spacing: Tokens.spacing.large

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.large

                    Rectangle {
                        implicitWidth: 80
                        implicitHeight: 80
                        radius: Tokens.rounding.extraLarge
                        color: Qt.alpha(root.tint, 0.25)

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: root.plugin.icon
                            color: root.tint
                            fill: 1
                            fontStyle: Tokens.font.icon.extraLarge
                            scale: 1.5
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            text: root.plugin.name
                            font: Tokens.font.headline.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Tr.tr("%1 · Built into cykler-caelestia").arg(PluginCatalog.categoryName(root.plugin.category))
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.medium
                        }
                    }

                    TextButton {
                        text: root.installed ? Tr.tr("Remove") : Tr.tr("Install")
                        type: root.installed ? TextButton.Tonal : TextButton.Filled
                        disabled: !PluginCatalog.available(root.plugin.id)
                        onClicked: {
                            const on = !root.installed;
                            PluginCatalog.setInstalled(root.plugin.id, on);
                            // NOTE(fork): Wormhole builds in the background and says when it finishes
                            if (root.plugin.id !== "wormhole")
                                Toaster.toast(on ? Tr.tr("%1 installed").arg(root.plugin.name) : Tr.tr("%1 removed").arg(root.plugin.name), on ? root.plugin.summary : Tr.tr("Its settings are kept for next time"), root.plugin.icon, on ? Toast.Success : Toast.Info);
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.plugin.description
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.medium
                    wrapMode: Text.Wrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Repeater {
                        model: root.plugin.features

                        Rectangle {
                            id: chip

                            required property string modelData

                            implicitWidth: chipRow.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: chipRow.implicitHeight + Tokens.padding.small * 2
                            radius: height / 2
                            color: Colours.tPalette.m3surfaceContainerHigh

                            RowLayout {
                                id: chipRow

                                anchors.centerIn: parent
                                spacing: 4

                                MaterialIcon {
                                    text: "check_circle"
                                    color: root.tint
                                    fontStyle: Tokens.font.icon.small
                                }

                                StyledText {
                                    text: chip.modelData
                                    font: Tokens.font.label.medium
                                }
                            }
                        }
                    }
                }
            }
        }

        // Settings, once there is something to set
        Loader {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            active: root.installed || root.plugin.id === "scheduling" || root.plugin.id === "wormhole"

            sourceComponent: {
                switch (root.plugin.id) {
                case "snow":
                    return root.snowComp;
                case "lights":
                    return root.lightsComp;
                case "scheduling":
                    return root.schedulingComp;
                case "ai":
                    return root.aiComp;
                case "equalizer":
                    return root.equalizerComp;
                case "qrscan":
                    return root.qrComp;
                case "webcam":
                    return root.webcamComp;
                case "wormhole":
                    return root.wormholeComp;
                }
                return null;
            }
        }

        ConnectedRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            first: true
            last: true
            visible: !root.installed && root.plugin.id !== "scheduling" && root.plugin.id !== "wormhole"
            implicitHeight: hint.implicitHeight + Tokens.padding.large * 2

            RowLayout {
                id: hint

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: "download"
                    color: Colours.palette.m3outline
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.hints[root.plugin.id] ?? Tr.tr("Install it to change its settings.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
