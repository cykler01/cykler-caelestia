pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// NOTE(fork): what the notch shows for a moment when an app starts or stops using the microphone
// or the camera, laid out like the lock key pill (see LockPill.qml). Who is using what comes from
// services/Privacy.qml.
RowLayout {
    id: root

    readonly property bool camera: NotchIsland.privacyKind === "camera"
    readonly property bool on: NotchIsland.privacyOn
    readonly property string app: NotchIsland.privacyApp

    spacing: Tokens.spacing.medium

    StyledRect {
        Layout.alignment: Qt.AlignVCenter

        implicitWidth: implicitHeight
        implicitHeight: icon.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: root.on ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHighest

        MaterialIcon {
            id: icon

            anchors.centerIn: parent

            text: root.camera ? (root.on ? "videocam" : "videocam_off") : (root.on ? "mic" : "mic_off")
            color: root.on ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.small
        }
    }

    ColumnLayout {
        Layout.alignment: Qt.AlignVCenter

        spacing: 0

        StyledText {
            text: root.camera ? Tr.tr("Camera") : Tr.tr("Microphone")
            color: Colours.palette.m3onSurface
            font: Tokens.font.label.large
        }

        StyledText {
            text: {
                if (root.on)
                    return root.app ? Tr.tr("In use by %1").arg(root.app) : Tr.trCtx("In use", "camera or microphone state");
                return root.app ? Tr.tr("%1 stopped using it").arg(root.app) : Tr.trCtx("No longer in use", "camera or microphone state");
            }
            color: root.on ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
        }
    }
}
