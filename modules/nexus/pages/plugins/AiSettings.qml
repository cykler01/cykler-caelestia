pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components.controls
import qs.modules.launcher.services
import qs.modules.nexus.common

// NOTE(fork): the AI search & chat plugin's settings, moved here from the Launcher and Sidebar pages.
// The plugin counts as installed while either half is on, so the last one left on can't be switched
// off here - removing the plugin does that
ColumnLayout {
    id: root

    readonly property bool search: GlobalConfig.launcher.enableAiSearch
    readonly property bool chat: GlobalConfig.sidebar.aiChat ?? false

    // The AI services Ai.qml can ask, offered in the order it lists them so the stored provider id is
    // all the rest of the shell has to know
    readonly property Component providerItem: Component {
        MenuItem {}
    }

    readonly property list<MenuItem> providerItems: Ai.providers.map(p => root.providerItem.createObject(root, {
            text: p.name,
            icon: p.icon,
            value: p.id
        }))

    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        first: true
        text: Tr.tr("Where it shows")
    }

    ToggleRow {
        first: true
        // SEARCH: ai launcher action ask question
        text: Tr.tr("Launcher search")
        subtext: Tr.tr("Ask a question from the launcher with the AI action")
        checked: root.search
        enabled: !root.search || root.chat
        onToggled: GlobalConfig.launcher.enableAiSearch = checked
    }

    ToggleRow {
        last: true
        // SEARCH: ai chat sidebar tab conversation
        text: Tr.tr("Sidebar chat")
        subtext: Tr.tr("A chat tab in the sidebar that saves your conversations")
        checked: root.chat
        enabled: !root.chat || root.search
        onToggled: GlobalConfig.sidebar.aiChat = checked
    }

    SectionHeader {
        text: Tr.tr("Service")
    }

    SelectRow {
        first: true
        label: Tr.tr("Provider")
        subtext: Tr.tr("Which AI service to ask")
        menuItems: root.providerItems
        active: root.providerItems.find(i => i.value === Config.launcher.aiProvider) ?? root.providerItems[0]
        fallbackIcon: "smart_toy"
        onSelected: item => GlobalConfig.launcher.aiProvider = item.value
    }

    TextFieldRow {
        // SEARCH: token secret openai anthropic
        label: Tr.tr("API key")
        subtext: Ai.provider.key ? Tr.tr("Key for %1").arg(Ai.provider.name) : Tr.tr("%1 needs no key").arg(Ai.provider.name)
        value: GlobalConfig.launcher.aiApiKey
        onEditingFinished: value => GlobalConfig.launcher.aiApiKey = value.trim()
    }

    TextFieldRow {
        label: Tr.tr("Model")
        subtext: Ai.provider.defaultModel ? Tr.tr("Model to ask; empty uses %1").arg(Ai.provider.defaultModel) : Tr.tr("Model to ask, which this provider needs you to name")
        placeholderText: Ai.provider.defaultModel
        value: GlobalConfig.launcher.aiModel
        onEditingFinished: value => GlobalConfig.launcher.aiModel = value.trim()
    }

    TextFieldRow {
        last: true
        label: Tr.tr("Base URL")
        subtext: Ai.provider.baseUrl ? Tr.tr("Leave empty to use %1's own").arg(Ai.provider.name) : Tr.tr("API endpoint for an OpenAI-compatible service")
        placeholderText: Ai.provider.baseUrl
        value: GlobalConfig.launcher.aiBaseUrl
        onEditingFinished: value => GlobalConfig.launcher.aiBaseUrl = value.trim()
    }
}
