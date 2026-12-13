//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded

// NOTE(fork): the greetd login screen, built from the lock screen (see greetd/README.md). It runs
// as its own config beside shell.qml rather than inside the shell:
//
//   qs -p /etc/xdg/quickshell/caelestia/greeter.qml
//
// greetd starts it through greetd/greetd-greeter.sh, inside Hyprland or cage, as the greeter
// user with HOME pointed at a synced copy of the last account's look, so Config, Colours and
// the lock layout read as they would in that account's own session.
//
// With no greetd to talk to (GREETD_SOCK unset) it opens as a window instead, with a pretend
// sign-in behind it, so it can be tried from inside a session: a password of "fail" is turned
// down and anything else "starts" the session and closes

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Greetd
import Caelestia.Config
import qs.services
import qs.modules.greeter

ShellRoot {
    id: root

    readonly property bool preview: !Greetd.available

    // The screen with the password field, the pickers and the power buttons: the one named in
    // /etc/greetd/caelestia/monitor (greetd-greeter.sh passes it on), else whichever Hyprland
    // has focus, so moving the mouse to another screen brings them over, else the first one
    readonly property string pinnedScreen: Quickshell.env("CAELESTIA_GREETER_MONITOR") ?? ""
    readonly property ShellScreen primaryScreen: {
        const screens = Quickshell.screens;
        return screens.find(s => s.name === root.pinnedScreen) ?? screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? screens[0] ?? null;
    }

    settings.watchFiles: false

    // The shell fetches the weather as it starts (shell.qml), and the lock's weather element only
    // ever shows what's been fetched, so without this it stayed hidden here
    Component.onCompleted: Weather.reload()

    FontLoader {
        source: Quickshell.shellPath("assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
    }

    GreeterState {
        id: gState
    }

    GreeterAuth {
        id: gAuth

        user: gState.user
        session: gState.session
        onAccepted: gState.remember()
    }

    // For trying the preview from a script without sending it keystrokes, which land on whatever
    // has focus:  qs -p greeter.qml ipc call greeter submit hunter2
    // Only there in the preview, so nothing can sign in to a real greeter through it
    IpcHandler {
        function submit(password: string): void {
            gAuth.buffer = password;
            gAuth.submit();
        }

        function status(): string {
            return JSON.stringify({
                user: gState.user,
                session: gState.session?.id ?? null,
                users: gState.users.map(u => u.name),
                sessions: gState.sessions.map(s => s.id),
                state: gAuth.state,
                authenticating: gAuth.authenticating,
                launching: gAuth.launching,
                message: gAuth.lockMessage
            });
        }

        function nextSession(): void {
            gState.cycleSession(1);
        }

        target: "greeter"
        enabled: root.preview
    }

    // The real thing: a full-screen layer on every screen, the primary one taking the keyboard
    Variants {
        model: root.preview ? [] : Quickshell.screens

        PanelWindow {
            id: win

            required property ShellScreen modelData
            readonly property bool primary: modelData === root.primaryScreen

            screen: modelData
            color: "black"
            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "caelestia-greeter"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: primary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            contentItem.Config.screen: modelData?.name ?? ""
            contentItem.Tokens.screen: modelData?.name ?? ""

            GreeterSurface {
                anchors.fill: parent
                auth: gAuth
                greeterState: gState
                primary: win.primary
            }
        }
    }

    // The preview: a window on the desktop it was started from
    LazyLoader {
        active: root.preview

        FloatingWindow {
            id: previewWin

            title: "Caelestia greeter (preview)"
            color: "black"
            implicitWidth: 1440
            implicitHeight: 900

            contentItem.Config.screen: previewWin.screen?.name ?? ""
            contentItem.Tokens.screen: previewWin.screen?.name ?? ""

            GreeterSurface {
                anchors.fill: parent
                auth: gAuth
                greeterState: gState
            }
        }
    }
}
