pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.modules.background.widgets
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
    property bool playingRecently: root.source.isPlaying
    property var lyricList: Lyrics.lines

    readonly property int currentLine: Lyrics.hasLyrics ? Lyrics.indexForTime(root.clock.position) : -1
    readonly property bool active: root.source.available && Lyrics.hasLyrics && (!root.autoHide || root.playingRecently)

    opacity: (root.active ? 1 : 0) * root.reveal
    visible: opacity > 0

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

    StyledText {
        id: sungProbe

        visible: false
        text: "Ag"
        font: Tokens.font.headline.builders.medium.weight(Font.DemiBold).build()
    }

    StyledListView {
        id: linesView

        anchors.fill: parent
        interactive: false
        clip: true
        spacing: Tokens.spacing.small
        model: root.lyricList

        currentIndex: root.currentLine
        highlightRangeMode: ListView.ApplyRange
        highlightMoveDuration: PowerSaving.animations ? Tokens.anim.durations.large : 0
        highlightMoveVelocity: -1
        preferredHighlightBegin: (height - sungProbe.implicitHeight) / 2
        preferredHighlightEnd: (height + sungProbe.implicitHeight) / 2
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

        delegate: LyricsSweep {
            required property var modelData
            required property int index

            readonly property bool sung: index < root.currentLine

            width: linesView.width
            line: modelData
            lineIndex: index
            time: root.clock.position
            current: ListView.isCurrentItem
            center: true
            fontBuilder: ListView.isCurrentItem ? Tokens.font.headline.builders.medium.weight(Font.DemiBold) : Tokens.font.title.builders.medium
            dim: ListView.isCurrentItem ? Qt.alpha(Colours.palette.m3primary, 0.45) : sung ? Qt.alpha(Colours.palette.m3primary, 0.3) : Qt.alpha(Colours.palette.m3primary, 0.5)
            lit: Colours.palette.m3primary
        }
    }
}
