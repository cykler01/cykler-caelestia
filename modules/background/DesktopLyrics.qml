pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.modules.dashboard.media

Item {
    id: root

    required property ShellScreen screen
    required property real reveal
    readonly property bool local: Music.playing || (Players.active?.isPlaying !== true && Music.recentlyPlaying && (!Players.recentPlayer || Music.lastPlayedAt >= Players.rememberedAt))

    readonly property MediaSource source: MediaSource {
        local: root.local
        mpris: root.local ? null : Players.recentPlayer
    }

    readonly property var trackBinding: {
        if (root.source.available)
            Lyrics.setTrack(root.source.artist, root.source.title, root.source.album, root.source.length, root.source.spotifyId);
        else
            Lyrics.clearTrack();
        return 0;
    }

    readonly property LyricsClock clock: LyricsClock {
        source: root.source
        wordTimed: Lyrics.wordTimed
    }

    readonly property bool autoHide: Config.background.desktopLyrics.autoHide ?? true
    readonly property string backdropMode: Config.background.desktopLyrics.backdrop ?? "none"
    readonly property string colourMode: Config.background.desktopLyrics.colour ?? "theme"
    readonly property real textScale: Math.max(0.8, Math.min(1.8, Config.background.desktopLyrics.scale ?? 1))
    readonly property real lyricsOpacity: Math.max(0.2, Math.min(1, Config.background.desktopLyrics.opacity ?? 1))
    readonly property real backdropOpacity: Math.max(0.1, Math.min(1, Config.background.desktopLyrics.backdropOpacity ?? 0.85))
    readonly property real backdropSize: Math.max(0.5, Math.min(2, Config.background.desktopLyrics.backdropSize ?? 1))
    // NOTE(fork): the theme colour is chosen against the wallpaper it is drawn on, not the scheme.
    // A dark scheme over a pale wallpaper (or the other way round) made the scheme's primary nearly
    // the wallpaper's own colour, and the lyrics vanished into it. Primary is the scheme's light
    // accent in a dark scheme and its dark one in a light scheme, and onPrimary the opposite, so
    // whichever is dark goes on a bright wallpaper and whichever is light on a dark one. On the
    // pill it is the pill the text sits on, so plain primary, the scheme's own contrast, is right
    readonly property bool wallBright: Colours.wallLuminance > 0.5
    readonly property color themeInk: root.backdropMode === "pill" || root.wallBright === Colours.light ? Colours.palette.m3primary : Colours.palette.m3onPrimary
    readonly property color litColor: colourMode === "light" ? "#ffffff" : colourMode === "dark" ? "#111116" : root.themeInk
    readonly property color dimColor: Qt.alpha(root.litColor, 0.6)
    // A soft shadow round the text in whatever sets it off: dark under light text, light under dark
    readonly property color haloColor: root.litColor.hslLightness > 0.5 ? Qt.rgba(0, 0, 0, 1) : Qt.rgba(1, 1, 1, 1)
    readonly property string currentText: root.currentLine >= 0 ? (Lyrics.lines[root.currentLine]?.text ?? "") : ""
    property bool playingRecently: root.source.isPlaying
    property var lyricList: Lyrics.lines
    readonly property int currentLine: Lyrics.hasLyrics ? Lyrics.indexForTime(root.clock.position) : -1
    readonly property bool active: root.source.available && Lyrics.hasLyrics && (!root.autoHide || root.playingRecently)

    opacity: (root.active ? 1 : 0) * root.reveal
    visible: opacity > 0

    onTextScaleChanged: Qt.callLater(() => {
        if (linesView.currentIndex >= 0 && linesView.count > 0)
            linesView.positionViewAtIndex(linesView.currentIndex, ListView.Center);
    })

    onVisibleChanged: {
        if (visible) {
            source.refresh();
            clock.resync(true);
            Qt.callLater(() => {
                if (linesView.currentIndex >= 0 && linesView.count > 0)
                    linesView.positionViewAtIndex(linesView.currentIndex, ListView.Center);
            });
        }
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    Behavior on lyricList {
        SequentialAnimation {
            Anim {
                target: linesView
                property: "opacity"
                to: 0
                type: Anim.DefaultEffects
            }
            PropertyAction {}
            Anim {
                target: linesView
                property: "opacity"
                to: 1
                type: Anim.SlowEffects
            }
        }
    }

    Connections {
        function onIsPlayingChanged(): void {
            if (root.source.isPlaying) {
                silenceTimer.stop();
                root.playingRecently = true;
            } else {
                silenceTimer.restart();
            }
        }

        target: root.source
    }

    Timer {
        id: silenceTimer

        interval: 2000
        onTriggered: root.playingRecently = false
    }

    Timer {
        running: root.source.isPlaying
        interval: GlobalConfig.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: root.source.refresh()
    }

    // NOTE(fork): the pill is one pill, held in the middle where the current line sits, that
    // resizes to each line as it comes; the lines pass through it. A pill for each line faded out
    // on the old line and in on the new one as it scrolled up from below, so the backing seemed
    // to rise up out of the bottom every line
    TextMetrics {
        id: currentMetrics

        font: Tokens.font.body.medium
        text: root.currentText.length > 0 ? root.currentText.split("\n").reduce((a, b) => a.length >= b.length ? a : b) : ". . ."
    }

    StyledRect {
        readonly property real lines: Math.max(1, root.currentText.split("\n").length)
        readonly property real lineHeight: Math.ceil(currentMetrics.height * root.textScale)

        x: linesView.x + (linesView.width - width) / 2
        y: linesView.y + (linesView.height - height) / 2
        width: Math.min(linesView.width, Math.ceil(currentMetrics.advanceWidth * root.textScale) + Math.round(Tokens.padding.large * 3.5 * root.backdropSize))
        // The current line's row already holds the pill's padding (the delegate's height below)
        height: linesView.currentItem?.height ?? lineHeight * lines + Math.round(Tokens.padding.small * 1.5 * root.backdropSize)
        radius: Tokens.rounding.full
        visible: root.backdropMode === "pill" && opacity > 0
        opacity: (root.currentLine >= 0 ? 1 : 0) * root.lyricsOpacity
        color: Qt.alpha(Colours.tPalette.m3surfaceContainer, root.backdropOpacity)

        Behavior on width {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on height {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    ListView {
        id: linesView

        readonly property LyricGlide glide: LyricGlide {
            view: linesView
        }

        anchors.fill: parent
        opacity: root.lyricsOpacity
        // NOTE(fork): the "outline" backdrop is a soft shadow round the text rather than a stroke
        // drawn round every letter, which at any thickness turned the words into dark blobs
        layer.enabled: root.backdropMode === "outline"

        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: root.haloColor
            shadowBlur: 0.4 + 0.4 * Math.min(1, (root.backdropSize - 0.5) / 1.5)
            shadowOpacity: root.backdropOpacity
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
        }

        interactive: false
        clip: true
        spacing: Tokens.spacing.small
        model: root.lyricList

        // NOTE(fork): half a view of room above the first line and below the last, so they can be
        // centred like any other: without it the first lines of a song sat at the top while the mark
        // for the sung line pointed at whatever happened to be in the middle
        header: Item {
            width: 1
            height: linesView.height / 2
        }

        footer: Item {
            width: 1
            height: linesView.height / 2
        }

        currentIndex: root.currentLine
        // NOTE(fork): the view is moved on by LyricGlide, in a staggered wave
        highlightRangeMode: ListView.NoHighlightRange
        highlightMoveDuration: PowerSaving.animations ? Tokens.anim.durations.large : 0
        highlightMoveVelocity: -1
        preferredHighlightBegin: (height - (currentItem?.height ?? 0)) / 2
        preferredHighlightEnd: (height + (currentItem?.height ?? 0)) / 2
        displayMarginBeginning: height / 2
        displayMarginEnd: height / 2

        Component.onCompleted: {
            if (currentIndex >= 0 && count > 0)
                positionViewAtIndex(currentIndex, ListView.Center);
        }

        onModelChanged: {
            if (currentIndex >= 0 && count > 0)
                positionViewAtIndex(currentIndex, ListView.Center);
        }

        delegate: Item {
            id: lineWrap

            required property var modelData
            required property int index
            // NOTE(fork): drawn away from its place and eased back, for the staggered scroll
            property real glideY: 0

            function glide(delta: real, delay: int): void {
                // NOTE(fork): a line still on its way from the last change carries straight on rather than
                // stopping to wait its turn again, which froze it for a beat and then sprang it: a hitch
                // in the scroll whenever lines came quickly
                const moving = glideAnim.running && Math.abs(lineWrap.glideY) > 0.5;
                glideAnim.stop();
                lineWrap.glideY += delta;
                glidePause.duration = moving ? 0 : delay;
                glideAnim.start();
            }

            transform: Translate {
                y: lineWrap.glideY
            }

            width: linesView.width
            height: Math.ceil(lineItem.implicitHeight * root.textScale) + (root.backdropMode === "pill" ? Math.round(Tokens.padding.small * 1.5 * root.backdropSize) : 0)

            SequentialAnimation {
                id: glideAnim

                PauseAnimation {
                    id: glidePause
                }

                Anim {
                    target: lineWrap
                    property: "glideY"
                    to: 0
                    type: Anim.Emphasized
                }
            }

            LyricLine {
                id: lineItem

                anchors.centerIn: parent
                width: Math.round(linesView.width / root.textScale)
                line: lineWrap.modelData
                lineIndex: lineWrap.index
                time: root.clock.position
                current: lineWrap.ListView.isCurrentItem
                center: true
                dim: root.dimColor
                lit: root.litColor
                glow: lineWrap.ListView.isCurrentItem ? 1 : 0
                opacity: lineWrap.ListView.isCurrentItem ? 1 : 0.7
                scale: root.textScale

                Behavior on glow {
                    Anim {
                        type: Anim.SlowEffects
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }
}
