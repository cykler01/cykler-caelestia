pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.services
import qs.modules.dashboard.media

// The lyric card's single line: the cover for context and the line being sung beside it in display type.
// A new line springs in from below as the old one rises away, so a change reads as the song moving on
// rather than as the text flickering
Item {
    id: root

    required property MediaSource source
    required property real position
    required property int currentLine

    // NOTE(fork): two slots take turns holding the line. On a change the next line springs up into
    // the free slot from below while the last one rises away out of the other, both at once, rather
    // than the old line having to fade out before the new one could start coming in
    property int lineA: -1
    property int lineB: -1
    property bool aFront: true
    readonly property int shownLine: root.aFront ? root.lineA : root.lineB
    readonly property real liftBy: Tokens.spacing.large
    readonly property bool singing: root.source.available && Lyrics.hasLyrics && root.shownLine >= 0

    implicitWidth: 400
    implicitHeight: 48

    Component.onCompleted: root.lineA = root.currentLine
    onCurrentLineChanged: {
        if (root.currentLine === root.shownLine)
            return;
        if (root.aFront)
            root.lineB = root.currentLine;
        else
            root.lineA = root.currentLine;
        root.aFront = !root.aFront;
    }

    // One of the two places a line is shown in
    component Slot: LyricsSweep {
        id: slotItem

        required property bool front
        property real rise: 0

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: root.singing && slotItem.opacity > 0
        opacity: 0
        current: true
        time: root.position
        fontBuilder: Tokens.font.title.builders.large.weight(Font.DemiBold)
        transform: Translate {
            y: slotItem.rise
        }

        onFrontChanged: {
            if (slotItem.front) {
                leave.stop();
                arrive.restart();
            } else {
                arrive.stop();
                leave.restart();
            }
        }
        Component.onCompleted: {
            slotItem.opacity = slotItem.front ? 1 : 0;
        }

        ParallelAnimation {
            id: arrive

            PropertyAction {
                target: slotItem
                property: "rise"
                value: root.liftBy * 1.6
            }
            Anim {
                target: slotItem
                property: "rise"
                to: 0
                type: Anim.DefaultSpatial
            }
            Anim {
                target: slotItem
                property: "opacity"
                to: 1
                type: Anim.DefaultEffects
            }
        }

        ParallelAnimation {
            id: leave

            Anim {
                target: slotItem
                property: "rise"
                to: -root.liftBy * 1.6
                type: Anim.DefaultSpatial
            }
            Anim {
                target: slotItem
                property: "opacity"
                to: 0
                type: Anim.FastEffects
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        ClipRect {
            Layout.fillHeight: true
            Layout.preferredWidth: height
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerHigh

            MaterialIcon {
                anchors.centerIn: parent
                text: "lyrics"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
            }

            Image {
                anchors.fill: parent
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                source: root.source.available ? root.source.coverSource : ""
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Slot {
                front: root.aFront
                line: root.lineA >= 0 ? (Lyrics.lines[root.lineA] ?? null) : null
                lineIndex: root.lineA
            }

            Slot {
                front: !root.aFront
                line: root.lineB >= 0 ? (Lyrics.lines[root.lineB] ?? null) : null
                lineIndex: root.lineB
            }

            // Everything that isn't a line being sung: what is playing, and why there is no line for it yet
            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.singing
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: root.source.available ? (root.source.artist !== "" ? `${root.source.title} · ${root.source.artist}` : root.source.title) : Tr.tr("Nothing playing")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.builders.large.weight(Font.DemiBold).build()
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: {
                        if (!root.source.available)
                            return Tr.tr("Lyrics show up here while a song plays");
                        if (Lyrics.loading)
                            return Tr.tr("Loading lyrics...");
                        if (!Lyrics.hasLyrics)
                            return Tr.tr("No lyrics found");
                        return Tr.tr("Waiting for the first line");
                    }
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                }
            }
        }
    }
}
