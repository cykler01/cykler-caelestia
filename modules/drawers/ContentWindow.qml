pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Blobs
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.containers
import qs.services
import qs.modules.bar
import qs.modules.festive

StyledWindow {
    id: root

    readonly property alias bar: bar
    readonly property alias interactionWrapper: interactions
    // NOTE(fork): for the bottom exclusion zone, which keeps the dock's space free (see Exclusions.qml)
    readonly property Item dock: panels.dock

    readonly property ScreenState screenState: ShellState.forScreen(screen)

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property HyprlandWorkspace specialWs: Hypr.specialWorkspaceFor(monitor)
    readonly property bool hasFullscreenOnNormalWs: Hypr.hasFullscreenWindowOnWs(monitor?.activeWorkspace)
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(monitor)

    // On an empty workspace the bar's middle stretch can be dropped so the wallpaper shows through
    // (config bar.hideMiddleOnDesktop). Floating windows don't count as covering the desktop.
    // NOTE(fork): a window only counts once Hyprland has said it is tiled. A new one has no details
    // until the refresh that follows its opening comes back, and reading that as tiled filled the
    // bar in for a moment under every floating window that opened on an empty desktop (Nexus, say)
    readonly property bool desktopEmpty: monitor?.activeWorkspace?.toplevels?.values.every(t => t.lastIpcObject?.floating !== false) ?? true
    readonly property bool middleHidden: contentItem.Config.bar.hideMiddleOnDesktop && desktopEmpty && bar.hasMiddle && !hasFullscreen
    property real middleProg: middleHidden ? 1 : 0

    readonly property real dashboardShift: shiftFor(panels.dashboard, panels.dashboard.atTop)

    readonly property real launcherShift: shiftFor(panels.launcher, panels.launcher.atTop)

    readonly property real notchShift: shiftFor(panels.notch, true)

    property real fsTransitionProg: hasFullscreen ? 1 : 0

    readonly property real sdfBorderOffset: 2 * fsTransitionProg // SDFs joins are not exact, so offset by 2px to ensure nothing shows

    readonly property real borderThickness: contentItem.Config.border.thickness * (1 - fsTransitionProg)
    readonly property real roundingScale: (GameMode.enabled && GlobalConfig.utilities.gameMode.options["decoration:rounding"] === 0 ? 0 : 1) * (1 - fsTransitionProg)
    readonly property real borderRounding: contentItem.Config.border.rounding * root.roundingScale
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg)

    readonly property real borderLayoutThickness: hasFullscreen ? 0 : contentItem.Config.border.thickness

    property color surfaceColour: Colours.tPalette.m3surface

    // NOTE(fork): the dot in the frame's top-right corner (border.notifBadge), shown for as long as anything is
    // left in the notification centre. Held back while a popup is up, where it would merge into the popup's panel
    readonly property bool badgeShown: contentItem.Config.border.notifBadge && Notifs.notClosed.length > 0 && Notifs.popups.length === 0 && !hasFullscreen
    property real badgeProg: badgeShown ? 1 : 0
    // Where the dot sits: tucked into the frame's corner, halfway along the diagonal from the screen's corner to
    // the frame's rounded inner edge, where the frame is at its thickest
    readonly property real badgeCx: width - (bar.insetRight + borderRounding * (1 - Math.SQRT1_2)) / 2
    readonly property real badgeCy: (bar.insetTop + borderRounding * (1 - Math.SQRT1_2)) / 2

    readonly property int dragMaskPadding: {
        if (focusGrab.active || panels.popouts.isDetached)
            return 0;

        // NOTE(fork): the desk editor's own controls sit near the edges of an empty workspace (its
        // toolbar right down at the bottom on the Dashboard page), and this band took every click
        // meant for them
        if (screenState.deskEdit)
            return 0;

        if (specialWs || monitor?.activeWorkspace?.toplevels.values.length > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (contentItem.Config[panel].enabled)
                thresholds.push(contentItem.Config[panel].dragThreshold);
        return Math.max(...thresholds);
    }

    // The same move for the notch going into / out of the bar. It uses the same animation as middleProg and starts
    // in the same instant, so the frame, the notch and its content stay in step.
    property real notchMorph: desktopEmpty ? 1 : 0

    // Vertical offset for a panel hanging from the top or bottom edge: while the bar's middle is cut away the
    // frame is thinner there, so a panel sitting in that stretch moves back towards the screen edge to stay
    // attached to it. A panel over one of the bar's ends (or overlapping them) stays where it is.

    function shiftFor(panel: Item, atTop: bool): real {
        if (!(atTop ? bar.onTop : bar.onBottom))
            return 0;

        const left = panel.x + bar.insetLeft;
        if (left < bar.middleStart || left + panel.width > bar.middleEnd)
            return 0;

        return (atTop ? -1 : 1) * bar.cutDepth * middleProg;
    }

    onHasFullscreenChanged: {
        screenState.launcher = false;
        screenState.session = false;
        screenState.dashboard = false;
        panels.popouts.close();
    }

    name: "drawers"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (fsTransitionProg > 0 && contentItem.Config.general.showOverFullscreen) || (specialWs && hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top
    // The sidebar's library tab has a search field, its to-do tab has add-task and scheduling
    // fields, its notepad tab is a text editor and its AI chat tab has a composer, so it takes
    // the keyboard while any is up. So
    // does the timer panel, which has a field whether or not a tab is up behind it, and an empty
    // notification dock, where space starts the dino game
    WlrLayershell.keyboardFocus: screenState.launcher || screenState.session || (screenState.dashboard && screenState.processList) || (screenState.sidebar && (screenState.notifPopoutTabKey !== "notifications" || screenState.timerPane || screenState.dinoGame || Notifs.list.every(n => n.closed))) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    mask: hasFullscreen ? emptyRegion : regions

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on badgeProg {
        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on fsTransitionProg {
        Anim {}
    }

    // No overshoot here: the frame's thickness follows this, and a bouncy curve makes the blobs smooth the
    // overshoot into a wobbly ramp at the ends of the bar
    Behavior on middleProg {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on notchMorph {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on surfaceColour {
        CAnim {}
    }

    Region {
        id: emptyRegion

        x: panels.notifications.x + bar.insetLeft
        y: panels.notifications.y + bar.insetTop
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: panels.osdLeft ? 0 : root.width - width
            y: panels.osdWrapper.y + bar.insetTop
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + (panels.osdLeft ? bar.insetLeft : bar.insetRight)
            height: panels.osd.height
        }
    }

    Regions {
        id: regions

        bar: bar
        panels: panels
        win: root
    }

    HyprlandFocusGrab {
        id: focusGrab

        active: {
            const s = root.screenState;
            const conf = root.contentItem.Config;
            // NOTE(fork): the desktop editor holds panels open to show their settings working
            // (DeskEditor.qml); clicking in its drawer must not put them away
            if (s.deskEdit)
                return false;
            if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled) || (s.sidebar && conf.sidebar.enabled))
                return true;
            if (!conf.dashboard.showOnHover && s.dashboard && conf.dashboard.enabled)
                return true;
            if (panels.popouts.currentName.startsWith("traymenu") && (panels.popouts.current as StackView)?.depth > 1)
                return true;
            return false;
        }
        windows: [root]
        onCleared: {
            root.screenState.launcher = false;
            root.screenState.session = false;
            root.screenState.sidebar = false;
            root.screenState.dashboard = false;
            panels.popouts.hasCurrent = false;
            bar.closeTray();
        }
    }

    StyledRect {
        anchors.fill: parent
        opacity: (root.screenState.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: Colours.palette.m3scrim

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    // NOTE(fork): the authentication prompt's dimming, while its panel is drawn here (see authBg):
    // under the panel rather than over it, which is all the prompt's own window could do
    StyledRect {
        anchors.fill: parent
        visible: authBg.hosting
        color: Qt.alpha(Colours.palette.m3scrim, 0.45 * NotchIsland.authProg)
    }

    // NOTE(fork): the lights plugin's string along the top of the screen. Drawn here, under the frame,
    // rather than in the festive layer: that window is only mapped once the lights are switched on,
    // which put it over this one and the lights over the notch. Here the frame hides the wire's
    // ends and the notch and every panel hang in front of the bulbs
    Loader {
        x: bar.insetLeft
        y: bar.insetTop - 2
        width: root.width - bar.insetLeft - bar.insetRight
        active: GlobalConfig.plugins.lights.enabled && GlobalConfig.plugins.lights.screen && !root.hasFullscreen

        sourceComponent: LightString {
            sag: 12
            animate: PowerSaving.animations
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.surfaceColour.a
        // The layer also makes the frame's opacity apply to all the blobs as one surface. Without it, where two blobs
        // overlap (the notch on the bar, say) the translucent colour is applied twice and shows as darker patches, so
        // it is only dropped when there is no shadow to draw and the frame is fully opaque.
        layer.enabled: PowerSaving.shadows || root.surfaceColour.a < 1
        layer.effect: MultiEffect {
            shadowEnabled: PowerSaving.shadows
            blurMax: 15
            shadowColor: Qt.alpha(Colours.palette.m3shadow, Math.max(0, root.shadowOpacity))
        }

        BlobGroup {
            id: blobGroup

            color: root.surfaceColour
            smoothing: root.contentItem.Config.border.smoothing
        }

        BlobInvertedRect {
            anchors.fill: parent
            anchors.margins: -50 // Make border thicker to smooth out bulge from closed drawers
            group: blobGroup
            radius: root.borderRounding
            // Along the bar's edge the frame thins back to the plain border while the middle is hidden;
            // the two capsules below then carry the ends of the bar
            borderLeft: bar.insetLeft - (bar.onLeft ? bar.cutDepth * root.middleProg : 0) - anchors.margins - root.sdfBorderOffset
            borderRight: bar.insetRight - (bar.onRight ? bar.cutDepth * root.middleProg : 0) - anchors.margins - root.sdfBorderOffset
            borderTop: bar.insetTop - (bar.onTop ? bar.cutDepth * root.middleProg : 0) - anchors.margins - root.sdfBorderOffset
            borderBottom: bar.insetBottom - (bar.onBottom ? bar.cutDepth * root.middleProg : 0) - anchors.margins - root.sdfBorderOffset
        }

        // The two ends of the bar while its middle is hidden. Overshoot the screen edge so only the inner
        // corners are rounded, and they join the thin frame like any other hanging panel.
        BlobRect {
            group: blobGroup
            radius: Tokens.rounding.extraLarge
            x: bar.vertical ? (bar.onLeft ? -radius : root.width - bar.thickness) : -radius
            y: bar.vertical ? -radius : (bar.onTop ? -radius : root.height - bar.thickness)
            implicitWidth: root.middleProg <= 0.01 ? 0 : bar.vertical ? bar.thickness + radius : bar.middleStart + radius
            implicitHeight: root.middleProg <= 0.01 ? 0 : bar.vertical ? bar.middleStart + radius : bar.thickness + radius
        }

        BlobRect {
            group: blobGroup
            radius: Tokens.rounding.extraLarge
            x: bar.vertical ? (bar.onLeft ? -radius : root.width - bar.thickness) : bar.middleEnd
            y: bar.vertical ? bar.middleEnd : (bar.onTop ? -radius : root.height - bar.thickness)
            implicitWidth: root.middleProg <= 0.01 ? 0 : bar.vertical ? bar.thickness + radius : root.width - bar.middleEnd + radius
            implicitHeight: root.middleProg <= 0.01 ? 0 : bar.vertical ? root.height - bar.middleEnd + radius : bar.thickness + radius
        }

        // NOTE(fork): the authentication prompt's panel, drawn with the rest so it joins the top edge
        // and settles like they do. The prompt's own window holds the keyboard and draws what is in
        // the panel, over this (see modules/polkit and NotchIsland.authHosted)
        BlobRect {
            id: authBg

            // Not under a fullscreen app, where the frame is put away: the prompt draws its own then
            readonly property bool hosting: NotchIsland.authScreen === root.screen && !root.hasFullscreen && NotchIsland.authProg > 0.001

            group: blobGroup
            x: NotchIsland.authX
            y: NotchIsland.authY
            implicitWidth: hosting ? NotchIsland.authWidth : 0
            implicitHeight: hosting ? NotchIsland.authHeight : 0
            radius: NotchIsland.authRadius
            deformScale: (0.1 * Config.appearance.deformScale) / 10000
        }

        PanelBg {
            id: dashBg

            panel: panels.dashboard
            deformAmount: 0.1
            y: panels.dashboard.y + bar.insetTop + root.dashboardShift
        }

        PanelBg {
            id: notchBg

            // NOTE(fork): stretched sideways over the side bubbles (a countdown, a stopwatch, a download,
            // a recording) rather than each bubble having a shape of its own. Separate shapes blended
            // together bulge wherever they meet or overlap, which ran a ripple along the bottom of the
            // row; one shape keeps its outline even. It grows and shrinks with each bubble's prog, so
            // they still come and go smoothly
            readonly property real leftExt: {
                const n = panels.notch;
                return Math.max(0, ...[n.downloadBubble, n.recordingBubble, n.shelfBubble].map(b => b.visible ? -b.x * b.prog : 0));
            }
            readonly property real rightExt: {
                const n = panels.notch;
                return Math.max(0, ...[n.timerBubble, n.stopwatchBubble, n.buildBubble].map(b => b.visible ? (b.x + b.width - n.width) * b.prog : 0));
            }

            panel: panels.notch
            deformAmount: 0.1

            x: panels.notch.x + bar.insetLeft - leftExt
            y: panels.notch.bgY + bar.insetTop + root.notchShift
            // No background of its own once it sits inside the bar. It slides up into the band at full size first
            // (shrinking it on the way makes the blob renderer smooth it into a wedge under the bar)
            implicitHeight: panels.notch.inBarProg > 0.999 ? 0 : panels.notch.height
            implicitWidth: panels.notch.inBarProg > 0.999 ? 0 : panels.notch.width + leftExt + rightExt
        }

        // NOTE(fork): the dock's panel when it is attached to the frame; floating, it draws its own
        PanelBg {
            id: dockBg

            panel: panels.dock
            deformAmount: 0.1
            implicitWidth: closed || panels.dock.floating ? 0 : panels.dock.width
            implicitHeight: closed || panels.dock.floating ? 0 : panels.dock.height
        }

        PanelBg {
            id: launcherBg

            panel: panels.launcher
            deformAmount: 0.1
            y: panels.launcher.y + bar.insetTop + root.launcherShift
        }

        PanelBg {
            id: sessionBg

            panel: panels.sessionWrapper
            deformAmount: 0.2
            x: panels.sessionWrapper.x + panels.session.x + bar.insetLeft
            // Closed panels hide under the frame; with the bar's middle cut away that can be uncovered, so a
            // closed panel gets no size at all (the blob renderer skips empty shapes)
            implicitWidth: panels.session.offsetScale < 0.999 ? panels.session.width : 0
        }

        PanelBg {
            id: sidebarBg

            panel: panels.sidebar
            deformAmount: 0.03
            implicitWidth: panels.sidebar.offsetScale < 0.999 ? panel.width : 0
            implicitHeight: panel.height * (1 / rawDeformMatrix.m22) + 2
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [utilsBg]
            // The corner where the sidebar meets the utilities panel is on the panels' inner side
            bottomLeftRadius: panels.stackLeft ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
            bottomRightRadius: panels.stackLeft ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius
        }

        PanelBg {
            id: osdBg

            panel: panels.osdWrapper
            deformAmount: 0.25
            x: panels.osdWrapper.x + panels.osd.x + bar.insetLeft
            implicitWidth: panels.osd.offsetScale < 0.999 ? panels.osd.width : 0
        }

        PanelBg {
            id: notifsBg

            panel: panels.notifications
        }

        PanelBg {
            id: utilsBg

            panel: panels.utilities
            deformAmount: panels.sidebar.visible ? 0.1 : 0.15
            implicitWidth: panels.utilities.offsetScale < 0.999 ? panel.width : 0
            exclude: panels.sidebar.offsetScale > 0.08 ? [] : [sidebarBg]
            topLeftRadius: panels.stackLeft ? radius : Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius
            topRightRadius: panels.stackLeft ? Math.max(0, Math.min(1, panels.sidebar.offsetScale / 0.3)) * radius : radius
        }

        PanelBg {
            id: popoutBg

            // Extra width to prevent vertical movement deformation partially detaching panel from bar
            property real extraWidth: panels.popouts.isDetached ? 0 : 0.2
            // The extra size is tucked under the bar, so it grows towards the bar's side
            readonly property real extraOffset: (bar.onRight || bar.onBottom) && !panels.popouts.isDetached ? 0 : (bar.vertical ? panels.popouts.width : panels.popouts.height) * extraWidth

            // A closed popout tucks itself under the bar band; with the bar's middle cut away nothing covers that
            // spot any more, so the box is given no size at all while the popout is closed (the blob renderer skips
            // empty shapes, it does not look at `visible`)
            readonly property bool open: panels.popoutsWrapper.offsetScale < 0.999

            panel: panels.popoutsWrapper
            deformAmount: panels.popouts.isDetached ? 0.05 : panels.popouts.hasCurrent ? 0.15 : 0.1
            x: bar.vertical ? panels.popoutsWrapper.x + panels.popouts.x + bar.insetLeft - extraOffset : panels.popoutsWrapper.x + bar.insetLeft
            y: bar.vertical ? panels.popoutsWrapper.y + bar.insetTop : panels.popoutsWrapper.y + panels.popouts.y + bar.insetTop - extraOffset
            implicitWidth: !open ? 0 : bar.vertical ? panels.popouts.width * (1 + extraWidth) : panels.popoutsWrapper.width
            implicitHeight: !open ? 0 : bar.vertical ? panels.popoutsWrapper.height : panels.popouts.height * (1 + extraWidth)

            Behavior on extraWidth {
                Anim {}
            }
        }
    }

    Interactions {
        id: interactions

        screen: root.screen
        popouts: panels.popouts
        screenState: root.screenState
        panels: panels
        bar: bar
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen

        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            bar: bar
            borderThickness: root.borderThickness

            utilities.horizontalStretch: (sidebarBg.rawDeformMatrix.m11 - 1) / 2 + 1
            utilities.deformMatrix: utilsBg.rawDeformMatrix

            dashboard.transform: [
                Matrix4x4 {
                    matrix: dashBg.deformMatrix
                },
                Translate {
                    y: root.dashboardShift
                }
            ]
            dock.transform: Matrix4x4 {
                matrix: dockBg.deformMatrix
            }
            launcher.transform: [
                Matrix4x4 {
                    matrix: launcherBg.deformMatrix
                },
                Translate {
                    y: root.launcherShift
                }
            ]
            notch.morph: root.notchMorph
            notch.transform: Translate {
                y: root.notchShift
            }
            session.transform: Matrix4x4 {
                matrix: sessionBg.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: sidebarBg.deformMatrix
            }
            osd.transform: Matrix4x4 {
                matrix: osdBg.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: notifsBg.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: utilsBg.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: popoutBg.deformMatrix
            }
        }

        BarWrapper {
            id: bar

            // Spans the frame; the bar positions its own strip on the configured edge
            anchors.fill: parent

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts

            fullscreen: root.hasFullscreen
            borderThickness: root.borderThickness
            middleHidden: root.middleHidden
        }
    }

    // NOTE(fork): the unread dot itself, sat in the frame's top-right corner
    Rectangle {
        readonly property real d: 8

        x: root.badgeCx - d / 2
        y: root.badgeCy - d / 2
        width: d
        height: d
        radius: d / 2
        visible: root.badgeProg > 0.01
        scale: root.badgeProg
        color: Colours.palette.m3primary
    }

    // Screen rounding: black inverted corners drawn over the frame's edges
    Loader {
        anchors.fill: parent
        asynchronous: true
        active: Config.border.screenRounding * root.roundingScale > 0

        sourceComponent: ScreenCorners {
            radius: Config.border.screenRounding * root.roundingScale
        }
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "rootWindow"
        component: root
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "interactionWrapper"
        component: interactions
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "bar"
        component: bar
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "panels"
        component: panels
    }

    // NOTE(fork): one of the notch's side bubbles. It sits in the notch's coordinates rather than
    // the panel area's, and is sized by the bubble's own eased progress so the circle grows out of
    // nothing (and collapses back into it) with the content it holds, centred the whole way. The
    // bubble's width is its own to decide - it opens out into a pill when hovered - so the shape
    // follows it and stays fully rounded at whatever width it has reached.
    //
    // The shape also reaches back under whatever it stands beside, far enough that the two are
    // drawn as one surface rather than as two shapes pinched together at a waist. Only the shape
    // reaches: the bubble's content stays where it is, so the ring is never pushed into the clock.
    // NOTE(fork): which screen's drawers window draws the authentication prompt's panel, and what the
    // prompt needs back from it to sit in that panel (see NotchIsland.authHosted)
    Binding {
        target: NotchIsland
        property: "authHosted"
        value: !root.hasFullscreen
        when: NotchIsland.authScreen === root.screen
    }

    Binding {
        target: NotchIsland
        property: "authInsetTop"
        value: bar.insetTop
        when: NotchIsland.authScreen === root.screen
    }

    Binding {
        target: NotchIsland
        property: "authDeform"
        value: authBg.deformMatrix
        when: authBg.hosting
    }

    component PanelBg: BlobRect {
        required property Item panel
        property real deformAmount: 0.15
        // A closed panel has no shape at all: it is parked just past the screen edge, which with a thin frame is
        // invisible but with a tall bar puts it inside the bar, where it shows up as a faint box the size of the panel

        readonly property bool closed: (panel.offsetScale ?? 0) >= 0.999

        group: blobGroup
        x: panel.x + bar.insetLeft
        y: panel.y + bar.insetTop
        implicitWidth: closed ? 0 : panel.width
        implicitHeight: closed ? 0 : panel.height
        radius: Tokens.rounding.extraLarge
        deformScale: (deformAmount * Config.appearance.deformScale) / 10000
    }
}
