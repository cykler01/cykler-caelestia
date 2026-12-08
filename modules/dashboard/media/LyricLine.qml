pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.effects
import qs.services

// One line of the lyrics: its words, swept as they are sung, or the line whole when the source
// only knew where it started.
//
// The sweep is the whole reason the word timings are fetched. A line lighting up all at once tells
// you which line is being sung; a line whose words light one by one tells you where in it you are,
// which is the difference between following along and reading ahead. Two copies of each word are
// drawn, one dim and one bright, with the bright one clipped to how far through the word the voice
// has got.
//
// A line with no words lights whole. Sources that timed only the line are not swept, with one
// exception: Spicy Lyrics' line-timed songs, whose words the lyrics service spreads over the line
// by length (see parseSpicy in plugin/src/Caelestia/Services/lyrics.cpp), as their own player does.
Item {
    id: root

    // One entry of Lyrics.lines.
    property var line
    // Where this line sits in Lyrics.lines, and where playback is: both are needed to place the
    // sweep, since the timings are the words' own.
    property int lineIndex: -1
    property real time: 0
    // Whether this is the line being sung. Nothing sweeps on the lines around it.
    property bool current: false
    // Centred rather than left-aligned, for the places that centre their lines.
    property bool center: false
    property color dim: Colours.palette.m3outline
    property color lit: Colours.palette.m3primary
    // A soft halo around the line while it is being sung; 0 for the lines that are only context.
    property real glow: 0
    // An outline round the text, for lyrics drawn straight on the wallpaper (DesktopLyrics.qml)
    property int textStyle: Text.Normal
    property color outlineColor: "transparent"
    property real outlineWidth: 0
    // NOTE(fork): how strongly the lines that aren't being sung show, so the one that is stands out
    property real restOpacity: 0.55

    readonly property var words: root.line?.words ?? []
    readonly property string plain: root.line?.text ?? ""
    // The words as runs of syllable indices: a run ends at a syllable not joined to the next
    readonly property var groups: {
        const out = [];
        let run = [];
        root.words.forEach((w, i) => {
            run.push(i);
            if (!w.joinNext) {
                out.push(run);
                run = [];
            }
        });
        if (run.length)
            out.push(run);
        return out;
    }

    implicitHeight: flow.implicitHeight

    // NOTE(fork): the halo that used to sit round the whole line is gone: it blurred the words not
    // sung yet into a grey haze. The word being sung glows on its own now (LyricSyllable.qml), and
    // a line with no word timings, which has no word to glow, keeps it
    layer.enabled: root.glow > 0 && root.words.length === 0
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: root.lit
        shadowBlur: 0.6
        shadowOpacity: 0.5 * root.glow
        blur: 0
    }

    // Hidden, and outside the flow so it is never laid out: it is here to hand the words the font
    // the rest of the shell's body text uses.
    Text {
        id: probe

        visible: false
        text: "Ag"
        font: Tokens.font.body.medium
        renderType: Text.NativeRendering
    }

    // The width of a word space in that font. Measured rather than padded to a share of the type
    // size, because Qt leaves a trailing space out of a Text's implicitWidth: a word whose text
    // ended in a space was laid out without one, which runs every word into the next.
    TextMetrics {
        id: space

        font: probe.font
        text: " "
    }

    // The line as one run of text, unwrapped. Used to centre the swept row: the words and the
    // spaces between them are the same shapes, so this is the row's width before it has to wrap,
    // and once it is wider than the line there is nothing left to shift.
    Text {
        id: ruler

        visible: false
        text: root.plain
        font: Tokens.font.body.medium
        renderType: Text.NativeRendering
    }

    // A thicker outline than Text.Outline's single pixel: the line drawn again in the outline
    // colour, nudged round eight directions behind it. Only for a line with no word timings, laid
    // out as one block of text like these copies; swept words carry their own (LyricSyllable.qml),
    // since copies of the whole line can't line up with words placed one by one
    Repeater {
        model: root.outlineWidth > 0 && root.words.length === 0 ? [
            { dx: -1, dy: 0 }, { dx: 1, dy: 0 }, { dx: 0, dy: -1 }, { dx: 0, dy: 1 },
            { dx: -0.71, dy: -0.71 }, { dx: 0.71, dy: -0.71 }, { dx: -0.71, dy: 0.71 }, { dx: 0.71, dy: 0.71 }
        ] : []

        StyledText {
            required property var modelData

            x: flow.x + Math.round(modelData.dx * root.outlineWidth)
            y: flow.y + Math.round(modelData.dy * root.outlineWidth)
            width: flow.width
            horizontalAlignment: root.center ? Text.AlignHCenter : Text.AlignLeft
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            text: root.plain.length > 0 ? root.plain : ". . ."
            color: root.outlineColor
            font: Tokens.font.body.medium
            style: Text.Outline
            styleColor: root.outlineColor
        }
    }

    Flow {
        id: flow

        opacity: root.current ? 1 : root.restOpacity

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        width: root.width
        x: root.center && root.words.length > 0 ? Math.max(0, Math.round((root.width - ruler.implicitWidth) / 2)) : 0
        spacing: 0

        // NOTE(fork): one entry per whole word, holding the indices of its syllables, so the
        // pieces of a word always wrap together ("si" and "lence" never land on separate lines)
        Repeater {
            model: root.groups

            Row {
                id: group

                required property var modelData

                Repeater {
                    model: group.modelData

                    LyricSyllable {
                        id: syllable

                        required property int modelData

                        text: root.words[syllable.modelData]?.text ?? ""
                        font: Tokens.font.body.medium
                        dim: root.dim
                        lit: root.lit
                        textStyle: root.textStyle
                        styleColor: root.outlineColor
                        outlineWidth: root.outlineWidth
                        held: root.current
                        raw: root.current || syllable.settled > 0 ? Lyrics.wordProgress(root.lineIndex, syllable.modelData, root.time) : 0
                    }
                }

                // The space after the word
                Item {
                    width: space.advanceWidth
                    height: 1
                }
            }
        }

        // The line with nothing to sweep with: lit or not, never part-lit.
        StyledText {
            visible: root.words.length === 0
            width: flow.width
            horizontalAlignment: root.center ? Text.AlignHCenter : Text.AlignLeft
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            text: root.plain.length > 0 ? root.plain : ". . ."
            color: root.current ? root.lit : root.dim
            font: Tokens.font.body.medium
            style: root.textStyle
            styleColor: root.outlineColor
        }
    }
}
