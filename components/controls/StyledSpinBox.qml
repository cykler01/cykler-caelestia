import QtQuick
import QtQuick.Templates
import Caelestia.Config
import qs.components
import qs.services

DoubleSpinBox {
    id: root

    property int repeatRate: 400
    property int repeatDecay: 50
    property int cLayer: 1
    // The text field's own implicit width, overridable for a narrower caller (the to-do
    // deadline picker's time row, in a sidebar card) rather than every spin box everywhere
    property int fieldWidth: 65

    function increase(): void {
        let newValue = Math.min(to, value + stepSize);
        // Round to avoid floating point precision errors
        const decimals = stepSize < 1 ? Math.max(1, Math.ceil(-Math.log10(stepSize))) : 0;
        newValue = Math.round(newValue * Math.pow(10, decimals)) / Math.pow(10, decimals);
        value = newValue;
        valueModified();
    }

    function decrease(): void {
        let newValue = Math.max(from, value - stepSize);
        // Round to avoid floating point precision errors
        const decimals = stepSize < 1 ? Math.max(1, Math.ceil(-Math.log10(stepSize))) : 0;
        newValue = Math.round(newValue * Math.pow(10, decimals)) / Math.pow(10, decimals);
        value = newValue;
        valueModified();
    }

    editable: true
    decimals: stepSize < 1 ? Math.max(1, Math.ceil(-Math.log10(stepSize))) : 0
    spacing: Tokens.spacing.small

    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: Math.max(up.indicator.implicitHeight, down.indicator.implicitHeight, contentItem.implicitHeight) + topPadding + bottomPadding

    leftPadding: up.indicator.implicitWidth + Tokens.spacing.extraSmall / 2
    rightPadding: down.indicator.implicitWidth + Tokens.spacing.extraSmall / 2

    contentItem: TextFieldBase {
        text: root.textFromValue(root.value, root.locale)

        readOnly: !root.editable
        validator: root.validator
        inputMethodHints: Qt.ImhFormattedNumbersOnly

        leftPadding: Tokens.padding.medium
        rightPadding: Tokens.padding.medium

        implicitWidth: root.fieldWidth
        horizontalAlignment: TextField.AlignHCenter

        background: StyledRect {
            radius: Tokens.rounding.extraSmall
            color: Colours.layer(Colours.palette.m3surfaceContainerHighest, root.cLayer)
        }
    }

    down.indicator: IconButton {
        id: downButton

        topRightRadius: pressed ? Tokens.rounding.small : Tokens.rounding.extraSmall
        bottomRightRadius: pressed ? Tokens.rounding.small : Tokens.rounding.extraSmall

        icon: "remove"
        disabledColour: Qt.alpha(Colours.palette.m3surfaceContainerHighest, 0.4)
        color: disabled ? disabledColour : Colours.layer(Colours.palette.m3surfaceContainerHighest, root.cLayer)
        type: IconButton.Text
        padding: Tokens.padding.extraSmall
        isRound: true
        label.anchors.horizontalCenterOffset: pressed ? 0 : 2
        disabled: !enabled

        Behavior on topRightRadius {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on bottomRightRadius {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on label.anchors.horizontalCenterOffset {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    up.indicator: IconButton {
        id: upButton

        anchors.right: parent.right

        topLeftRadius: pressed ? Tokens.rounding.small : Tokens.rounding.extraSmall
        bottomLeftRadius: pressed ? Tokens.rounding.small : Tokens.rounding.extraSmall

        icon: "add"
        disabledColour: Qt.alpha(Colours.palette.m3surfaceContainerHighest, 0.4)
        color: disabled ? disabledColour : Colours.layer(Colours.palette.m3surfaceContainerHighest, root.cLayer)
        type: IconButton.Text
        padding: Tokens.padding.extraSmall
        isRound: true
        label.anchors.horizontalCenterOffset: pressed ? 0 : -2
        disabled: !enabled

        Behavior on topLeftRadius {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on bottomLeftRadius {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on label.anchors.horizontalCenterOffset {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    // NOTE(fork): the step happens on the press itself, and the timer only repeats it while the
    // button is held. It used to be the timer's own first tick (triggeredOnStart), which runs on the
    // next pass of the event loop: a quick click - a touchpad tap, or the second press of a double
    // click - had let go again by then, so the press stepped nothing
    Connections {
        function onPressedChanged(): void {
            if (!upButton.pressed)
                return;
            root.increase();
            timer.begin();
        }

        target: upButton
    }

    Connections {
        function onPressedChanged(): void {
            if (!downButton.pressed)
                return;
            root.decrease();
            timer.begin();
        }

        target: downButton
    }

    Timer {
        id: timer

        function begin(): void {
            interval = root.repeatRate;
            restart();
        }

        running: false
        repeat: true
        onTriggered: {
            if (upButton.pressed)
                root.increase();
            else if (downButton.pressed)
                root.decrease();
            else
                stop();
            if (interval > root.repeatDecay)
                interval -= root.repeatDecay;
        }
    }
}
