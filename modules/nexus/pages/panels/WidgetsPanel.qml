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

// The desktop's widget cards: which ones show, their look, and the settings the individual cards read
PageBase {
    id: root

    readonly property var widgetsConfig: GlobalConfig.background.desktopWidgets

    // NOTE(fork): the card surfaces, ordered to match surfaceValues (see modules/background/DesktopCard.qml)
    readonly property var surfaceValues: ["glass", "blur", "frosted", "material", "clear"]
    readonly property list<MenuItem> surfaceItems: [
        MenuItem {
            text: Tr.tr("Glass")
        },
        MenuItem {
            text: Tr.tr("Blur")
        },
        MenuItem {
            text: Tr.tr("Frosted")
        },
        MenuItem {
            text: Tr.tr("Material")
        },
        MenuItem {
            text: Tr.tr("Transparent")
        }
    ]

    title: Tr.tr("Widgets")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Cards")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Show widget cards on the desktop")
            checked: root.widgetsConfig.enabled
            onToggled: GlobalConfig.background.desktopWidgets.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Hide when windows are open")
            subtext: Tr.tr("Fade the widget cards out while the workspace has windows on it")
            checked: root.widgetsConfig.hideWithWindows
            onToggled: GlobalConfig.background.desktopWidgets.hideWithWindows = checked
        }

        ToggleRow {
            text: Tr.tr("Blur background")
            subtext: Tr.tr("Blur the wallpaper behind each card")
            checked: root.widgetsConfig.blur
            onToggled: GlobalConfig.background.desktopWidgets.blur = checked
        }

        // NOTE(fork): the surfaces themselves - a tinted plate behind the blur, the blur on its own,
        // a milky plate, or a solid one. A card can wear its own from the palette button on its
        // handle while rearranging the desktop
        SelectRow {
            // SEARCH: card surface glass blur frosted material solid transparent
            label: Tr.tr("Card surface")
            subtext: Tr.tr("How the cards are drawn against the wallpaper")
            menuItems: root.surfaceItems
            active: root.surfaceItems[Math.max(0, root.surfaceValues.indexOf(root.widgetsConfig.surfaceStyle))]
            onSelected: item => GlobalConfig.background.desktopWidgets.surfaceStyle = root.surfaceValues[root.surfaceItems.indexOf(item)]
        }

        // Down to 0, which takes the card away entirely and leaves the widget's content on the
        // wallpaper; the card's own chrome goes with it (see modules/background/DesktopCard.qml)
        SliderRow {
            last: true
            icon: "opacity"
            // SEARCH: transparent see through invisible remove no background bare naked card
            label: Tr.tr("Card opacity")
            valueLabel: root.widgetsConfig.opacity <= 0 ? Tr.tr("Hidden") : `${Math.round(root.widgetsConfig.opacity * 100)}%`
            value: root.widgetsConfig.opacity
            from: 0
            to: 1
            stepSize: 0.05
            onMoved: v => GlobalConfig.background.desktopWidgets.opacity = Math.round(v * 20) / 20
        }

        SectionHeader {
            text: Tr.tr("Widget list")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.largeIncreased
            Layout.rightMargin: Tokens.padding.largeIncreased
            Layout.bottomMargin: Tokens.spacing.small
            visible: root.widgetsConfig.entries.values.length === 0
            wrapMode: Text.Wrap
            text: Tr.tr("Nothing on the desktop yet. Add a widget below to show one.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }

        ListEditor {
            function labelFor(item: var): string {
                const name = WidgetCatalog.nameFor(item.id);
                const type = WidgetCatalog.typeNameFor(item.id, item.type);
                return type === "" ? name : `${name} · ${type}`;
            }

            function toggledFor(item: var): bool {
                return item.enabled;
            }

            z: 1
            first: true
            values: root.widgetsConfig.entries.values
            onItemMoved: (from, to) => GlobalConfig.background.desktopWidgets.entries.move(from, to)
            onItemRemoved: index => GlobalConfig.background.desktopWidgets.entries.remove(index)
            onItemToggled: (index, checked) => GlobalConfig.background.desktopWidgets.entries.at(index).enabled = checked
        }

        NavRow {
            first: root.widgetsConfig.entries.values.length === 0
            last: true
            icon: "add"
            text: Tr.tr("Add widget")
            subtext: Tr.tr("Pick a widget, then its style")
            onClicked: root.nState.openSubPage(19)
        }

        SectionHeader {
            text: Tr.tr("Widget settings")
        }

        ConnectedRect {
            first: true
            last: false
            // Without this the row keeps its (zero) implicit width inside the page's ColumnLayout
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
                        text: Tr.tr("Folder")
                        font: Tokens.font.body.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Paths.shortenHome(root.widgetsConfig.photoDir)
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideMiddle
                    }
                }

                IconButton {
                    icon: "folder_open"
                    type: IconButton.Text
                    onClicked: folderDialog.open()
                }
            }

            FileDialog {
                id: folderDialog

                title: Tr.tr("Select a folder")
                folderMode: true
                onAccepted: path => GlobalConfig.background.desktopWidgets.photoDir = path
            }
        }

        TextFieldRow {
            last: true
            label: Tr.tr("GitHub name")
            subtext: Tr.tr("Shown on the contributions widget")
            value: root.widgetsConfig.githubUser
            onEditingFinished: value => GlobalConfig.background.desktopWidgets.githubUser = value
        }

        SectionHeader {
            text: Tr.tr("Card content")
        }

        NavRow {
            first: true
            last: false
            icon: "trending_up"
            text: Tr.tr("Stocks")
            subtext: Tr.tr("Tickers, holdings and card values")
            onClicked: root.nState.openSubPage(21)
        }

        NavRow {
            icon: "hourglass_top"
            text: Tr.tr("Progress")
            subtext: Tr.tr("Milestone dates and intervals")
            onClicked: root.nState.openSubPage(22)
        }

        NavRow {
            last: true
            icon: "monitoring"
            text: Tr.tr("System")
            subtext: Tr.tr("Which readings the rings, bars and line graph show")
            onClicked: root.nState.openSubPage(23)
        }
    }
}
