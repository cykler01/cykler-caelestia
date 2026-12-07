pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import qs.components
import qs.services

Singleton {
    property ShellRoot shellRoot

    // NOTE(fork): whether the session lock is up, published here by modules/lock/Lock.qml so
    // anything that has to know (the notch's island, say) does not have to reach into the lock
    property bool sessionLocked

    // NOTE(fork): whether the lock screen layout editor (modules/lockeditor) is open over the
    // focused screen. Nexus > Lock screen > Edit layout opens it; it closes itself
    property bool lockEditorOpen

    // NOTE(fork): asks modules/lock/Lock.qml to lock the session, the same as the lock shortcut
    // (Super+L) does - for buttons in the shell's own menus (the session menu, the quick toggles)
    signal lockRequested
    // NOTE(fork): asks modules/areapicker/AreaPicker.qml to open the screenshot picker, for the
    // things that are not the screenshot keybinds themselves (the hot corners)
    signal screenshotRequested(bool freeze)

    function lockSession(): void {
        lockRequested();
    }

    function openScreenshot(freeze: bool): void {
        screenshotRequested(freeze);
    }

    function anySidebarOpen(): bool {
        return states.instances.some(s => s.sidebar);
    }

    // NOTE(fork): whether something is covering the notch - the session lock, or a drawer the
    // notch hides behind on any screen. The island cannot stand in for a notification popup while
    // it is, since the popup would then be the only place the notification showed up at all; see
    // services/NotchIsland.qml.
    function notchCovered(): bool {
        return sessionLocked || states.instances.some(s => s.dashboard || s.launcher);
    }

    function forScreen(screen: ShellScreen): ScreenState {
        for (const s of states.instances)
            if (s.modelData === screen)
                return s;
        return null;
    }

    function forActive(): ScreenState {
        const mon = Hypr.focusedMonitor;
        for (const s of states.instances)
            if (Hypr.monitorFor(s.modelData) === mon)
                return s;
        return null;
    }

    function componentsFor(screen: ShellScreen): Components {
        for (const c of components.instances)
            if (c.modelData === screen)
                return c;
        return null;
    }

    function componentsForActive(): Components {
        const mon = Hypr.focusedMonitor;
        for (const c of components.instances)
            if (Hypr.monitorFor(c.modelData) === mon)
                return c;
        return null;
    }

    Variants {
        id: states

        model: Screens.screens

        ScreenState {}
    }

    Variants {
        id: components

        model: Screens.screens

        Components {}
    }

    component Components: QtObject {
        required property ShellScreen modelData

        property var background
        property var rootWindow
        property var interactionWrapper
        property var bar
        property var panels
        // NOTE(fork): the click-through layer above windows that the festive plugins draw into
        property var festive

        function find(name: string, rootItem: Item): var {
            return CUtils.findChild(rootItem ?? rootWindow?.contentItem, name);
        }

        function findAll(name: string, rootItem: Item): var {
            return CUtils.findChildren(rootItem ?? rootWindow?.contentItem, name);
        }

        function findMatching(pattern: string, rootItem: Item): var {
            return CUtils.findChildrenMatching(rootItem ?? rootWindow?.contentItem, pattern);
        }
    }

    component ComponentRef: QtObject {
        required property ShellScreen screen
        required property string slot
        required property var component

        readonly property QtObject target: ShellState.componentsFor(screen)

        onTargetChanged: {
            if (target)
                target[slot] = component;
        }
        Component.onDestruction: {
            if (target && target[slot] === component)
                target[slot] = null;
        }
    }
}
