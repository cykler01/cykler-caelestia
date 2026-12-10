pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.services

// NOTE(fork): the notch's Dynamic Island activities - the short lived things it stands up to show
// that are neither the clock nor what is playing: a lock key turning on or off, an app starting
// or stopping using the microphone or camera, a notification arriving, and (through authActive) the authentication prompt taking its place.
//
// It lives in one service rather than in each screen's notch so every monitor shows the same thing
// at the same instant, and so a notification's popup is claimed exactly once however many notches
// are up (see showNotif).
Singleton {
    id: root

    // Which activity the notch is showing, highest priority first; "" is nothing to show. The
    // notch's own standing content (clock, timer, media) is what it falls back to.
    readonly property string activity: {
        if (root.notifShown)
            return "notif";
        if (root.privacyShown)
            return "privacy";
        if (root.lockShown)
            return "keylock";
        return "";
    }
    readonly property bool hasActivity: root.activity !== ""

    // Whether the authentication prompt is up. It is a panel of its own (it has to hold the
    // keyboard, which the drawers window cannot), so the notch steps aside for it rather than
    // drawing it: see modules/polkit.
    property bool authActive

    // NOTE(fork): the prompt's panel, shared between the two windows that make it up. The prompt
    // has to be a window of its own to hold the keyboard, but a shape drawn there can only ever be
    // a box floating under the edge: it is the drawers window's blobs that join the frame and each
    // other. So the prompt says where its panel is (in screen coordinates, both windows covering
    // the whole screen) and how far open, and the drawers window of that screen draws the shape in
    // with its own and hands back what the prompt needs to sit in it: the inside of the top edge
    // and the shape's deform. authHosted says a drawers window is doing that; without one (a
    // fullscreen app has it out of the way) the prompt draws its own shape, as it used to
    property ShellScreen authScreen
    property real authProg
    property real authX
    property real authY
    property real authWidth
    property real authHeight
    property real authRadius
    property bool authHosted
    property real authInsetTop
    property matrix4x4 authDeform

    // --- Tucked-away side bubbles ---

    // A side bubble (the countdown, the downloads) put away from the bubble itself rather than from
    // the settings: the thing it was showing carries on, and the pill keeps a small mark to say so,
    // which brings the bubble back when it is pressed (see modules/notch/Pill.qml).
    //
    // Deliberately not saved anywhere: it lasts as long as the thing being tucked away does, and
    // the next download or the next timer is a new thing worth seeing. Kept here rather than in
    // each screen's notch so putting one away on one monitor puts it away on all of them.
    property bool timerTucked
    property bool stopwatchTucked
    property bool downloadsTucked
    property bool recordingTucked

    // --- Lock keys ---

    // Which lock key changed and what it changed to
    property string lockKind: "caps"
    property bool lockState
    property bool lockShown

    // Hyprland reports its keyboards a moment after the shell starts, and the notch dropping down
    // to say caps lock is off at login is not news, so the first state to arrive is taken as the
    // state of things rather than as a change
    property bool lockReady

    // --- Microphone and camera ---

    // Which one an app just started or stopped using ("mic" or "camera"), which way, and which
    // app; "" when it could not be told (a camera used through pipewire)
    property string privacyKind: "mic"
    property bool privacyOn
    property string privacyApp
    property bool privacyShown

    // --- Notifications ---

    // A snapshot of what arrived rather than the notification itself: a source rule can mean it is
    // dropped (and destroyed) as soon as its popup goes, which here is the moment the island
    // claims it, and the island has to outlive that
    property string notifSummary
    property string notifBody
    property string notifAppName
    property string notifImage
    property string notifAppIcon
    property int notifUrgency
    property bool notifShown

    // Brings the island down to say a lock key changed. Ignored until the first keyboard state has
    // settled, so startup is not mistaken for a keypress.
    function flashLock(kind: string, state: bool): void {
        if (!root.lockReady || !GlobalConfig.notch.enabled || !GlobalConfig.notch.showKeyLocks)
            return;

        root.lockKind = kind;
        root.lockState = state;
        root.lockShown = true;
        lockTimer.restart();
    }

    // Brings the island down to say an app started or stopped using the microphone or camera
    function flashPrivacy(kind: string, on: bool, app: string): void {
        if (!GlobalConfig.notch.enabled || !GlobalConfig.notch.showPrivacy)
            return;

        root.privacyKind = kind;
        root.privacyOn = on;
        root.privacyApp = app;
        root.privacyShown = true;
        privacyTimer.restart();
    }

    // Whether this app is one the island is for. With no apps named it is for none of them, so
    // notifications stay in the corner until an app is chosen. Matched the way silenced sources are, case-insensitively
    // against any part of the name, so "discord" covers vesktop, equibop and the rest.
    function wantsApp(appName: string): bool {
        const apps = GlobalConfig.notch.notifApps;
        if (!apps || apps.length === 0)
            return false;

        const name = (appName ?? "").toLowerCase();
        if (name === "")
            return false;
        return apps.some(app => app && name.includes(app.toLowerCase()));
    }

    // Shows a notification as it arrives, and - with notifsTakeOver - claims its popup so the
    // corner does not show the same thing twice. The notification is left in the notification
    // centre either way; only its popup is given up.
    //
    // Nothing is claimed while the notch is covered everywhere (a drawer over it, or the session
    // lock): the corner popup is then the only place the notification would be seen at all.
    function showNotif(notif: var): void {
        if (!GlobalConfig.notch.enabled || !GlobalConfig.notch.showNotifs)
            return;
        if (!notif?.popup || ShellState.notchCovered())
            return;
        // Checked before anything is claimed: an app the island is not for has to keep its popup
        if (!root.wantsApp(notif.appName))
            return;

        root.notifSummary = notif.summary;
        root.notifBody = notif.body;
        root.notifAppName = notif.appName;
        root.notifImage = notif.image;
        root.notifAppIcon = notif.appIcon;
        root.notifUrgency = notif.urgency;
        root.notifShown = true;
        notifTimer.restart();

        // A lock key underneath would otherwise come back for whatever is left of its moment once
        // this one is over
        root.lockShown = false;
        lockTimer.stop();
        root.privacyShown = false;
        privacyTimer.stop();

        if (GlobalConfig.notch.notifsTakeOver)
            notif.popup = false;
    }

    // Takes the island back down early, for whoever has a reason to
    function clear(): void {
        root.lockShown = false;
        root.privacyShown = false;
        root.notifShown = false;
        lockTimer.stop();
        privacyTimer.stop();
        notifTimer.stop();
    }

    // Nothing left to tuck away: the next one starts out on show again
    Connections {
        function onActiveChanged(): void {
            if (!CountdownTimer.active)
                root.timerTucked = false;
        }

        target: CountdownTimer
    }

    Connections {
        function onActiveChanged(): void {
            if (!Stopwatch.active)
                root.stopwatchTucked = false;
        }

        target: Stopwatch
    }

    // Downloads reports every change through the one signal, so this is activeChanged rather than
    // a busyChanged that does not exist (see plugin/src/Caelestia/Services/downloads.hpp)
    Connections {
        function onActiveChanged(): void {
            if (!Downloads.busy)
                root.downloadsTucked = false;
        }

        target: Downloads
    }

    Connections {
        function onRunningChanged(): void {
            if (!Recorder.running)
                root.recordingTucked = false;
        }

        target: Recorder
    }

    // A device refresh can leave Hypr without a main keyboard for a moment, which reads as both
    // locks going off and coming back; with no keyboard there is nothing to report either way, so
    // that pair of changes is ignored rather than flashed twice
    Connections {
        function onCapsLockChanged(): void {
            if (Hypr.keyboard)
                root.flashLock("caps", Hypr.capsLock);
        }

        function onNumLockChanged(): void {
            if (Hypr.keyboard)
                root.flashLock("num", Hypr.numLock);
        }

        target: Hypr
    }

    Connections {
        function onMicStarted(app: string): void {
            root.flashPrivacy("mic", true, app);
        }

        function onMicStopped(app: string): void {
            root.flashPrivacy("mic", false, app);
        }

        function onCameraStarted(app: string): void {
            root.flashPrivacy("camera", true, app);
        }

        function onCameraStopped(app: string): void {
            root.flashPrivacy("camera", false, app);
        }

        target: Privacy
    }

    Connections {
        function onNotified(notif: var): void {
            root.showNotif(notif);
        }

        target: Notifs
    }

    Timer {
        id: lockReadyTimer

        interval: 2000
        running: true
        onTriggered: root.lockReady = true
    }

    Timer {
        id: lockTimer

        interval: GlobalConfig.notch.keyLockDuration
        onTriggered: root.lockShown = false
    }

    Timer {
        id: privacyTimer

        interval: GlobalConfig.notch.privacyDuration
        onTriggered: root.privacyShown = false
    }

    Timer {
        id: notifTimer

        interval: GlobalConfig.notch.notifDuration
        onTriggered: root.notifShown = false
    }
}
