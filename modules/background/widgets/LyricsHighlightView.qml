pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.containers
import qs.services
import qs.modules.dashboard.media

// The lyric card's highlighted lines: the line just sung, the one being sung and the one coming, set
// flush left against an accent mark. The mark stays put and the lines travel up past it, so the eye can
// rest on one spot and let the song come to it
Item {
    id: root

    required property MediaSource source
    required property real position
    required property int currentLine

    readonly property bool showLines: root.source.available && Lyrics.hasLyrics

    implicitWidth: 400
    implicitHeight: 110

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        // Which song the lines belong to
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "lyrics"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.small
            }

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: root.source.available ? (root.source.artist !== "" ? `${root.source.title} · ${root.source.artist}` : root.source.title) : Tr.tr("Lyrics")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
            }
        }

        Item {
            id: stage

            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Tokens.spacing.large
                visible: !root.showLines
                elide: Text.ElideRight
                text: {
                    if (!root.source.available)
                        return Tr.tr("Nothing playing");
                    return Lyrics.loading ? Tr.tr("Loading lyrics...") : Tr.tr("No lyrics found");
                }
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.title.small
            }

            // The height of a sung line, for the band the view holds it in and the accent beside it
            StyledText {
                id: sungProbe

                visible: false
                text: "Ag"
                font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
            }

            // The accent the sung line lines up against
            StyledRect {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: sungProbe.implicitHeight - Tokens.spacing.extraSmall
                radius: width / 2
                color: Colours.palette.m3primary
                opacity: root.showLines && root.currentLine >= 0 ? 1 : 0.35

            }

            // Held so the sung line sits on the accent: the same scrolling as the default style's, with
            // the line the view is placed on drawn larger than the ones either side of it
            // Faded at both edges, so the lines either side trail off rather than being cut through
            VerticalFadeListView {
                id: lines

                anchors.fill: parent
                anchors.leftMargin: Tokens.spacing.large
                visible: root.showLines
                clip: true
                interactive: false
                fadeAmount: 0.2
                // The slots are all the sung line's height; the smaller lines sit closer than that
                spacing: -Math.round(sungProbe.implicitHeight * 0.18)
                model: Lyrics.lines
                // NOTE(fork): half a view of room above the first line and below the last, so they can be
                // centred like any other: without it the first lines of a song sat at the top while the mark
                // for the sung line pointed at whatever happened to be in the middle
                header: Item {
                    width: 1
                    height: lines.height / 2
                }
                footer: Item {
                    width: 1
                    height: lines.height / 2
                }

                // NOTE(fork): moved on in a staggered wave by LyricGlide rather than slid as a block
                readonly property LyricGlide glide: LyricGlide {
                    view: lines
                }

                currentIndex: root.currentLine
                highlightRangeMode: ListView.NoHighlightRange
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

                // NOTE(fork): every line is set in the sung line's type and drawn smaller when it
                // isn't the one being sung, growing into place with a spring as it becomes current.
                // Swapping the font itself made the line pop to its new size in one frame and shove
                // the lines round it. Each line keeps a slot the sung size tall, so nothing reflows
                delegate: Item {
                    id: slot

                    required property var modelData
                    required property int index

                    readonly property bool sung: slot.index < root.currentLine
                    readonly property bool isCurrent: slot.ListView.isCurrentItem
                    property real emphasis: slot.isCurrent ? 1 : 0
                    readonly property real restScale: 0.76

                    property real glideY: 0

                    function glide(delta: real, delay: int): void {
                        // NOTE(fork): a line still on its way from the last change carries straight on rather than
                        // stopping to wait its turn again, which froze it for a beat and then sprang it: a hitch
                        // in the scroll whenever lines came quickly
                        const moving = glideAnim.running && Math.abs(slot.glideY) > 0.5;
                        glideAnim.stop();
                        slot.glideY += delta;
                        glidePause.duration = moving ? 0 : delay;
                        glideAnim.start();
                    }

                    width: lines.width
                    height: sweep.implicitHeight
                    transform: Translate {
                        y: slot.glideY
                    }

                    Behavior on emphasis {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }

                    SequentialAnimation {
                        id: glideAnim

                        PauseAnimation {
                            id: glidePause
                        }
                        Anim {
                            target: slot
                            property: "glideY"
                            to: 0
                            type: Anim.Emphasized
                        }
                    }

                    LyricsSweep {
                        id: sweep

                        readonly property real size: slot.restScale + (1 - slot.restScale) * slot.emphasis

                        anchors.verticalCenter: parent.verticalCenter
                        // A fixed width: one that followed the size refitted the line on every frame
                        width: slot.width
                        scale: sweep.size
                        transformOrigin: Item.Left
                        line: slot.modelData
                        lineIndex: slot.index
                        time: root.position
                        current: slot.isCurrent
                        fontBuilder: Tokens.font.title.builders.medium.weight(Font.DemiBold)
                        // The line just gone is quieter than the one coming, so the eye is pulled forward
                        dim: slot.isCurrent ? Colours.palette.m3outline : slot.sung ? Qt.alpha(Colours.palette.m3outline, 0.7) : Colours.palette.m3onSurfaceVariant
                        lit: Colours.palette.m3onSurface
                    }
                }
            }
        }
    }
}
