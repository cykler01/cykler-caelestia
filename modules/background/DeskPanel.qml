pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.nexus

// NOTE(fork): one of Nexus's panel settings pages (Utilities, Taskbar, Dashboard, Sidebar), hosted
// in the desktop editor's drawer (DeskEditor.qml). It is the Panels stack from Nexus itself, with
// a NexusState of its own, so a row that opens a sub-page (the taskbar's entries, the dashboard's
// widgets) opens it here, with the back arrow, exactly as it does in Nexus.
//
// The stack starts on the panel, not on the Panels list: the panel is pushed straight away over
// the list, and its own back arrow is taken off, so there is nothing to go back to from it
Item {
    id: root

    required property ShellScreen screen
    // The panel's sub-page number in the Panels stack (PageCompRegistry)
    required property int subPage

    property Item stack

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
        if (root.stack.currentItem)
            root.stack.currentItem.isSubPage = false;
    }

    onSubPageChanged: build()
    Component.onCompleted: build()
}
