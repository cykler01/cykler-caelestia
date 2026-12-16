pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    // Auto-clear times, ordered to match config::TodoClearAfter (Never, FiveMinutes, OneDay,
    // SevenDays, EndOfWeek)
    readonly property list<MenuItem> clearCompletedItems: [
        MenuItem {
            text: Tr.trCtx("Never", "auto-clear completed tasks")
        },
        MenuItem {
            text: Tr.tr("5 minutes")
        },
        MenuItem {
            text: Tr.tr("1 day")
        },
        MenuItem {
            text: Tr.tr("7 days")
        },
        MenuItem {
            text: Tr.tr("End of week")
        }
    ]

    title: Tr.tr("Sidebar")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            checked: Config.sidebar.enabled
            onToggled: GlobalConfig.sidebar.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Full height")
            subtext: Tr.tr("Keep the utilities panel closed with the sidebar, so it spans the whole screen height")
            checked: Config.sidebar.fullHeight
            onToggled: GlobalConfig.sidebar.fullHeight = checked
        }

        ToggleRow {
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge, near the top")
            checked: Config.sidebar.showOnHover
            onToggled: GlobalConfig.sidebar.showOnHover = checked
        }

        StepperRow {
            visible: Config.sidebar.showOnHover
            label: Tr.tr("Hover trigger height")
            subtext: Tr.tr("How far down the edge triggers it, in pixels")
            value: Config.sidebar.minHoverThreshold
            from: 50
            to: 600
            stepSize: 25
            onMoved: v => GlobalConfig.sidebar.minHoverThreshold = v
        }

        StepperRow {
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels dragged before the sidebar opens")
            value: Config.sidebar.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: v => GlobalConfig.sidebar.dragThreshold = v
        }

        SectionHeader {
            text: Tr.tr("Tabs")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Checklist")
            subtext: Tr.tr("Show the to-do list as a tab")
            checked: Config.sidebar.todo ?? true
            onToggled: GlobalConfig.sidebar.todo = checked
        }

        SelectRow {
            visible: Config.sidebar.todo
            label: Tr.tr("Clear completed after")
            subtext: Tr.tr("Remove checked-off tasks once they have been done for this long")
            menuItems: root.clearCompletedItems
            active: root.clearCompletedItems[Config.sidebar.clearCompletedAfter]
            onSelected: item => GlobalConfig.sidebar.clearCompletedAfter = root.clearCompletedItems.indexOf(item)
        }

        ToggleRow {
            last: true
            text: Tr.tr("Notes")
            subtext: Tr.tr("Show the notepad as a tab")
            checked: Config.sidebar.notes ?? true
            onToggled: GlobalConfig.sidebar.notes = checked
        }

        SectionHeader {
            text: Tr.tr("Music")
        }

        ConnectedRect {
            first: true
            last: true
            Layout.fillWidth: true
            implicitHeight: folderRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: folderRow

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Music folder")
                        font: Tokens.font.body.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Folder the player reads tracks from")
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Paths.shortenHome(Paths.musicdir)
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideMiddle
                    }
                }

                IconButton {
                    icon: "folder_open"
                    type: IconButton.Tonal
                    onClicked: folderDialog.open()
                }

                IconButton {
                    visible: GlobalConfig.paths.musicDir !== GlobalConfig.paths.descriptorFor("musicDir").defaultValue
                    icon: "restart_alt"
                    type: IconButton.Tonal
                    onClicked: GlobalConfig.paths.resetOption("musicDir")
                }
            }

            FileDialog {
                id: folderDialog

                cwd: {
                    const folder = Paths.musicdir.replace(/\/+$/, "");
                    if (folder === Paths.home || folder.startsWith(`${Paths.home}/`))
                        return ["Home", ...folder.slice(Paths.home.length).split("/").filter(p => p)];
                    return ["", ...folder.split("/").filter(p => p)];
                }
                title: Tr.tr("Select the music folder")
                folderMode: true
                onAccepted: path => GlobalConfig.paths.musicDir = path
            }
        }

        // Dino game
        SectionHeader {
            text: Tr.tr("Notifications")
        }

        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Dino game")
            subtext: Tr.tr("Play the Chrome dino game with space while the notifications tab is empty")
            checked: Config.sidebar.dinoGame
            onToggled: GlobalConfig.sidebar.dinoGame = checked
        }
    }
}
