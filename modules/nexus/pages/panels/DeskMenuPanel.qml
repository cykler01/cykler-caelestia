pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.utils
import qs.modules.nexus.common

// NOTE(fork): what the desktop's right-click menu (modules/background/DeskMenu.qml) offers, and in
// what order. The entries themselves are listed in utils/DeskMenuCatalog.qml
PageBase {
    id: root

    // Every entry the menu can take, grouped, for the add dialog. One already on the list is left out
    // unless it is a divider, which can be there any number of times
    readonly property var addable: {
        const listed = (Config.background.deskMenu.values ?? []).map(e => e.id);
        return Object.keys(DeskMenuCatalog.entries).filter(id => (id === "divider" || !listed.includes(id)) && DeskMenuCatalog.available(id)).map(id => ({
                    id,
                    icon: DeskMenuCatalog.iconFor(id),
                    label: `${DeskMenuCatalog.entries[id].group} · ${DeskMenuCatalog.labelFor(id)}`
                }));
    }

    title: Tr.tr("Right-click menu")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Entries")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("What the menu shows when you right-click the desktop, top to bottom. Drag to reorder, switch one off to hide it, or add more below - screenshots, OCR, Google Lens, lock, the session menu and more. Dividers at either end or next to another are left out.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        ListEditor {
            function labelFor(item: var): string {
                return DeskMenuCatalog.labelFor(item.id);
            }

            function toggledFor(item: var): bool {
                return item.enabled;
            }

            z: 1
            first: true
            values: Config.background.deskMenu.values
            onItemMoved: (from, to) => GlobalConfig.background.deskMenu.move(from, to)
            onItemRemoved: index => GlobalConfig.background.deskMenu.remove(index)
            onItemToggled: (index, checked) => GlobalConfig.background.deskMenu.at(index).enabled = checked
        }

        DialogSelectButton {
            rootParent: root.flickable
            icon: "add"
            label: Tr.tr("Add entry")
            header: Tr.tr("Add to the menu")
            acceptLabel: Tr.trCtx("Add", "button")
            model: root.addable

            onAccepted: {
                if (!selectedItem)
                    return;

                GlobalConfig.background.deskMenu.insert({
                    id: selectedItem,
                    enabled: true
                });
            }
        }

        SectionHeader {
            text: Tr.tr("Reset")
        }

        RowButton {
            first: true
            last: true
            icon: "restart_alt"
            // SEARCH: desktop right click context menu reset default
            text: Tr.tr("Restore the default menu")
            subtext: Tr.tr("Put every entry back where it started, with the extra ones switched off")
            // Rebuilt from the list's default rather than reset, so it is one change the menu follows
            onClicked: {
                const list = GlobalConfig.background.deskMenu;
                const defaults = GlobalConfig.background.descriptorFor("deskMenu").defaultValue ?? [];
                list.clear();
                for (const e of defaults)
                    list.insert({
                        id: e.id,
                        enabled: e.enabled
                    });
            }
        }
    }
}
