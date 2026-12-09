pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

// NOTE(fork): the website's build (services/Builds.qml), drawn inside a Bubble: a ring filling
// against how long a build usually takes while one runs, then a tick or a cross once it is done.
// Opened out it says which commit is building, the step it is on and how long it has been going.
Item {
    id: root

    property real expandProg
    property bool mirrored

    readonly property real detailWidth: detail.implicitWidth

    readonly property var run: Builds.latest
    readonly property bool running: Builds.running
    readonly property bool failed: Builds.failed(root.run)
    readonly property bool known: Builds.progress >= 0
    readonly property color accent: root.failed ? Colours.palette.m3error : Colours.palette.m3primary

    readonly property int nameWidth: 220
    readonly property real textProg: Math.max(0, Math.min(1, (root.expandProg - 0.4) / 0.6))

    readonly property string status: {
        const parts = [Builds.statusLabel(root.run)];
        if (root.running && Builds.currentStep)
            parts.push(Builds.currentStep);
        const took = Builds.durationLabel(root.run);
        if (took)
            parts.push(took);
        // TRANSLATORS: separates the parts of a build's status, e.g. "Building · Deploy · 2 min"
        return parts.join(Tr.trCtx(" · ", "separates status fields"));
    }

    signal dismissed
    signal activated

    Item {
        id: circle

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: root.mirrored ? undefined : parent.left
        anchors.right: root.mirrored ? parent.right : undefined

        implicitWidth: height

        CircularProgress {
            id: ring

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            visible: root.running
            strokeWidth: Math.max(3, Math.round(width / 12))
            value: root.known ? Builds.progress : 0.25
            fgColour: Colours.palette.m3primary
            bgColour: Qt.alpha(Colours.palette.m3outlineVariant, 0.6)

            RotationAnimator on rotation {
                running: root.running && !root.known && PowerSaving.animations
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 1400
            }

            Binding {
                target: ring
                property: "rotation"
                value: 0
                when: root.known || !PowerSaving.animations
            }
        }

        MaterialIcon {
            anchors.centerIn: parent

            text: root.running ? "rocket_launch" : Builds.statusIcon(root.run)
            color: root.accent
            fill: root.running ? 0 : 1
            fontStyle: Tokens.font.icon.small
        }

        TapHandler {
            onTapped: root.activated()
        }
    }

    Item {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: root.mirrored ? parent.left : circle.right
        anchors.right: root.mirrored ? circle.left : parent.right

        visible: root.expandProg > 0.001
        clip: true

        RowLayout {
            id: detail

            LayoutMirroring.enabled: root.mirrored
            LayoutMirroring.childrenInherit: true

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: root.mirrored ? undefined : parent.left
            anchors.right: root.mirrored ? parent.right : undefined
            anchors.leftMargin: root.mirrored ? 0 : Tokens.spacing.small
            anchors.rightMargin: root.mirrored ? Tokens.spacing.small : 0

            opacity: root.textProg
            spacing: Tokens.spacing.small

            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                StyledText {
                    Layout.maximumWidth: root.nameWidth
                    text: root.run?.title || Builds.repo
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.label.large
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.maximumWidth: root.nameWidth
                    text: root.status
                    color: root.failed ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter

                icon: "open_in_new"
                type: IconButton.Text
                padding: Tokens.padding.extraSmall / 2
                font: Tokens.font.icon.small
                onClicked: root.activated()
            }

            IconButton {
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Tokens.spacing.extraSmall

                icon: "close"
                type: IconButton.Text
                padding: Tokens.padding.extraSmall / 2
                font: Tokens.font.icon.small
                onClicked: root.dismissed()
            }
        }
    }
}
