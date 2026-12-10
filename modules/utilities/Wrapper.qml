pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import qs.components
import qs.modules.sidebar as Sidebar
import qs.modules.bar.popouts as BarPopouts

Item {
    id: root

    required property ScreenState screenState
    required property Sidebar.Wrapper sidebar
    required property BarPopouts.Wrapper popouts
    property real horizontalStretch
    property matrix4x4 deformMatrix

    readonly property PersistentProperties props: PersistentProperties {
        property bool recordingListExpanded: false
        property string recordingConfirmDelete
        property string recordingMode

        reloadableId: "utilities"
    }
    readonly property bool showUtils: screenState.utilities && Config.utilities.enabled && !(screenState.session && Config.session.enabled)
    readonly property bool shouldBeActive: (sidebar.shouldBeActive && !Config.sidebar.fullHeight) || showUtils
    readonly property real totalPadding: content.anchors.margins + CUtils.clamp(content.anchors.margins - Config.border.thickness, 0, content.anchors.margins)
    readonly property real nonAnimHeight: ((content.item as Content)?.nonAnimHeight ?? 0) + totalPadding
    property real offsetScale: shouldBeActive ? 0 : 1
    property real utilLerp: showUtils ? 0 : 1
    property real sidebarLerp

    visible: offsetScale < 1
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight + totalPadding
    implicitWidth: {
        const a = sidebar.width * (1 - sidebar.offsetScale) * horizontalStretch;
        const b = Tokens.sizes.utilities.width;
        const t = Math.min(sidebarLerp, Math.max(0, utilLerp));
        return a * t + b * (1 - t);
    }
    opacity: 1 - offsetScale
    // The cards are laid out at a fixed width (below) and cut at the moving edge
    clip: true

    states: State {
        name: "attachedToSidebar"
        when: root.sidebar.shouldBeActive

        PropertyChanges {
            root.sidebarLerp: 1
        }
    }

    transitions: [
        Transition {
            from: ""

            Anim {
                property: "sidebarLerp"
                duration: Tokens.anim.durations.expressiveDefaultSpatial / 2
                easing: Tokens.anim.standardAccel
            }
        },
        Transition {
            to: ""

            Anim {
                property: "sidebarLerp"
                duration: Tokens.anim.durations.expressiveDefaultSpatial / 2
                easing: Tokens.anim.standardDecel
            }
        }
    ]

    Behavior on offsetScale {
        Anim {}
    }

    Behavior on utilLerp {
        Anim {}
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large

        // Built once and kept alive: tearing it down on close meant every open re-instantiated
        // the cards asynchronously, so they popped in one by one instead of being there instantly
        asynchronous: true
        active: true

        sourceComponent: Content {
            // The content itself keeps its normal (unmirrored) layout
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true
            // Laid out at the panel's resting width, not the animated one: following the animation
            // re-laid out every card on every frame and made the open/close judder
            implicitWidth: (root.screenState.sidebar && !root.showUtils ? root.sidebar.implicitWidth : Tokens.sizes.utilities.width) - root.totalPadding
            props: root.props
            screenState: root.screenState
            popouts: root.popouts
            deformMatrix: root.deformMatrix
        }
    }
}
