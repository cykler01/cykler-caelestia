pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.modules.nexus

// NOTE(fork): one of Nexus's panel settings pages (Utilities, Taskbar, Dashboard, Sidebar), hosted
// in the desktop editor's drawer (DeskEditor.qml). It is the Panels stack from Nexus itself, with
// a NexusState of its own, so a row that opens a sub-page (the taskbar's entries, the dashboard's
// widgets) opens it here, with the back arrow, exactly as it does in Nexus.
//
// The stack starts on the panel, not on the Panels list: the panel is pushed straight away over
// the list, and its own back arrow is taken off, so there is nothing to go back to from it
//
// NOTE(fork): it opens on the panel's main settings on one short page (DeskQuick.qml); the full
// page is built only when "All settings" there is pressed, with a way back
Item {
    id: root

    required property ShellScreen screen
    // The panel's sub-page number in the Panels stack (PageCompRegistry)
    required property int subPage
    // Its key, for the short page: "dashboard", "taskbar", "sidebar" or "utilities"
    required property string panel
    required property var screenState

    property Item stack
    // Showing Nexus's full page rather than the short one
    property bool showAll

    DeskQuick {
        anchors.fill: parent
        visible: !root.showAll
        panel: root.panel
        screenState: root.screenState
        onAllSettings: {
            root.showAll = true;
            root.build();
        }
    }

    TextButton {
        id: back

        visible: root.showAll
        text: Tr.tr("‹  Main settings")
        type: TextButton.Text
        onClicked: {
            root.showAll = false;
            if (root.stack) {
                root.stack.destroy();
                root.stack = null;
            }
        }
    }

    NexusState {
        id: nState

        screen: root.screen
    }

    // Built again whenever the panel changes, so each opens on its own first page rather than on
    // wherever the last one was left
    function build(): void {
        if (root.stack) {
            root.stack.destroy();
            root.stack = null;
        }

        const comp = PageCompRegistry.pageComps[PageRegistry.indexOfKey("panels")];
        if (!comp)
            return;
        nState.subPageIdxStack = [root.subPage];
        root.stack = comp.createObject(root, {
            nState: nState
        });
        if (!root.stack)
            return;
        root.stack.anchors.fill = root;
        root.stack.anchors.topMargin = back.height + Tokens.spacing.small;
        if (root.stack.currentItem)
            root.stack.currentItem.isSubPage = false;
    }

    // A different panel opens on its short page again
    onSubPageChanged: {
        root.showAll = false;
        if (root.stack) {
            root.stack.destroy();
            root.stack = null;
        }
    }
}
