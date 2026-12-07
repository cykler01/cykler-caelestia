import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the Christmas lights plugin's settings (see modules/festive/LightString.qml)
ColumnLayout {
    id: root

    readonly property list<MenuItem> patternItems: [
        MenuItem {
            readonly property string value: "twinkle"

            text: Tr.tr("Twinkle")
            icon: "auto_awesome"
        },
        MenuItem {
            readonly property string value: "chase"

            text: Tr.tr("Chase")
            icon: "double_arrow"
        },
        MenuItem {
            readonly property string value: "steady"

            text: Tr.tr("Steady")
            icon: "lightbulb"
        }
    ]

    readonly property list<MenuItem> colourItems: [
        MenuItem {
            readonly property string value: "classic"

            text: Tr.tr("Classic")
            icon: "palette"
        },
        MenuItem {
            readonly property string value: "warm"

            text: Tr.tr("Warm white")
            icon: "light_mode"
        },
        MenuItem {
            readonly property string value: "candy"

            text: Tr.tr("Candy cane")
            icon: "cake"
        },
        MenuItem {
            readonly property string value: "theme"

            text: Tr.tr("Colour scheme")
            icon: "format_paint"
        },
        MenuItem {
            readonly property string value: "custom"

            text: Tr.tr("Your own")
            icon: "colorize"
        }
    ]

    // What the custom colours can be picked from, besides typing a hex code
    readonly property list<string> swatches: ["#ff3b30", "#ff8a1f", "#ffcc00", "#2ecc55", "#18c4b0", "#2f8cff", "#5b5bff", "#d35cff", "#ff5fa2", "#ffffff", "#ffd89a", "#c0e8ff"]
    readonly property list<string> custom: GlobalConfig.plugins.lights.customColours
    readonly property bool customOn: GlobalConfig.plugins.lights.colours === "custom"

    function addColour(c: string): void {
        const hex = c.trim().toLowerCase().replace(/^([0-9a-f]{6})$/, "#$1");
        if (!/^#[0-9a-f]{6}$/.test(hex) || custom.length >= 8)
            return;
        GlobalConfig.plugins.lights.customColours = [...custom, hex];
    }

    function removeColour(i: int): void {
        const next = [...custom];
        next.splice(i, 1);
        GlobalConfig.plugins.lights.customColours = next;
    }

    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        first: true
        text: Tr.tr("Where they hang")
    }

    ToggleRow {
        first: true
        text: Tr.tr("Along the top of the screen")
        subtext: Tr.tr("Hung from the border across every screen")
        checked: GlobalConfig.plugins.lights.screen
        onToggled: GlobalConfig.plugins.lights.screen = checked
    }

    ToggleRow {
        last: true
        text: Tr.tr("Around Nexus")
        subtext: Tr.tr("Wrapped round the edges of this settings window")
        checked: GlobalConfig.plugins.lights.settings
        onToggled: GlobalConfig.plugins.lights.settings = checked
    }

    SectionHeader {
        text: Tr.tr("Look")
    }

    SelectRow {
        first: true
        label: Tr.tr("Pattern")
        menuItems: root.patternItems
        active: root.patternItems.find(i => i.value === GlobalConfig.plugins.lights.pattern) ?? root.patternItems[0]
        onSelected: item => GlobalConfig.plugins.lights.pattern = item.value
    }

    SelectRow {
        label: Tr.tr("Colours")
        menuItems: root.colourItems
        active: root.colourItems.find(i => i.value === GlobalConfig.plugins.lights.colours) ?? root.colourItems[0]
        onSelected: item => GlobalConfig.plugins.lights.colours = item.value
    }

    // The custom colours: the ones in use, in order along the string (click one to take it out),
    // then the ones that can be added
    ConnectedRect {
        Layout.fillWidth: true
        visible: root.customOn
        searchLabel: Tr.tr("Your colours")
        implicitHeight: customCol.implicitHeight + Tokens.padding.medium * 2

        ColumnLayout {
            id: customCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Your colours")
                font: Tokens.font.body.small
            }

            StyledText {
                Layout.fillWidth: true
                text: root.custom.length === 0 ? Tr.tr("None yet - add some below") : Tr.tr("In order along the string. Click one to take it out")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            Flow {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small
                visible: root.custom.length > 0

                Repeater {
                    model: root.custom

                    Rectangle {
                        id: chosen

                        required property string modelData
                        required property int index

                        width: 34
                        height: 34
                        radius: 17
                        color: modelData
                        border.width: 2
                        border.color: Colours.palette.m3outlineVariant

                        MaterialIcon {
                            anchors.centerIn: parent
                            visible: chosenArea.containsMouse
                            text: "close"
                            color: Qt.color(chosen.modelData).hsvValue > 0.6 ? "black" : "white"
                        }

                        MouseArea {
                            id: chosenArea

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.removeColour(chosen.index)
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.small
                text: root.custom.length >= 8 ? Tr.tr("That's the most it takes (8)") : Tr.tr("Add a colour")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }

            Flow {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small
                opacity: root.custom.length >= 8 ? 0.4 : 1

                Repeater {
                    model: root.swatches

                    Rectangle {
                        id: swatch

                        required property string modelData

                        width: 26
                        height: 26
                        radius: 13
                        color: modelData
                        border.width: swatchArea.containsMouse ? 2 : 1
                        border.color: swatchArea.containsMouse ? Colours.palette.m3onSurface : Colours.palette.m3outlineVariant

                        MouseArea {
                            id: swatchArea

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.addColour(swatch.modelData)
                        }
                    }
                }
            }
        }
    }

    TextFieldRow {
        visible: root.customOn
        label: Tr.tr("Add by hex code")
        subtext: Tr.tr("Like #ff8800, then press Enter")
        placeholderText: "#ff8800"
        smallField: true
        maximumLength: 7
        validate: /^#?[0-9a-fA-F]{6}$/
        onEditingFinished: v => {
            if (/^#?[0-9a-fA-F]{6}$/.test(v)) {
                root.addColour(v.startsWith("#") ? v : "#" + v);
                field.text = "";
            }
        }
    }

    StepperRow {
        last: true
        label: Tr.tr("Bulb spacing")
        subtext: Tr.tr("Space between two bulbs, in pixels. Higher means fewer bulbs")
        value: GlobalConfig.plugins.lights.spacing
        from: 18
        to: 160
        stepSize: 4
        onMoved: v => GlobalConfig.plugins.lights.spacing = Math.round(v)
    }
}
