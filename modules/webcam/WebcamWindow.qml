pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.services

// NOTE(fork): the webcam mirror's window: a live picture in a small rounded frame in the middle of
// the screen it was opened on. The camera is only active while the frame is shown, so its light
// goes out when it closes. Escape or the cross closes it.
StyledWindow {
    id: root

    required property ShellScreen modelData

    readonly property bool shown: Webcam.open && Webcam.screenName === root.modelData.name
    readonly property bool hasCamera: MediaDevices.defaultVideoInput !== null
    readonly property string statusText: !root.hasCamera ? Tr.tr("No camera found") : camera.errorString

    screen: root.modelData
    name: "webcam"
    visible: root.shown
    implicitWidth: Math.min(560, Math.round(root.modelData.width * 0.45))
    implicitHeight: Math.round(root.implicitWidth * 9 / 16)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors.top: true
    anchors.left: true
    margins.top: Math.max(0, Math.round((root.modelData.height - root.implicitHeight) / 2))
    margins.left: Math.max(0, Math.round((root.modelData.width - root.implicitWidth) / 2))

    // Escape while the surface has the keyboard; the cross below is always there
    Item {
        anchors.fill: parent
        focus: root.shown

        Keys.onEscapePressed: Webcam.close()
    }

    Camera {
        id: camera

        active: root.shown
        cameraDevice: MediaDevices.defaultVideoInput
    }

    CaptureSession {
        id: session

        camera: camera
        videoOutput: video
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: Tokens.rounding.extraLarge
        color: Colours.tPalette.m3surfaceContainer
        border.width: GlobalConfig.border.thickness
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)

        VideoOutput {
            id: video

            anchors.fill: parent
            visible: root.statusText === ""
            fillMode: VideoOutput.PreserveAspectCrop
            transform: Scale {
                xScale: GlobalConfig.plugins.webcam.mirror ? -1 : 1
                origin.x: video.width / 2
                origin.y: video.height / 2
            }
        }

        StyledText {
            anchors.centerIn: parent
            width: parent.width - Tokens.padding.extraLarge * 2
            visible: root.statusText !== ""
            text: root.statusText
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
    }

    StyledRect {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.padding.medium
        implicitWidth: implicitHeight
        implicitHeight: closeIcon.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: Qt.alpha(Colours.palette.m3scrim, 0.55)

        StateLayer {
            onClicked: Webcam.close()
        }

        MaterialIcon {
            id: closeIcon

            anchors.centerIn: parent
            text: "close"
            color: Colours.palette.m3onPrimary
            fontStyle: Tokens.font.icon.small
        }
    }
}
