pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services
import qs.modules.nexus.common
import qs.modules.nexus.pages.battery

PageBase {
    id: root


    // TRANSLATORS: %1 = an opacity from 0 to 100
    function percent(value: real): string {
        return Tr.tr("%1%").arg(Math.round(value * 100));
    }

    title: Tr.tr("Wallpaper & style")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        ClipRect {
            id: wallWrapper

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: {
                const screen = root.nState.screen;
                return implicitHeight / screen.height * screen.width;
            }
            implicitHeight: {
                const screen = root.nState.screen;
                const cWidth = root.cappedWidth;
                return Math.min(Math.round(cWidth * 0.4), cWidth / screen.width * screen.height);
            }

            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.large

            Loader {
                anchors.centerIn: parent
                opacity: Config.background.wallpaperEnabled ? 0 : 1
                active: opacity > 0

                sourceComponent: ColumnLayout {
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "hide_image"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Wallpaper disabled")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.large
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.SlowEffects
                    }
                }
            }

            WallpaperImpl {
                anchors.fill: parent
                source: Wallpapers.displayFor(root.nState.screen?.name ?? "")
                opacity: Config.background.wallpaperEnabled ? 1 : 0

                Behavior on opacity {
                    Anim {
                        type: Anim.SlowEffects
                    }
                }
            }
        }

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "wallpaper"
                text: Tr.tr("Wallpapers")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                disabled: !Config.background.wallpaperEnabled
                onClicked: root.nState.openSubPage(1) // Wallpaper page
            }

            IconTextButton {
                icon: "palette"
                text: Tr.tr("Colours")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: root.nState.openSubPage(3) // Colours page
            }
        }

        ToggleRow {
            first: true
            // SEARCH: background image desktop picture
            text: Tr.tr("Display wallpaper")
            checked: Config.background.wallpaperEnabled
            onToggled: GlobalConfig.background.wallpaperEnabled = checked
        }

        // NOTE(fork): a light or dark scheme pinned to the wallpaper that is up now, for when
        // smart scheme picks the one that doesn't suit it (services/WallpaperModes.qml)
        ConnectedRect {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            // SEARCH: dark mode light mode theme scheme per wallpaper
            searchLabel: Tr.tr("Colour mode for this wallpaper")
            implicitHeight: modeRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: modeRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Colour mode for this wallpaper")
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: WallpaperModes.currentMode === "auto" ? Tr.tr("Picked from how bright it is") : Tr.tr("Always used with this wallpaper")
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                SegmentedButtons {
                    value: WallpaperModes.currentMode
                    options: [
                        {
                            text: Tr.trCtx("Auto", "wallpaper colour mode"),
                            value: "auto"
                        },
                        {
                            text: Tr.trCtx("Dark", "wallpaper colour mode"),
                            value: "dark"
                        },
                        {
                            text: Tr.trCtx("Light", "wallpaper colour mode"),
                            value: "light"
                        }
                    ]
                    onPicked: v => WallpaperModes.setMode(Wallpapers.actualCurrent, v)
                }
            }
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing

            // SEARCH: opacity translucent see through
            text: Tr.tr("Transparency")
            // TRANSLATORS: %1/%2 = opacity values from 0 to 1 for the base surface and layered surfaces
            subtext: Tr.tr("Base %1, layers %2").arg(Colours.transparency.base).arg(Colours.transparency.layers)
            checked: Colours.transparency.wanted
            onToggled: GlobalConfig.appearance.transparency.enabled = checked
        }

        // NOTE(fork): how long everything the shell animates takes, as a multiplier on the whole
        // set of durations at once. The defaults are Material 3's expressive ones, which are on the
        // slow side for a panel that opens and closes all day; below 1 the shell moves the same way,
        // just more briskly. 0 would stop the motion being animation at all, so it stops short of it.
        StepperRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            last: true
            label: Tr.tr("Animation speed")
            subtext: Tr.tr("How long the shell's own animations take, as a multiple of the usual; lower is quicker")
            value: Config.appearance.anim.durations.scale
            from: 0.1
            to: 2
            stepSize: 0.05
            onMoved: v => GlobalConfig.appearance.anim.durations.scale = v
        }

        // NOTE(fork): window transparency is Hyprland's, not the shell's - the Transparency
        // switch above only reaches the shell's own panels and popups, while this reaches every
        // window on screen. It is one value rather than a focused/unfocused pair because the
        // dots pin all non-fullscreen windows to a single opacity; see services/WindowSettings.
        SectionHeader {
            text: Tr.tr("Windows")
        }

        StepperRow {
            first: true
            // SEARCH: corner radius rounded corners window rounding
            label: Tr.tr("Window corner radius")
            subtext: Tr.tr("Radius of every window's corners, in pixels; the border around the desktop follows it")
            value: WindowSettings.rounding
            from: 0
            to: 40
            stepSize: 1
            onMoved: v => WindowSettings.setRounding(v)
        }

        SliderRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            last: true
            icon: "web_asset"
            label: Tr.tr("Window opacity")
            valueLabel: root.percent(WindowSettings.value)
            value: WindowSettings.value
            // A window you are working in has to stay readable, so it can go a little
            // see-through but not far
            from: 0.5
            to: 1
            stepSize: 0.01
            onMoved: v => WindowSettings.set(v)
        }
    }
}
