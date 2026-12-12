pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Services
import qs.components.misc
import qs.services

Scope {
    id: root

    // Hyprland can remove a monitor before Qt drops its screen, and its temporary FALLBACK
    // output can disappear as soon as a real monitor returns. Capturing either of those makes
    // Hyprland drop the client on the next resume, so only screens both sides still agree on are
    // safe to capture
    readonly property list<ShellScreen> captureScreens: {
        const monitors = Hypr.monitors.values;
        return Quickshell.screens.filter(screen => {
            const name = screen.name;
            const lock = GlobalConfig.forScreen(name).lock;
            return name && name !== "FALLBACK" && monitors.some(monitor => monitor.name === name) && !lock.useWallpaper && (lock.wallpaper ?? "") === "";
        });
    }

    Component.onCompleted: Hypr.extras.batchRequest(["j/getoption misc:allow_session_lock_restore", "j/locked"], (allowRestore, locked) => {
        if (allowRestore.bool && locked.locked)
            SessionManager.lockRequested();
    })

    WlSessionLock {
        id: lock

        signal unlock

        onLockedChanged: SoundEffects.play(locked ? "screenLock" : "screenUnlock")
        onSecureChanged: SessionManager.locked = secure

        LockSurface {
            lock: lock
            pam: pam
            captureScreen: root.captureScreens.includes(screen) ? screen : null
        }
    }

    Recovery {
        lock: lock
    }

    // NOTE(fork): published so anything outside the lock can tell the session is locked, e.g. the
    // notch's island, which must not claim a notification's popup while nothing of the notch shows
    Binding {
        target: ShellState
        property: "sessionLocked"
        value: lock.locked
    }

    Connections {
        function onLockRequested(): void {
            lock.locked = true;
        }

        target: ShellState
    }

    Pam {
        id: pam

        lock: lock
    }

    Connections {
        function onLockRequested(): void {
            lock.locked = true;
            Qt.callLater(() => SessionManager.locked = lock.locked);
        }

        function onUnlockRequested(): void {
            if (lock.locked)
                lock.unlock();
        }

        target: SessionManager
    }

    Loader {
        property bool primed: false

        asynchronous: true
        active: !primed && !lock.locked && root.captureScreens.length > 0
        onLoaded: primed = true

        // Force a load of a screencopy so the one in the lock works
        // My guess is the ICC backend loads async on first request, which if the lock is
        // the first request it fails to capture (because it's async and the compositor
        // refuses capture when locked)
        sourceComponent: ScreencopyView {
            captureSource: root.captureScreens[0] ?? null
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "lock"
        description: "Lock the current session"
        onPressed: SessionManager.lockRequested()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "unlock"
        description: "Unlock the current session"
        onPressed: SessionManager.unlockRequested()
    }

    IpcHandler {
        function lock(): void {
            SessionManager.lockRequested();
        }

        function unlock(): void {
            SessionManager.unlockRequested();
        }

        function isLocked(): bool {
            return SessionManager.locked;
        }

        target: "lock"
    }
}
