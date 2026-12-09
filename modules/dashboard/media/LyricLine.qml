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
// A line with no words lights whole: sources that timed only the line are never swept.
//
// NOTE(fork): a line keeps sweeping for as long as its words are being sung, not only while it is
// the current line, so two lines sung over each other (the next line coming in before the last
// has finished) both sweep at once. Background vocals, when the source has them, sweep in smaller
// type under the lead.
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
    readonly property var background: root.line?.background ?? []
    readonly property string plain: root.line?.text ?? ""
    // Whether the voice is somewhere inside the lead's words, or the backing's
    readonly property bool leadSinging: root.words.length > 0 && Lyrics.wordProgress(root.lineIndex, 0, root.time) > 0 && Lyrics.wordProgress(root.lineIndex, root.words.length - 1, root.time) < 1
    readonly property bool backingSinging: root.background.length > 0 && Lyrics.backgroundProgress(root.lineIndex, 0, root.time) > 0 && Lyrics.backgroundProgress(root.lineIndex, root.background.length - 1, root.time) < 1
    // Lit and sweeping: the current line, and any other still being sung over it
    readonly property bool active: root.current || root.leadSinging || root.backingSinging
    // NOTE(fork): a pause between lines, drawn as three dots rather than words
    readonly property bool interlude: root.line?.interlude ?? false
    // NOTE(fork): drawn away from its place and eased back, for the staggered scroll (LyricGlide.qml)
    property real glideY: 0

    function glide(delta: real, delay: int): void {
        // NOTE(fork): a line still on its way from the last change carries straight on rather than
        // stopping to wait its turn again, which froze it for a beat and then sprang it: a hitch
        // in the scroll whenever lines came quickly
        const moving = glideAnim.running && Math.abs(root.glideY) > 0.5;
        glideAnim.stop();
        root.glideY += delta;
        glidePause.duration = moving ? 0 : delay;
        glideAnim.start();
    }

    implicitHeight: stack.implicitHeight

    transform: Translate {
        y: root.glideY
    }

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

    SequentialAnimation {
        id: glideAnim

        PauseAnimation {
            id: glidePause
        }

        Anim {
            target: root
            property: "glideY"
            to: 0
            type: Anim.Emphasized
        }
    }

    // A thicker outline than Text.Outline's single pixel: the line drawn again in the outline
    // colour, nudged round eight directions behind it. Only for a line with no word timings, laid
    // out as one block of text like these copies; swept words carry their own (LyricSyllable.qml),
    // since copies of the whole line can't line up with words placed one by one
    Repeater {
        model: root.outlineWidth > 0 && root.words.length === 0 && !root.interlude ? [
            { dx: -1, dy: 0 }, { dx: 1, dy: 0 }, { dx: 0, dy: -1 }, { dx: 0, dy: 1 },
            { dx: -0.71, dy: -0.71 }, { dx: 0.71, dy: -0.71 }, { dx: -0.71, dy: 0.71 }, { dx: 0.71, dy: 0.71 }
        ] : []

        StyledText {
            required property var modelData

            x: Math.round(modelData.dx * root.outlineWidth)
            y: Math.round(modelData.dy * root.outlineWidth)
            width: root.width
            horizontalAlignment: root.center ? Text.AlignHCenter : Text.AlignLeft
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            text: root.plain.length > 0 ? root.plain : ". . ."
            color: root.outlineColor
            font: Tokens.font.body.medium
            style: Text.Outline
            styleColor: root.outlineColor
        }
    }

    Column {
        id: stack

        width: root.width
        opacity: root.active ? 1 : root.restOpacity

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Words {
            visible: root.words.length > 0
            list: root.words
            backing: false
        }

        // NOTE(fork): a pause, the way Spicy Lyrics draws one: three dots that light one after
        // another as it runs, breathing while they wait, and shrinking away as the next line comes
        Item {
            id: pause

            readonly property real progress: root.interlude && root.current ? Lyrics.interludeProgress(root.lineIndex, root.time) : 0
            readonly property real dot: Math.max(7, Math.round(pauseProbe.implicitHeight * 0.42))
            // Gone over the last part of the pause, so the dots have left before the line starts
            readonly property real leaving: pause.progress > 0.88 ? Math.min(1, (pause.progress - 0.88) / 0.1) : 0
            property real breath: 1

            visible: root.interlude
            width: root.width
            height: pauseProbe.implicitHeight

            StyledText {
                id: pauseProbe

                visible: false
                text: "Ag"
                font: Tokens.font.body.medium
            }

            SequentialAnimation on breath {
                running: pause.visible && root.current && PowerSaving.animations
                loops: Animation.Infinite
                alwaysRunToEnd: true

                NumberAnimation {
                    to: 1.12
                    duration: 1100
                    easing.type: Easing.InOutSine
                }
                NumberAnimation {
                    to: 1
                    duration: 1100
                    easing.type: Easing.InOutSine
                }
            }

            Row {
                id: dots

                anchors.verticalCenter: parent.verticalCenter
                x: root.center ? (pause.width - width) / 2 : pause.dot * 0.2
                spacing: Math.round(pause.dot * 0.7)
                scale: pause.breath * (1 - pause.leaving)
                opacity: 1 - pause.leaving

                Repeater {
                    model: 3

                    Rectangle {
                        id: dotItem

                        required property int index
                        // How lit this dot is: each takes a third of the pause
                        readonly property real fill: Math.max(0, Math.min(1, pause.progress * 3 - dotItem.index))
                        // Eased, since the clock only moves twice a second on a line-timed song
                        property real shown: dotItem.fill

                        width: pause.dot
                        height: pause.dot
                        radius: pause.dot / 2
                        color: root.lit
                        opacity: 0.3 + 0.7 * dotItem.shown
                        scale: 0.8 + 0.2 * dotItem.shown

                        Behavior on shown {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }
                    }
                }
            }
        }

        // The line with nothing to sweep with: lit or not, never part-lit.
        StyledText {
            visible: root.words.length === 0 && !root.interlude
            width: root.width
            horizontalAlignment: root.center ? Text.AlignHCenter : Text.AlignLeft
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            text: root.plain.length > 0 ? root.plain : ". . ."
            color: root.current ? root.lit : root.dim
            font: Tokens.font.body.medium
            style: root.textStyle
            styleColor: root.outlineColor
        }

        // NOTE(fork): background vocals, smaller and a little softer, under the lead
        Words {
            visible: root.background.length > 0
            opacity: 0.8
            list: root.background
            backing: true
            wordFont: Tokens.font.body.small
        }
    }

    // A run of sung pieces, wrapped as words: the lead, or the backing under it
    component Words: Flow {
        id: run

        required property var list
        required property bool backing
        property font wordFont: Tokens.font.body.medium

        // The words as runs of syllable indices: a run ends at a syllable not joined to the next
        readonly property var groups: {
            const out = [];
            let cur = [];
            run.list.forEach((w, i) => {
                cur.push(i);
                if (!w.joinNext) {
                    out.push(cur);
                    cur = [];
                }
            });
            if (cur.length)
                out.push(cur);
            return out;
        }

        readonly property string spelled: run.list.map(w => w.text + (w.joinNext ? "" : " ")).join("").trim()

        // The width of a word space in this font. Measured rather than padded to a share of the
        // type size, because Qt leaves a trailing space out of a Text's implicitWidth
        readonly property TextMetrics space: TextMetrics {
            font: run.wordFont
            text: " "
        }

        // The run unwrapped, to centre it: once it is wider than the line there is nothing to shift
        readonly property TextMetrics ruler: TextMetrics {
            font: run.wordFont
            text: run.spelled
        }

        width: root.width
        leftPadding: root.center ? Math.max(0, Math.round((root.width - run.ruler.advanceWidth) / 2)) : 0
        spacing: 0

        // NOTE(fork): one entry per whole word, holding the indices of its syllables, so the
        // pieces of a word always wrap together ("si" and "lence" never land on separate lines)
        Repeater {
            model: run.groups

            Row {
                id: group

                required property var modelData

                Repeater {
                    model: group.modelData

                    LyricSyllable {
                        id: syllable

                        required property int modelData

                        text: run.list[syllable.modelData]?.text ?? ""
                        font: run.wordFont
                        dim: root.dim
                        lit: root.lit
                        textStyle: root.textStyle
                        styleColor: root.outlineColor
                        outlineWidth: root.outlineWidth
                        // root goes before its words do when a line is torn down
                        held: root?.active ?? false
                        raw: !root ? 0 : root.active || syllable.settled > 0 ? (run.backing ? Lyrics.backgroundProgress(root.lineIndex, syllable.modelData, root.time) : Lyrics.wordProgress(root.lineIndex, syllable.modelData, root.time)) : 0
                    }
                }

                // The space after the word
                Item {
                    width: run.space.advanceWidth
                    height: 1
                }
            }
        }
    }
}
