pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.services
import qs.utils

// NOTE(fork): the preview shown once a screenshot has been captured.
//
// The capture is already on the clipboard by the time this appears, so the preview
// only exists to offer a short window in which the capture can be edited or saved.
// If that window passes without either, the temporary file is cleared and the
// clipboard keeps the image.
StyledWindow {
    id: root

    // How long to wait for a click before discarding the capture.
    readonly property int timeout: 3000
    // The bar owns the left edge, so the preview sits to the right of it.
    readonly property int barWidth: ShellState.componentsFor(root.screen)?.bar?.insetLeft ?? 0
    // Local path of the capture being previewed, empty while the preview is idle.
    property string capturePath
    // Where the save button writes its copy of the capture to.
    property string savePath
    // Fraction of the timeout still left, shown as a draining bar under the capture.
    property real remaining: 1

    function capture(path: string, target: ShellScreen): void {
        // Clear any capture still being previewed before taking over.
        root.dismiss();

        SoundEffects.play("cameraClick");
        root.screen = target;
        root.capturePath = path;
        root.visible = true;
        countdown.restart();
        enterAnim.restart();
    }

    // Put the preview away and clear the capture's temporary file.
    function dismiss(): void {
        countdown.stop();
        root.visible = false;

        if (root.capturePath)
            CUtils.deleteFile(Qt.resolvedUrl(root.capturePath));

        root.capturePath = "";
    }

    // Hand the capture to the editor, which takes over its temporary file.
    function edit(): void {
        const path = root.capturePath;
        if (!path)
            return;

        countdown.stop();
        root.visible = false;
        root.capturePath = "";
        // Parented to a plain object rather than this window, so it outlives the
        // next capture taking the preview over.
        editorComp.createObject(editorParent, {
            capturePath: path,
            screen: root.screen
        });
    }

    // Write a copy of the capture to the desktop, leaving the original for the editor.
    function saveToDesktop(): void {
        if (!root.capturePath || saveProcess.running)
            return;

        // Hold off the timeout so the copy can't be cleared part way through.
        countdown.stop();

        root.savePath = `${Paths.desktop}/Screenshot ${Qt.formatDateTime(new Date(), "yyyy-MM-dd HH.mm.ss")}.png`;
        saveProcess.command = ["sh", "-c", "mkdir -p \"$1\" && cp -- \"$2\" \"$3\"", "sh", Paths.desktop, root.capturePath, root.savePath];
        saveProcess.running = true;
    }

    name: "screenshot-preview"

    visible: false
    // While idle the window must not swallow clicks in the corner it sits in.
    mask: root.visible ? null : empty
    margins.bottom: card.edgeMargin
    margins.left: root.barWidth + card.edgeMargin
    anchors.bottom: true
    anchors.left: true
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // Never take keyboard focus away from whatever the user was doing.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    Region {
        id: empty
    }

    QtObject {
        id: editorParent
    }

    Component {
        id: editorComp

        ScreenshotEditor {}
    }

    // Drains the countdown bar and discards the capture once it runs out. Stopping
    // it (to edit or save) doesn't count as finishing, so only a lapse dismisses.
    NumberAnimation {
        id: countdown

        target: root
        property: "remaining"
        from: 1
        to: 0
        duration: root.timeout
        onFinished: root.dismiss()
    }

    Process {
        id: saveProcess

        // The desktop directory is not guaranteed to exist, and the copy is left
        // behind so the capture can still be sent to the editor afterwards.
        onExited: code => { // qmllint disable signal-handler-parameters
            if (code !== 0) {
                Toaster.toast(Tr.tr("Failed to save screenshot"), Paths.shortenHome(root.savePath), "error", Toast.Error);
                countdown.restart();
                return;
            }

            Toaster.toast(Tr.tr("Screenshot saved"), Paths.shortenHome(root.savePath), "save", Toast.Success);
            root.dismiss();
        }
    }

    // Grows the card out of the corner it sits in rather than popping it into place.
    ParallelAnimation {
        id: enterAnim

        Anim {
            target: card
            property: "opacity"
            from: 0
            to: 1
            type: Anim.DefaultEffects
        }
        Anim {
            target: card
            property: "scale"
            from: 0.92
            to: 1
            type: Anim.SlowEffects
        }
    }

    StyledRect {
        id: card

        // Gap kept from the bar and the screen edges.
        readonly property int edgeMargin: Tokens.padding.large
        // Padding between the card edge and everything inside it.
        readonly property int padding: Tokens.padding.medium
        // Gap between the capture and the footer.
        readonly property int gap: Tokens.spacing.small
        // Captures are usually screen sized, so keep the preview a thumbnail.
        readonly property real maxImageWidth: Math.max(1, Math.round((root.screen?.width ?? 0) / 5) - padding * 2)
        readonly property real maxImageHeight: Math.max(1, Math.round((root.screen?.height ?? 0) / 5) - padding * 2)

        anchors.fill: parent
        transformOrigin: Item.BottomLeft
        opacity: 0
        scale: 0.92

        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.extraLarge
        // A hairline rather than an outline in the theme's primary colour: this is a
        // floating panel like a toast or a menu, not another window on the desktop.
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)

        implicitWidth: Math.max(captureImage.implicitWidth, footer.implicitWidth) + padding * 2
        implicitHeight: captureImage.implicitHeight + footer.implicitHeight + padding * 2 + gap

        Behavior on border.color {
            CAnim {}
        }

        // Lifts the card off whatever is behind it, matching the toasts and menus.
        Elevation {
            z: -1
            anchors.fill: parent
            radius: parent.radius
            opacity: parent.opacity
            level: 3
        }

        ClipRect {
            id: captureImage

            anchors.top: parent.top
            anchors.topMargin: card.padding
            anchors.horizontalCenter: parent.horizontalCenter

            implicitWidth: img.width
            implicitHeight: img.height
            // Clipped to a smaller radius than the card so the two nest properly,
            // and so the capture doesn't keep the square corners it was taken with.
            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerHigh

            Image {
                id: img

                // The image is sized to the capture's own aspect ratio and never blown up
                // past the bounds of the thumbnail, so a small capture previews small.
                readonly property real previewScale: implicitWidth > 0 && implicitHeight > 0 ? Math.min(1, card.maxImageWidth / implicitWidth, card.maxImageHeight / implicitHeight) : 1

                // Bound the decoded size so a full screen capture isn't decoded at full
                // resolution only to be shown as a thumbnail.
                sourceSize: Qt.size(card.maxImageWidth * 2, card.maxImageHeight * 2)
                width: Math.round(implicitWidth * previewScale)
                height: Math.round(implicitHeight * previewScale)
                anchors.centerIn: parent
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                source: root.capturePath ? Qt.resolvedUrl(root.capturePath) : ""
            }

            // Shows how long is left before the capture is discarded.
            StyledRect {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                implicitWidth: parent.width * root.remaining
                implicitHeight: 3
                color: Colours.palette.m3primary
            }

            // Tapping the capture opens it in the editor, the same as the edit button.
            StateLayer {
                onClicked: root.edit()
            }
        }

        RowLayout {
            id: footer

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: card.padding
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Tokens.spacing.small

                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    text: "screenshot_monitor"
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.small
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Screenshot")
                        font: Tokens.font.title.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Click to edit")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }
            }

            // Opens the capture in the editor, leaving the temporary file to it.
            IconButton {
                Layout.alignment: Qt.AlignVCenter
                icon: "edit"
                type: IconButton.Tonal
                isRound: true
                radiusMorph: false
                onClicked: root.edit()
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                icon: "save"
                type: IconButton.Filled
                isRound: true
                radiusMorph: false
                onClicked: root.saveToDesktop()
            }
        }
    }
}
