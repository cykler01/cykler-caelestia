pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import M3Shapes
import Caelestia.Config
import qs.components
import qs.services

// NOTE(fork): a password shown the way the lock screen shows one (modules/lock/center/InputField.qml):
// each character turns up as a different Material shape that settles into a dot. The lock screen's
// own is tied to its PAM state, so this takes plain text instead, for the polkit prompt's field to
// lay over its own hidden text (see Content.qml).
ListView {
    id: root

    // What has been typed so far
    property string text
    // The height of a dot; the shapes they come in as are half as big again
    property real dotSize: Tokens.font.body.medium.pointSize

    // A fresh order of shapes for each prompt, as on the lock screen
    readonly property list<int> shapeQueue: {
        const shapes = [MaterialShape.Slanted, MaterialShape.Arch, MaterialShape.Fan, MaterialShape.Arrow, MaterialShape.SemiCircle, MaterialShape.Triangle, MaterialShape.Diamond, MaterialShape.ClamShell, MaterialShape.Pentagon, MaterialShape.Gem, MaterialShape.Sunny, MaterialShape.VerySunny, MaterialShape.Cookie4Sided, MaterialShape.Ghostish, MaterialShape.SoftBurst];
        for (let i = shapes.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [shapes[i], shapes[j]] = [shapes[j], shapes[i]];
        }
        return shapes;
    }

    implicitHeight: root.dotSize * 1.5
    orientation: Qt.Horizontal
    spacing: Tokens.spacing.extraSmall
    interactive: false
    // The newest character stays in sight once there are more than fit
    highlightFollowsCurrentItem: false
    onCountChanged: positionViewAtEnd()

    model: ScriptModel {
        values: root.text.split("")
    }

    delegate: Item {
        id: char

        required property int index

        implicitWidth: root.dotSize
        implicitHeight: root.implicitHeight

        ListView.onRemove: {
            initAnim.stop();
            removeAnim.start();
        }

        // Comes in as its shape, a little wide, then settles into a dot
        SequentialAnimation {
            id: initAnim

            running: true

            ParallelAnimation {
                Anim {
                    target: char
                    property: "opacity"
                    from: 0
                    to: 1
                    type: Anim.DefaultEffects
                }
                Anim {
                    target: char
                    property: "scale"
                    from: 0
                    to: 1
                    type: Anim.FastSpatial
                }
                Anim {
                    target: char
                    property: "implicitWidth"
                    from: root.dotSize
                    to: root.dotSize * 1.3
                    type: Anim.DefaultEffects
                }
            }
            PauseAnimation {
                duration: 180 * Tokens.anim.durations.scale
            }
            PropertyAction {
                target: charShape
                property: "shape"
                value: MaterialShape.Circle
            }
            ParallelAnimation {
                Anim {
                    target: charShape
                    property: "scale"
                    to: 2 / 3
                    type: Anim.FastSpatial
                }
                Anim {
                    target: char
                    property: "implicitWidth"
                    to: root.dotSize
                    type: Anim.DefaultEffects
                }
            }
        }

        SequentialAnimation {
            id: removeAnim

            PropertyAction {
                target: char
                property: "ListView.delayRemove"
                value: true
            }
            ParallelAnimation {
                Anim {
                    type: Anim.DefaultEffects
                    target: char
                    property: "opacity"
                    to: 0
                }
                Anim {
                    target: char
                    property: "scale"
                    to: 0.5
                }
            }
            PropertyAction {
                target: char
                property: "ListView.delayRemove"
                value: false
            }
        }

        MaterialShape {
            id: charShape

            anchors.centerIn: parent
            implicitSize: root.dotSize * 1.5
            shape: root.shapeQueue[char.index % root.shapeQueue.length] ?? MaterialShape.Circle
            color: Colours.palette.m3onSurface

            Behavior on color {
                CAnim {}
            }
        }
    }
}
