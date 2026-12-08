pragma ComponentBehavior: Bound

import QtQuick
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

    readonly property color litColor: colourMode === "light" ? "#ffffff" : colourMode === "dark" ? "#111116" : Colours.palette.m3primary
    readonly property color dimColor: colourMode === "light" ? Qt.rgba(1, 1, 1, 0.5) : colourMode === "dark" ? Qt.rgba(0.07, 0.07, 0.09, 0.5) : Qt.alpha(Colours.palette.m3primary, 0.5)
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

    ListView {
        id: linesView

        anchors.fill: parent
        opacity: root.lyricsOpacity
        interactive: false
        clip: true
        spacing: Tokens.spacing.small
        model: root.lyricList

        currentIndex: root.currentLine
        highlightRangeMode: ListView.ApplyRange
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

            width: linesView.width
            height: Math.ceil(lineItem.implicitHeight * root.textScale) + (root.backdropMode === "pill" ? Math.round(Tokens.padding.small * 1.5 * root.backdropSize) : 0)

            TextMetrics {
                id: rowMetrics

                font: Tokens.font.body.medium
                text: (lineWrap.modelData?.text ?? "").length > 0 ? lineWrap.modelData.text : ". . ."
            }

            StyledRect {
                anchors.centerIn: parent
                width: Math.min(lineWrap.width, Math.ceil(rowMetrics.advanceWidth * root.textScale) + Math.round(Tokens.padding.large * 3.5 * root.backdropSize))
                height: Math.ceil(lineItem.implicitHeight * root.textScale) + Math.round(Tokens.padding.small * 1.5 * root.backdropSize)
                radius: Tokens.rounding.full
                visible: root.backdropMode === "pill"
                opacity: lineWrap.ListView.isCurrentItem ? 1 : 0
                color: Qt.alpha(Colours.tPalette.m3surfaceContainer, root.backdropOpacity)

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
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
                textStyle: root.backdropMode === "outline" ? Text.Outline : Text.Normal
                outlineColor: root.colourMode === "dark" ? Qt.rgba(1, 1, 1, root.backdropOpacity) : Qt.rgba(0, 0, 0, root.backdropOpacity)
                outlineWidth: root.backdropMode === "outline" ? Math.round(((root.backdropSize - 0.5) / 1.5) * 3) : 0
                glow: lineWrap.ListView.isCurrentItem ? 1 : 0
                opacity: lineWrap.ListView.isCurrentItem ? 1 : 0.45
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
