pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.components
import qs.modules.nexus
import qs.modules.nexus.pages.assets
import qs.modules.nexus.pages.panels

// NOTE(fork): a page of Nexus's desktop settings, hosted in the desktop editor's drawer
// (DeskEditor.qml) so the desktop's own look can be changed from the desktop itself: the line along
// the bottom of the screen ("text") and the floor equalizer ("floorEq"). Each is the page Nexus has,
// with a NexusState of its own, the same way DeskPanel.qml hosts the panel pages - only these are a
// single page each, with no short page and no stack above them
Item {
    id: root

    required property ShellScreen screen
    // Which page to show: "text" for the bottom line, "floorEq" for the floor equalizer
    required property string kind

    NexusState {
        id: nState

        screen: root.screen
    }

    // NOTE(fork): the two slide past each other when switching, in the order their buttons sit in
    // the toolbar (the text, then the equalizer), rather than one blinking into the other's place
    BottomTextsPage {
        readonly property bool current: root.kind === "text"

        x: current ? 0 : -root.width * 0.15
        width: root.width
        height: root.height
        opacity: current ? 1 : 0
        visible: opacity > 0
        enabled: current
        nState: nState
        // The drawer has nowhere to go back to, so the page opens without its back arrow
        isSubPage: false

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    EqualizerPanel {
        readonly property bool current: root.kind === "floorEq"

        x: current ? 0 : root.width * 0.15
        width: root.width
        height: root.height
        opacity: current ? 1 : 0
        visible: opacity > 0
        enabled: current
        nState: nState
        isSubPage: false

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }
}
