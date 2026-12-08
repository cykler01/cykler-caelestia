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
// Some rows open another page of Nexus rather than a sub-page of the panel - the taskbar's "Screen
// edge" goes to Layout, its step-size row to Services - so the drawer follows the page index as
// well, and the page it leaves gets a back arrow to the panel it came from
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

    readonly property int panelPageIdx: PageRegistry.indexOfKey("panels")

    property Item stack
    // Showing Nexus's full page rather than the short one
    property bool showAll
    // The page the drawer is showing, as its index in Nexus and the sub-pages it is down, so a
    // move to another page can leave it on a stack to come back to
    property var current: null
    property var backStack: []
    // Set while the page index is being moved on purpose, so the move is not taken for a row
    // opening another page and stacked as one to come back to
    property bool navigating

    DeskQuick {
        anchors.fill: parent
        visible: !root.showAll
        panel: root.panel
        screenState: root.screenState
        onAllSettings: {
            root.showAll = true;
            root.openPanel();
        }
    }

    TextButton {
        id: back

        visible: root.showAll
        text: Tr.tr("‹  Main settings")
        type: TextButton.Text
        onClicked: root.closeAll()
    }

    // Back to the short page, dropping the full one and wherever it had been taken
    function closeAll(): void {
        root.showAll = false;
        root.backStack = [];
        root.current = null;
        if (root.stack) {
            root.stack.destroy();
            root.stack = null;
        }
    }

    NexusState {
        id: nState

        screen: root.screen
    }

    // Back to the panel's own page, however the drawer was left before
    function openPanel(): void {
        root.navigating = true;
        root.backStack = [];
        if (nState.currentPageIdx !== root.panelPageIdx)
            nState.currentPageIdx = root.panelPageIdx;
        nState.subPageIdxStack = [root.subPage];
        root.build();
        root.navigating = false;
    }

    function goBack(): void {
        if (root.backStack.length === 0)
            return;
        const entry = root.backStack[root.backStack.length - 1];
        root.navigating = true;
        root.backStack = root.backStack.slice(0, -1);
        nState.currentPageIdx = entry.pageIdx;
        nState.subPageIdxStack = entry.subPageIdxStack;
        root.build();
        root.navigating = false;
    }

    // Built again whenever the page or the panel changes, so each opens on its own first page
    // rather than on wherever the last one was left
    function build(): void {
        if (root.stack) {
            root.stack.destroy();
            root.stack = null;
        }

        const idx = nState.currentPageIdx;
        root.current = {
            pageIdx: idx,
            subPageIdxStack: [...nState.subPageIdxStack]
        };

        const comp = PageCompRegistry.pageComps[idx] ?? PageCompRegistry.placeholderComp;
        if (!comp)
            return;
        root.stack = comp.createObject(root, {
            nState: nState
        });
        if (!root.stack)
            return;
        root.stack.anchors.fill = root;
        root.stack.anchors.topMargin = back.height + Tokens.spacing.small;

        const page = root.stack.currentItem;
        const canGoBack = root.backStack.length > 0;
        if (!page || page.isSubPage === undefined)
            return;
        // Only the panel's own page opens without a way back; another page keeps the page's own
        // back arrow, pointed at the page it was opened from
        page.isSubPage = canGoBack;
        if (!canGoBack || page.backPressed === undefined)
            return;
        page.handlesBack = true;
        page.backPressed.connect(root.goBack);
    }

    // A different panel opens on its short page again
    onSubPageChanged: closeAll()

    Connections {
        // A row on the page asked for another page of Nexus, the way it does there. Built on the
        // next turn, so everything else that goes with the move - the sub-pages it is opened on,
        // a search result's highlight - is in place by the time the page is made
        function onCurrentPageIdxChanged(): void {
            if (root.navigating || !root.showAll)
                return;
            if (root.current && root.current.pageIdx !== nState.currentPageIdx)
                root.backStack = [...root.backStack, root.current];
            // Another page starts at its first sub-page, not on the one the last page was down
            if (nState.subPageIdxStack.length > 0)
                nState.subPageIdxStack = [];
            Qt.callLater(root.build);
        }

        // The same page again, rebuilt in place: nothing to stack, and the page it was opened
        // from is still the one to go back to
        function onReloadPage(): void {
            if (!root.navigating && root.showAll)
                root.build();
        }

        target: nState
    }
}
