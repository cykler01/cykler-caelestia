pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Lyrics")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Lyrics")
        }

        ToggleRow {
            first: true
            last: !GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics desktop lyrics song text music wallpaper
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Show synced lyrics on the wallpaper")
            checked: GlobalConfig.background.desktopLyrics.enabled
            onToggled: GlobalConfig.background.desktopLyrics.enabled = checked
        }

        ToggleRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            // SEARCH: lyrics hide windows open tile auto wallpaper
            text: Tr.tr("Hide when windows are open")
            subtext: Tr.tr("Fade the lyrics out while the workspace has windows on it")
            checked: Config.background.desktopLyrics.hideWithWindows ?? true
            onToggled: GlobalConfig.background.desktopLyrics.hideWithWindows = checked
        }

        ToggleRow {
            visible: GlobalConfig.background.desktopLyrics.enabled
            last: true
            // SEARCH: lyrics hide silent silence paused quiet auto
            text: Tr.tr("Hide when silent")
            subtext: Tr.tr("Fade the lyrics out while no audio is playing")
            checked: Config.background.desktopLyrics.autoHide ?? true
            onToggled: GlobalConfig.background.desktopLyrics.autoHide = checked
        }
    }
}
