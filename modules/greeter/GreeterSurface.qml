pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.Multimedia
import Caelestia.State
import qs.components
import qs.components.controls
import qs.services
import qs.modules.lock.canvas
import qs.modules.lock.layouts

// NOTE(fork): one screen of the login screen. It is the lock screen's canvas (modules/lock/canvas)
// in the signed-in account's layout, over its wallpaper blurred the way the lock blurs it, with a
// bar along the bottom for picking the account, the session and the power actions.
//
// The canvas talks to a "lock" object; on the login screen that is the stand-in below, which hands
// it the greetd conversation (GreeterAuth) in place of the lock's Pam. Elements that only make
// sense inside a session (media, notifications, the session's own buttons) leave themselves out
// when they see it is the greeter (ElementCatalog.sessionOnly)
Item {
    id: root

    required property GreeterAuth auth
    required property GreeterState greeterState
    // Only one screen takes the keyboard, and only it shows the pickers
    property bool primary: true

    // What the canvas and its elements read off the lock surface
    readonly property QtObject lockShim: QtObject {
        readonly property bool greeter: true
        readonly property GreeterAuth pam: root.auth
        property bool dinoPlaying: false
        readonly property bool unlocking: root.auth.launching
        readonly property QtObject lock: QtObject {
            readonly property bool secure: true
            readonly property bool locked: true

            signal unlock
        }

        signal focusPasswordRequested

        function noteActivity(): void {
        }
    }

    Item {
        id: background

        readonly property bool blurred: (Config.lock.blur ?? 1) > 0
        readonly property real layerScale: blurred ? 0.2 : 1
        readonly property string source: (Config.lock.wallpaper ?? "") !== "" ? Config.lock.wallpaper : Wallpapers.current

        anchors.fill: parent

        // Matches the lock's blur (modules/lock/LockSurface.qml), rendered small and scaled back up
        layer.enabled: true
        layer.smooth: true
        layer.format: ShaderEffectSource.RGBA16F
        layer.textureSize: Qt.size(Math.max(1, Math.round(width * layerScale)), Math.max(1, Math.round(height * layerScale)))
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            blurEnabled: blur > 0
            blur: Math.max(0, Math.min(1, Config.lock.blur ?? 1))
            blurMax: 64
            blurMultiplier: 1
        }

        StyledRect {
            anchors.fill: parent
            color: Colours.palette.m3surface
        }

        Visual {
            anchors.fill: parent
            visible: background.source !== ""
            source: background.source
            playing: PersistentState.wallpaperPlaying
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Colours.palette.m3scrim
        opacity: 0.4 * Math.max(0, Math.min(1, Config.lock.blur ?? 1))
    }

    Loader {
        id: canvas

        anchors.fill: parent
        focus: root.primary
        opacity: 0
        scale: 0.94

        sourceComponent: LockCanvas {
            lock: root.lockShim
        }

        Component.onCompleted: inAnim.start()
    }

    ParallelAnimation {
        id: inAnim

        onFinished: root.lockShim.focusPasswordRequested()

        Anim {
            target: canvas
            property: "opacity"
            to: 1
            type: Anim.DefaultEffects
        }
        Anim {
            target: canvas
            property: "scale"
            to: 1
        }
    }

    // Fades the screen out as greetd starts the session, so the hand-over isn't a hard cut
    Anim {
        running: root.auth.launching
        target: root
        property: "opacity"
        to: 0
        type: Anim.StandardLarge
    }

    RowLayout {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large * 2
        spacing: Tokens.spacing.medium
        visible: root.primary

        Picker {
            visible: root.greeterState.users.length > 1
            icon: "person"
            label: {
                const u = root.greeterState.users[root.greeterState.userIndex];
                return u?.realName || u?.name || root.greeterState.user;
            }
            options: root.greeterState.users.map(u => ({
                        value: u.name,
                        text: u.realName || u.name
                    }))
            current: root.greeterState.user
            onPicked: value => root.greeterState.pickUser(value)
            onStep: step => root.greeterState.cycleUser(step)
        }

        Picker {
            visible: root.greeterState.sessions.length > 0
            icon: "desktop_windows"
            label: root.greeterState.session?.name ?? ""
            options: root.greeterState.sessions.map(s => ({
                        value: s.id,
                        text: s.name
                    }))
            current: root.greeterState.session?.id ?? ""
            onPicked: value => root.greeterState.sessionId = value
            onStep: step => root.greeterState.cycleSession(step)
        }

        SessionBar {
            only: ["sleep", "reboot", "shutdown"]
        }
    }

    // A pill naming the current pick, the same height as the power buttons beside it. A click opens
    // the list to pick from, above the pill; the wheel steps through it without opening anything
    component Picker: StyledRect {
        id: picker

        required property string icon
        required property string label
        // [{value, text}], and the value picked now
        property var options: []
        property string current

        signal picked(value: string)
        signal step(step: int)

        Layout.fillHeight: true
        implicitWidth: pickerRow.implicitWidth + Tokens.padding.large * 2
        implicitHeight: pickerRow.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.full
        color: Colours.tPalette.m3surfaceContainer

        StateLayer {
            onClicked: menu.expanded = !menu.expanded
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => picker.step(event.angleDelta.y > 0 ? -1 : 1)
        }

        RowLayout {
            id: pickerRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                text: picker.icon
                color: Colours.palette.m3primary
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: picker.label
                color: Colours.palette.m3onSurface
                font: Tokens.font.body.medium
            }

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                text: menu.expanded ? "expand_more" : "expand_less"
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        Variants {
            id: optionItems

            model: picker.options

            MenuItem {
                required property var modelData

                text: modelData.text
                value: modelData.value
                icon: modelData.value === picker.current ? "check" : ""
            }
        }

        Menu {
            id: menu

            attachTo: picker
            attachSideY: Menu.Top
            thisSideY: Menu.Bottom
            marginY: -Tokens.spacing.small
            items: optionItems.instances
            active: optionItems.instances.find(i => i.value === picker.current) ?? null
            onItemSelected: item => {
                if (item.value !== picker.current)
                    picker.picked(item.value);
            }
        }
    }
}
