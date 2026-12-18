pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<string> alignNames: [
        Tr.trCtx("Left", "panel alignment"),
        Tr.trCtx("Centre", "panel alignment"),
        Tr.trCtx("Right", "panel alignment")
    ]

    readonly property list<string> edgeNames: [
        Tr.trCtx("Top", "panel edge"),
        Tr.trCtx("Bottom", "panel edge")
    ]

    // The commands that ship with the shell, offered again after one is removed
    readonly property var defaultActions: GlobalConfig.launcher.descriptorFor("actions").defaultValue ?? []
    readonly property var addableActions: {
        const present = (GlobalConfig.launcher.actions.values ?? []).map(a => a.name);
        return root.defaultActions.filter(a => !present.includes(a.name)).map(a => ({
                    id: a.name,
                    icon: a.icon ?? "",
                    label: a.name ? Tr.trMarked(a.name) : Tr.trCtx("Unnamed", "launcher action with no name")
                }));
    }
    property string newActionName
    property string newActionCommand

    function addCustomAction(): void {
        const name = root.newActionName.trim();
        const command = root.newActionCommand.trim();
        if (name === "" || command === "")
            return;

        GlobalConfig.launcher.actions.insert({
            name: name,
            description: command,
            icon: "terminal",
            command: ["sh", "-c", command],
            enabled: true
        });
        root.newActionName = "";
        root.newActionCommand = "";
    }

    title: Tr.tr("Launcher")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // General
        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            checked: Config.launcher.enabled
            onToggled: GlobalConfig.launcher.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            checked: Config.launcher.showOnHover
            onToggled: GlobalConfig.launcher.showOnHover = checked
        }

        TextFieldRow {
            id: prefixRow

            last: true
            label: Tr.tr("Action prefix")
            subtext: Tr.tr("Prefix used to run actions in the launcher")
            errorText: Tr.tr("Prefix must not be alphanumeric")
            value: GlobalConfig.launcher.actionPrefix === ">" ? "" : GlobalConfig.launcher.actionPrefix // TODO: replace with empty only when not loaded once loaded state is exposed
            placeholderText: ">"
            maximumLength: 1
            smallField: true
            validate: /^[^a-zA-Z0-9\s]$/
            onEditingFinished: value => {
                if (!field.valid)
                    return;
                /// TODO: replace with GlobalConfig.launcher.resetOption("actionPrefix") on empty commit when reset is fixed
                GlobalConfig.launcher.actionPrefix = value || ">";
                if (GlobalConfig.launcher.actionPrefix === ">")
                    clear();
            }
        }

        // Commands
        SectionHeader {
            text: Tr.tr("Commands")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("The commands shown when the action prefix is typed. Drag to reorder, switch one off to hide it, or remove it. Add a custom command below to run anything on your system.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        ListEditor {
            function labelFor(item: var): string {
                return item.name ? Tr.trMarked(item.name) : Tr.trCtx("Unnamed", "launcher action with no name");
            }

            function toggledFor(item: var): bool {
                return item.enabled ?? true;
            }

            z: 1
            first: true
            values: GlobalConfig.launcher.actions.values
            onItemMoved: (from, to) => GlobalConfig.launcher.actions.move(from, to)
            onItemRemoved: index => GlobalConfig.launcher.actions.remove(index)
            onItemToggled: (index, checked) => GlobalConfig.launcher.actions.at(index).enabled = checked
        }

        DialogSelectButton {
            rootParent: root.flickable
            visible: root.addableActions.length > 0
            icon: "add"
            label: Tr.tr("Add built-in command")
            header: Tr.tr("Add a command")
            acceptLabel: Tr.trCtx("Add", "button")
            model: root.addableActions

            onAccepted: {
                if (!selectedItem)
                    return;

                const def = root.defaultActions.find(a => a.name === selectedItem);
                if (def)
                    GlobalConfig.launcher.actions.insert(def);
            }
        }

        ConnectedRect {
            last: true
            Layout.fillWidth: true
            implicitHeight: customCommandColumn.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: customCommandColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Add a custom command")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.label.medium
                }

                StyledTextField {
                    Layout.fillWidth: true
                    text: root.newActionName
                    placeholderText: Tr.tr("Name")
                    onTextEdited: root.newActionName = text
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledTextField {
                        Layout.fillWidth: true
                        text: root.newActionCommand
                        placeholderText: Tr.tr("Command")
                        onTextEdited: root.newActionCommand = text
                        Keys.onReturnPressed: root.addCustomAction()
                    }

                    IconButton {
                        type: IconButton.Filled
                        isRound: true
                        icon: "add"
                        disabled: root.newActionName.trim() === "" || root.newActionCommand.trim() === ""
                        font: Tokens.font.icon.medium
                        onClicked: root.addCustomAction()
                    }
                }
            }
        }

        // Position
        SectionHeader {
            text: Tr.tr("Position")
        }

        NavRow {
            first: true
            last: true
            icon: "dashboard_customize"
            text: Tr.tr("Screen position")
            subtext: Tr.tr("Currently %1 — change it, and everything else's position, in Layout").arg(`${root.edgeNames[Config.launcher.edge] ?? root.edgeNames[0]} · ${root.alignNames[Config.launcher.align] ?? root.alignNames[0]}`)
            onClicked: root.nState.currentPageIdx = PageRegistry.indexOfKey("layout")
        }

        // Display
        SectionHeader {
            text: Tr.tr("Display")
        }

        StepperRow {
            first: true
            label: Tr.tr("Max items shown")
            value: Config.launcher.maxShown
            from: 1
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.launcher.maxShown = v
        }

        StepperRow {
            label: Tr.tr("Max wallpapers")
            value: Config.launcher.maxWallpapers
            from: 1
            to: 30
            stepSize: 1
            onMoved: v => GlobalConfig.launcher.maxWallpapers = v
        }

        StepperRow {
            last: true
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels dragged before the launcher opens")
            value: Config.launcher.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: v => GlobalConfig.launcher.dragThreshold = v
        }

        // Behaviour
        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Vim keybinds")
            subtext: Tr.tr("Navigate results with Ctrl+hjkl")
            checked: GlobalConfig.launcher.vimKeybinds
            onToggled: GlobalConfig.launcher.vimKeybinds = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Enable dangerous actions")
            subtext: Tr.tr("Allow actions that shut down or log out")
            checked: GlobalConfig.launcher.enableDangerousActions
            onToggled: GlobalConfig.launcher.enableDangerousActions = checked
        }

        // Clipboard
        SectionHeader {
            text: Tr.tr("Clipboard")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Enable clipboard history")
            subtext: Tr.tr("Record text and image clipboard entries with pinning and an optional expiry")
            checked: GlobalConfig.launcher.enableClipboard
            onToggled: GlobalConfig.launcher.enableClipboard = checked
        }

        StepperRow {
            label: Tr.tr("Max history items")
            subtext: Tr.tr("Maximum number of entries kept in clipboard history")
            value: Config.launcher.clipboardMaxItems
            from: 5
            to: 500
            stepSize: 5
            onMoved: v => GlobalConfig.launcher.clipboardMaxItems = v
        }

        StepperRow {
            label: Tr.tr("Clear after (hours)")
            subtext: Tr.tr("Remove unpinned entries older than this, 0 keeps them until you clear them")
            value: Config.launcher.clipboardExpireHours
            from: 0
            to: 720
            stepSize: 1
            onMoved: v => GlobalConfig.launcher.clipboardExpireHours = v
        }

        StepperRow {
            last: true
            label: Tr.tr("Max entry size (KB)")
            subtext: Tr.tr("Skip storing clipboard items larger than this limit")
            value: Math.round(Config.launcher.clipboardMaxBytes / 1024)
            from: 64
            to: 4096
            stepSize: 64
            onMoved: v => GlobalConfig.launcher.clipboardMaxBytes = v * 1024
        }

        // Fuzzy search
        SectionHeader {
            text: Tr.tr("Fuzzy search")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Apps")
            checked: GlobalConfig.launcher.useFuzzy.apps
            onToggled: GlobalConfig.launcher.useFuzzy.apps = checked
        }

        ToggleRow {
            text: Tr.tr("Actions")
            checked: GlobalConfig.launcher.useFuzzy.actions
            onToggled: GlobalConfig.launcher.useFuzzy.actions = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Wallpapers")
            checked: GlobalConfig.launcher.useFuzzy.wallpapers
            onToggled: GlobalConfig.launcher.useFuzzy.wallpapers = checked
        }
    }
}
