import QtQuick
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    enum ButtonType {
        Filled,
        Tonal,
        Text
    }

    property bool checked
    property alias disabled: stateLayer.disabled
    property bool isToggle
    property bool isRound

    property bool radiusMorph: true
    property alias shapeMorph: stateLayer.shapeMorph
    property bool fillWidth // For ButtonRow
    property real fillWeight: 1 // For ButtonRow: how many shares of the free width a fillWidth button takes

    property font font: Tokens.font.body.small
    property int type: ButtonBase.Filled

    property real padding
    property real horizontalPadding: padding
    property real verticalPadding: padding

    readonly property alias pressed: stateLayer.pressed
    readonly property alias hovered: stateLayer.containsMouse
    readonly property alias stateLayer: stateLayer
    readonly property alias radiusAnim: radiusAnim

    property color activeColour
    property color inactiveColour
    property color activeOnColour
    property color inactiveOnColour
    property color disabledColour: Qt.alpha(Colours.palette.m3onSurface, 0.1)
    property color disabledOnColour: Qt.alpha(Colours.palette.m3onSurface, 0.38)

    property bool internalChecked
    // NOTE(fork): a toggle lights up the instant it is pressed and lets whatever it is bound to catch
    // up, which is right for a switch - the state always follows the press. For a button whose
    // `checked` is not what the press changes (the utilities timer button lights up while a countdown
    // is running, but pressing it opens the panel), that optimistic flip leaves the button showing a
    // state nothing backs, and since `checked` never changes there is nothing to put it right again.
    // Such a button turns this off and simply shows what it is bound to.
    property bool optimistic: true
    property real shapeMorphExpansion: shapeMorph && pressed ? 24 : 0 // Apparently it's always 24px no matter the width of the button
    readonly property color onColour: disabled ? disabledOnColour : internalChecked ? activeOnColour : inactiveOnColour

    property real pressedRadius: Tokens.rounding.small
    property real checkedRadius: Tokens.rounding.medium
    property real defaultRadius: Tokens.rounding.large

    signal clicked

    // NOTE(fork): press and hold, for buttons that opt in. Holding picks the button up: moving the
    // pointer after that reports where it is (in scene coordinates) so whatever lays the buttons out
    // can rearrange them, and letting go reports whether it moved at all - a hold that stays put is
    // the "show me more" gesture. A held press is never also a click. Buttons that don't opt in keep a
    // hold time nothing can reach, so a slow click on them is still a click
    property bool holdable
    readonly property bool holding: stateLayer.holding
    // Where the pointer was (in scene coordinates) when the hold picked the button up
    property point holdScenePos
    signal held
    signal holdMoved(point scenePos)
    signal holdReleased(bool moved)

    onCheckedChanged: internalChecked = checked

    radius: {
        if (radiusMorph && pressed)
            return pressedRadius;
        if (internalChecked)
            return checkedRadius;
        if (isRound)
            return (height || implicitHeight) / 2 * Math.min(1, Tokens.rounding.scale);
        return defaultRadius;
    }
    color: type === ButtonBase.Text ? "transparent" : disabled ? disabledColour : internalChecked ? activeColour : inactiveColour

    // Make size required so we don't forget to set it
    required implicitWidth
    required implicitHeight

    StateLayer {
        id: stateLayer

        color: root.internalChecked ? root.activeOnColour : root.inactiveOnColour
        property bool holding
        property bool holdMovedAway
        property point holdStart

        disabled: root.disabled
        pressAndHoldInterval: root.holdable ? 420 : 2147483647
        // So a held button being dragged isn't taken over by a flickable it sits in
        preventStealing: root.holdable
        onPressAndHold: e => {
            holding = true;
            holdMovedAway = false;
            holdStart = Qt.point(e.x, e.y);
            root.holdScenePos = mapToItem(null, e.x, e.y);
            root.held();
        }
        onPositionChanged: e => {
            if (!holding)
                return;
            if (!holdMovedAway && Math.hypot(e.x - holdStart.x, e.y - holdStart.y) < 8)
                return;
            holdMovedAway = true;
            root.holdMoved(mapToItem(null, e.x, e.y));
        }
        onReleased: {
            if (!holding)
                return;
            holding = false;
            root.holdReleased(holdMovedAway);
        }
        onCanceled: {
            if (holding) {
                holding = false;
                root.holdReleased(holdMovedAway);
            }
        }
        onClicked: {
            if (root.isToggle && root.optimistic)
                root.internalChecked = !root.internalChecked;
            root.clicked();
        }
    }

    Behavior on radius {
        Anim {
            id: radiusAnim

            type: Anim.DefaultEffects
        }
    }

    Behavior on shapeMorphExpansion {
        Anim {
            type: Anim.FastSpatial
        }
    }
}
