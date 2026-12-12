pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Blobs
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.festive

Item {
    id: root

    readonly property NexusState nState: NexusState {
        id: nState

        onClose: root.close()
    }
    property color blobColour: Colours.tPalette.m3surfaceContainerLow

    signal close

    implicitWidth: Math.round(implicitHeight * Tokens.sizes.nexus.ratio)
    implicitHeight: Math.round(nState.screen.height * Tokens.sizes.nexus.heightMult)

    Behavior on blobColour {
        CAnim {}
    }

    TapHandler {
        onTapped: root.focus = true
    }

    BlobGroup {
        id: blobGroup

        smoothing: root.Tokens.rounding.medium
        color: root.blobColour
    }

    BlobInvertedRect {
        anchors.fill: parent
        group: blobGroup
        opacity: root.blobColour.a
        radius: Tokens.rounding.large

        borderLeft: navPane.width + navPane.anchors.margins * 2
        borderRight: Tokens.padding.medium
        borderTop: Tokens.padding.medium
        borderBottom: Tokens.padding.medium
    }

    BlobRect {
        id: windowBtnRect

        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.nState.isWindow ? 0 : Tokens.padding.extraSmall

        group: blobGroup
        opacity: root.blobColour.a
        radius: Tokens.rounding.medium

        implicitWidth: windowBtn.implicitWidth + (root.nState.isWindow ? Tokens.padding.extraSmall : Tokens.padding.small) * 2
        implicitHeight: windowBtn.implicitHeight + (root.nState.isWindow ? Tokens.padding.extraSmall : Tokens.padding.small)
    }

    IconButton {
        id: windowBtn

        anchors.centerIn: windowBtnRect
        icon: nState.isWindow ? "close" : "pip"
        type: IconButton.Text
        label.fill: 0
        inactiveOnColour: hovered ? nState.isWindow ? Colours.palette.m3error : Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
        stateLayer.opacity: 0
        onClicked: {
            if (!nState.isWindow)
                WindowFactory.create();
            root.close();
        }

        label.scale: pressed ? 0.8 : 1
        label.renderType: Text.QtRendering

        Behavior on label.scale {
            Anim {}
        }
    }

    NavPane {
        id: navPane

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large

        nState: nState
        width: Math.min(Tokens.sizes.nexus.maxNavWidth, Math.round(root.width / 3))
    }

    Pages {
        anchors.left: navPane.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.leftMargin: navPane.anchors.margins + anchors.margins
        anchors.margins: Tokens.padding.extraLarge

        nState: nState
    }

    DisplayConfirm {}

    // NOTE(fork): the Christmas lights plugin strings a set of lights round the window's edges,
    // hanging inwards. Over everything, but nothing in it takes a click
    Loader {
        anchors.fill: parent
        active: GlobalConfig.plugins.lights.enabled && GlobalConfig.plugins.lights.settings
        z: 10

        sourceComponent: Item {
            id: frame

            readonly property real inset: 4

            // Top
            LightString {
                x: frame.inset
                y: 0
                width: frame.width - frame.inset * 2
                sag: 7
                bulbSize: 6
                animate: PowerSaving.animations
            }

            // Bottom, hanging upwards
            LightString {
                x: frame.width - frame.inset
                y: frame.height
                width: frame.width - frame.inset * 2
                rotation: 180
                transformOrigin: Item.TopLeft
                sag: 7
                bulbSize: 6
                animate: PowerSaving.animations
            }

            // Left, hanging to the right
            LightString {
                x: 0
                y: frame.height - frame.inset
                width: frame.height - frame.inset * 2
                rotation: -90
                transformOrigin: Item.TopLeft
                sag: 7
                bulbSize: 6
                animate: PowerSaving.animations
            }

            // Right, hanging to the left
            LightString {
                x: frame.width
                y: frame.inset
                width: frame.height - frame.inset * 2
                rotation: 90
                transformOrigin: Item.TopLeft
                sag: 7
                bulbSize: 6
                animate: PowerSaving.animations
            }
        }
    }
}
