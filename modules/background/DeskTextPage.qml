pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.nexus
import qs.modules.nexus.pages.assets

// NOTE(fork): Nexus's Desktop text page (Shell assets -> Desktop text), hosted in the desktop
// editor's drawer (DeskEditor.qml) so the lines along the bottom of the screen can be changed from
// the desktop itself. It is the page Nexus has, with a NexusState of its own, the same way
// DeskPanel.qml hosts the panel pages - minus the short page those open on, as there is only the
// one page here
Item {
    id: root

    required property ShellScreen screen

    NexusState {
        id: nState

        screen: root.screen
    }

    BottomTextsPage {
        anchors.fill: parent
        nState: nState
        // The drawer has nowhere to go back to, so the page opens without its back arrow
        isSubPage: false
    }
}
