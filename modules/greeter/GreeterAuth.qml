pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Greetd
import qs.modules.lock

// NOTE(fork): the login screen's stand-in for the lock's Pam (modules/lock/Pam.qml). The lock's
// password field and messages read the same names off either, so the greeter reuses them as they
// are: a buffer typed into through handleKey, a state out of Pam's enum, and the passwd, fprint
// and face sub-objects. greetd runs PAM itself, so there is one conversation (passwd) and neither
// fingerprint nor face auth: those two stay switched off.
//
// With no greetd to talk to (the preview, see greeter.qml) it stands in for that too: a password
// of "fail", or none at all, is turned down, and anything else "starts" the session by saying so
// and closing
Scope {
    id: root

    // The account signing in, and the session it will start: {name, command, env}
    required property string user
    required property var session

    readonly property bool preview: !Greetd.available

    property string lockMessage
    property string passwordErrorMessage: ""
    property int state: Pam.None
    property string buffer

    // Between Enter and greetd's answer
    property bool authenticating: false
    // greetd asked for something more after the password (a one-time code, say), which the next
    // Enter answers rather than starting over
    property bool awaitingResponse: false
    // Held only until greetd asks for it, so the field can be cleared at once
    property var pendingPassword: null
    // greetd has the session and is starting it, or the preview is pretending to
    readonly property bool launching: Greetd.state === GreetdState.Launching || Greetd.state === GreetdState.Launched || previewLaunch.running

    readonly property QtObject passwd: QtObject {
        readonly property bool active: root.authenticating

        function start(): void {
            root.submit();
        }

        function abort(): void {
            root.cancel();
        }
    }

    readonly property Unavailable fprint: Unavailable {}
    readonly property Unavailable face: Unavailable {}

    signal flashMsg
    // The password was accepted, just before the session is handed to greetd
    signal accepted

    function handleKey(event: KeyEvent): void {
        if (root.authenticating || root.launching)
            return;

        if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
            root.submit();
        } else if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_U) && (event.modifiers & Qt.ControlModifier)) {
            root.buffer = "";
        } else if (event.key === Qt.Key_Backspace) {
            root.buffer = root.buffer.slice(0, -1);
        } else if (event.key === Qt.Key_Escape && root.awaitingResponse) {
            root.cancel();
        } else if (/^[^\x00-\x1F\x7F-\x9F]+$/.test(event.text)) {
            root.buffer += event.text;
        }
    }

    function submit(): void {
        if (root.authenticating || root.launching || !root.user)
            return;

        root.lockMessage = "";
        root.passwordErrorMessage = "";

        const response = root.buffer;
        root.buffer = "";

        if (root.awaitingResponse) {
            root.awaitingResponse = false;
            root.authenticating = true;
            Greetd.respond(response);
            return;
        }

        if (root.preview) {
            root.authenticating = true;
            previewCheck.response = response;
            previewCheck.restart();
            return;
        }

        // Anything left over is cleared before this attempt counts as under way, so the state
        // watcher below doesn't take the clearing for this attempt failing
        if (Greetd.state !== GreetdState.Inactive)
            Greetd.cancelSession();
        root.authenticating = true;
        root.pendingPassword = response;
        Greetd.createSession(root.user);
    }

    function cancel(): void {
        root.authenticating = false;
        root.awaitingResponse = false;
        root.pendingPassword = null;
        root.lockMessage = "";
        if (!root.preview && Greetd.state === GreetdState.Authenticating)
            Greetd.cancelSession();
    }

    function fail(newState: int, error: string): void {
        root.authenticating = false;
        root.awaitingResponse = false;
        root.pendingPassword = null;
        root.state = newState;
        root.passwordErrorMessage = error;
        root.flashMsg();
        stateReset.restart();
    }

    function launch(): void {
        root.accepted();

        if (root.preview) {
            root.lockMessage = `Preview: would start ${root.session?.name ?? "?"} as ${root.user}\n${(root.session?.command ?? []).join(" ")}`;
            root.flashMsg();
            previewLaunch.restart();
            return;
        }

        Greetd.launch(root.session.command, root.session.env ?? [], true);
    }

    Connections {
        function onAuthMessage(message: string, error: bool, responseRequired: bool, echoResponse: bool): void {
            if (responseRequired) {
                if (root.pendingPassword !== null) {
                    const pw = root.pendingPassword;
                    root.pendingPassword = null;
                    Greetd.respond(pw);
                    return;
                }

                // A second prompt: shown under the field, and answered by the next Enter
                root.authenticating = false;
                root.awaitingResponse = true;
                root.lockMessage = message;
                root.flashMsg();
                return;
            }

            // Notices that want no answer, e.g. pam_faillock's lockout. Localised, so not matched on
            if (message)
                root.lockMessage = root.lockMessage ? `${root.lockMessage}\n${message}` : message;
        }

        function onAuthFailure(message: string): void {
            root.fail(Pam.Failed, "");
        }

        function onReadyToLaunch(): void {
            root.launch();
        }

        function onError(error: string): void {
            root.fail(Pam.Error, error);
        }

        // Quickshell drops the session without a word when greetd says something it didn't
        // expect, which would leave the field spinning for good. Nothing it does on purpose
        // ends a sign-in that way: a refusal or an error has already arrived through the
        // handlers above by the time it goes inactive
        function onStateChanged(): void {
            if (Greetd.state === GreetdState.Inactive && (root.authenticating || root.awaitingResponse) && !root.preview)
                root.fail(Pam.Error, "");
        }

        target: Greetd
    }

    Timer {
        id: stateReset

        interval: 4000
        onTriggered: {
            if (root.state !== Pam.MaxTries)
                root.state = Pam.None;
        }
    }

    Timer {
        id: previewCheck

        property string response

        interval: 700
        onTriggered: {
            if (response === "" || response === "fail")
                root.fail(Pam.Failed, "");
            else
                root.launch();
        }
    }

    Timer {
        id: previewLaunch

        interval: 2500
        onTriggered: Qt.quit()
    }

    // The fingerprint and face sub-objects: present, so the shared UI can read them, and never on
    component Unavailable: QtObject {
        readonly property bool available: false
        readonly property bool active: false
        readonly property bool canAttempt: false
        readonly property int state: Pam.None
        readonly property int tries: 0
        readonly property int maxTries: 0
        readonly property string message: ""
        readonly property string errorMessage: ""

        function start(): void {
        }

        function abort(): void {
        }
    }
}
