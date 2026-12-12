import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the QR & barcode scanner plugin's settings (see assets/qrscan.sh)
ColumnLayout {
    id: root

    // Ordered to match config::QrScanAction (Copy, Open)
    readonly property list<MenuItem> actionItems: [
        MenuItem {
            readonly property string value: "copy"

            text: Tr.tr("Copy to clipboard")
            icon: "content_copy"
        },
        MenuItem {
            readonly property string value: "open"

            text: Tr.tr("Open it")
            icon: "open_in_new"
        }
    ]

    spacing: Tokens.spacing.extraSmall / 2

    SectionHeader {
        first: true
        text: Tr.tr("After scanning")
    }

    SelectRow {
        first: true
        last: true
        label: Tr.tr("What to do with the code")
        subtext: Tr.tr("Copy it, or open it straight away: a link in your browser, a file in its own app")
        menuItems: root.actionItems
        active: root.actionItems[GlobalConfig.plugins.qrScan.action] ?? root.actionItems[0]
        onSelected: item => GlobalConfig.plugins.qrScan.action = root.actionItems.indexOf(item)
    }
}
