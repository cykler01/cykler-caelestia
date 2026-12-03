pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services

// One screen's worth of the force quit picker (see ForceQuit.qml). Finds the window under the
// cursor the same way the screenshot picker does (modules/areapicker/Picker.qml)
MouseArea {
    id: root

    required property LazyLoader loader
    required property ShellScreen screen

    // The window under the cursor, or null over the desktop or another screen
    property HyprlandToplevel target: null
    readonly property var ipc: target?.lastIpcObject ?? null
    readonly property int pid: ipc?.pid ?? -1
    readonly property string appClass: ipc?.class ?? ""
    readonly property string appName: DesktopEntries.heuristicLookup(appClass)?.name || appClass || ipc?.title || Tr.tr("Unknown window")
    readonly property string appIconName: DesktopEntries.heuristicLookup(appClass)?.icon ?? ""

    readonly property real rounding: Hypr.options["decoration:rounding"] ?? 0
    readonly property real borderWidth: 3

    // The outline, animated from one window to the next
    property real tx
    property real ty
    property real tw
    property real th

    readonly property list<var> clients: {
        const mon = Hypr.monitorFor(screen);
        if (!mon)
            return [];

        const special = mon.lastIpcObject?.specialWorkspace;
        const wsId = special?.name ? special.id : mon.activeWorkspace?.id;
        if (wsId === undefined)
            return [];

        // Roughly front to back: pinned, then fullscreen, then floating, then tiled
        return Hypr.toplevelsForWs(wsId).sort((a, b) => {
            const ac = a?.lastIpcObject;
            const bc = b?.lastIpcObject;
            if (!ac || !bc)
                return !ac - !bc;
            return (bc.pinned - ac.pinned) || ((bc.fullscreen !== 0) - (ac.fullscreen !== 0)) || (bc.floating - ac.floating);
        });
    }

    function findTarget(x: real, y: real): void {
        for (const client of clients) {
            const ipc = client?.lastIpcObject;
            if (!ipc?.at || !ipc?.size)
                continue;

            const cx = ipc.at[0] - screen.x;
            const cy = ipc.at[1] - screen.y;
            const [cw, ch] = ipc.size;
            if (x >= cx && y >= cy && x <= cx + cw && y <= cy + ch) {
                // Snap the first outline into place rather than flying in from the corner
                const fresh = !root.target;
                root.target = client;
                outlineAnims.enabled = !fresh;
                root.tx = cx;
                root.ty = cy;
                root.tw = cw;
                root.th = ch;
                outlineAnims.enabled = true;
                return;
            }
        }
        root.target = null;
    }

    function forceQuit(): void {
        const pid = root.pid;
        // Never the shell itself, and never anything that isn't plainly a process of its own
        if (!root.target || pid <= 1 || pid === Quickshell.processId)
            return;

        root.loader.kill(pid, root.appName);
    }

    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: Qt.BlankCursor

    opacity: root.loader.closing ? 0 : 1
    onOpacityChanged: {
        if (root.loader.closing && opacity === 0)
            root.loader.activeAsync = false;
    }

    Component.onCompleted: Hypr.extras.refreshOptions()

    onClientsChanged: {
        if (containsMouse)
            findTarget(mouseX, mouseY);
    }
    onPositionChanged: event => findTarget(event.x, event.y)
    onExited: root.target = null

    onClicked: event => {
        if (event.button === Qt.RightButton)
            root.loader.close();
        else
            root.forceQuit();
    }

    focus: true
    Keys.onEscapePressed: root.loader.close()

    // Where the cursor already is when the picker opens, before it has moved
    Process {
        running: true
        command: ["hyprctl", "cursorpos", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const pos = JSON.parse(text);
                const x = pos.x - root.screen.x;
                const y = pos.y - root.screen.y;
                if (x >= 0 && y >= 0 && x < root.width && y < root.height)
                    root.findTarget(x, y);
            }
        }
    }

    // The window being aimed at: tinted, outlined, and labelled
    Item {
        id: outline

        x: root.tx
        y: root.ty
        width: root.tw
        height: root.th
        opacity: root.target ? 1 : 0

        Behavior on opacity {
            Anim {}
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -root.borderWidth
            radius: root.rounding > 0 ? root.rounding + root.borderWidth : 0
            color: Qt.alpha(Colours.palette.m3error, 0.22)
            border.width: root.borderWidth
            border.color: Colours.palette.m3error
        }

        // The window's name and process, in the middle of it
        StyledRect {
            id: label

            anchors.centerIn: parent
            implicitWidth: labelRow.implicitWidth + Tokens.padding.large * 2
            implicitHeight: labelRow.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.large
            color: Qt.alpha(Colours.palette.m3scrim, 0.75)
            visible: parent.width > implicitWidth && parent.height > implicitHeight

            RowLayout {
                id: labelRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.medium

                IconImage {
                    Layout.alignment: Qt.AlignVCenter
                    implicitSize: 32
                    visible: root.appIconName !== "" && Quickshell.hasThemeIcon(root.appIconName)
                    source: visible ? Quickshell.iconPath(root.appIconName) : ""
                }

                ColumnLayout {
                    spacing: 0

                    StyledText {
                        Layout.maximumWidth: 360
                        text: root.appName
                        color: "white"
                        font: Tokens.font.title.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: Tr.tr("PID %1").arg(root.pid)
                        color: Qt.alpha("white", 0.75)
                        font: Tokens.font.label.small
                    }
                }
            }
        }

        Behavior on x {
            id: outlineAnims

            Anim {}
        }
        Behavior on y {
            enabled: outlineAnims.enabled

            Anim {}
        }
        Behavior on width {
            enabled: outlineAnims.enabled

            Anim {}
        }
        Behavior on height {
            enabled: outlineAnims.enabled

            Anim {}
        }
    }

    // Stands in for the pointer, which is hidden: a red ✕ centred on where it points. Dimmed
    // over the desktop, where a click does nothing
    StyledRect {
        x: root.mouseX - width / 2
        y: root.mouseY - height / 2
        visible: root.containsMouse
        implicitWidth: 30
        implicitHeight: 30
        radius: Tokens.rounding.full
        color: Colours.palette.m3error
        border.width: 2
        border.color: Colours.palette.m3onError
        opacity: root.target ? 1 : 0.6
        scale: root.pressed ? 0.85 : 1

        MaterialIcon {
            anchors.centerIn: parent
            text: "close"
            color: Colours.palette.m3onError
            fontStyle: Tokens.font.icon.small
        }

        Behavior on opacity {
            Anim {}
        }

        Behavior on scale {
            Anim {}
        }
    }

    Behavior on opacity {
        Anim {
            type: Anim.StandardLarge
        }
    }
}
