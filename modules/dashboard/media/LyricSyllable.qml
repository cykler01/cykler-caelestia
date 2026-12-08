import QtQuick
import QtQuick.Effects
import qs.components

// NOTE(fork): one sung piece of a lyric line (a word, or a syllable of one), shared by every view
// that sweeps lyrics (LyricLine.qml here, and the desktop card's LyricsSweep.qml) so they all look
// the same. In the manner of Spicy Lyrics:
//
//   - the piece being sung brightens as a whole as it starts, glows in the bright colour and
//     swells slightly, so it reads as lit up rather than half grey
//   - sung pieces rise a little and stay up for the rest of the line, settling when it moves on
Item {
    id: root

    property string text
    property font font
    property color dim
    property color lit
    // Passed on to both copies of the text, for an outlined style (see LyricLine's textStyle)
    property int textStyle: Text.Normal
    property color styleColor: "transparent"
    // A thicker outline than the style's single pixel, in styleColor: the piece drawn again behind
    // itself, nudged round eight directions (0 for none)
    property real outlineWidth: 0
    // How far through this piece the voice is, read by the view from Lyrics.wordProgress. Only
    // needed while the line is sung (`held`) and while it settles afterwards (`settled` > 0)
    property real raw
    // Whether the line this piece belongs to is the one being sung
    property bool held
    // How far a sung piece rises, in pixels
    property real liftBy: Math.max(2, Math.round(label.implicitHeight * 0.14))

    readonly property real progress: root.held ? Math.max(0, Math.min(1, root.raw)) : 0
    readonly property bool singing: root.progress > 0 && root.progress < 1

    property real settled: root.held ? 1 : 0
    readonly property real lift: root.settled * (1 - Math.pow(1 - Math.max(0, Math.min(1, root.raw)), 3))
    // The glow comes on as the piece starts and fades once it is sung, rather than blinking
    property real shine: root.singing ? 1 : 0

    // Eased, for the views that change a line's resting colour as it stops being sung
    Behavior on dim {
        ColorAnimation {
            duration: 350
        }
    }

    Behavior on settled {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on shine {
        Anim {
            type: Anim.FastEffects
        }
    }

    implicitWidth: label.implicitWidth
    implicitHeight: label.implicitHeight

    transform: [
        Scale {
            origin.x: label.implicitWidth / 2
            origin.y: label.implicitHeight
            xScale: 1 + 0.08 * Math.sin(Math.PI * root.progress)
            yScale: xScale
        },
        Translate {
            y: -root.liftBy * root.lift
        }
    ]

    Repeater {
        model: root.outlineWidth > 0 ? [[-1, 0], [1, 0], [0, -1], [0, 1], [-0.71, -0.71], [0.71, -0.71], [-0.71, 0.71], [0.71, 0.71]] : []

        StyledText {
            required property var modelData

            x: Math.round(modelData[0] * root.outlineWidth)
            y: Math.round(modelData[1] * root.outlineWidth)
            text: root.text
            color: root.styleColor
            font: root.font
            style: Text.Outline
            styleColor: root.styleColor
        }
    }

    StyledText {
        id: label

        text: root.text
        color: root.dim
        font: root.font
        style: root.textStyle
        styleColor: root.styleColor
    }

    // The sung piece: a bright copy over the dim one, brightening as a whole over the first part
    // of its time, so the piece being sung reads as lit from the moment it starts rather than as
    // grey with a sliver of colour creeping across it. The glow follows how lit it is, so there is
    // never a haze around a piece that hasn't lit yet
    readonly property real litness: Math.min(1, root.progress / 0.35)

    StyledText {
        text: root.text
        color: root.lit
        font: root.font
        style: root.textStyle
        styleColor: root.styleColor
        opacity: 1 - Math.pow(1 - root.litness, 2)
        visible: root.progress > 0
        layer.enabled: root.shine > 0
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: root.lit
            shadowBlur: 0.5
            shadowOpacity: 0.55 * root.shine * root.litness
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
        }
    }
}
