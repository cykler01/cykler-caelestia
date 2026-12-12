pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.background

// NOTE(fork): --- Christmas countdown: how long until Christmas Day, in festive colours with a
// string of twinkling bulbs. Three styles: "countdown" (a big number of days), "advent" (days and a
// live clock, over an advent calendar of December's first 24 days) and "strip" (one line). On the day
// itself it wishes a merry Christmas, and from Boxing Day it counts to the next one ---
WidgetCard {
    id: root

    readonly property string style: root.variant === "" ? "countdown" : root.variant

    // The classic set, the same as the lights plugin's
    readonly property var festive: ["#e53935", "#43a047", "#ffca28", "#1e88e5"]
    readonly property color red: "#ef5350"
    readonly property color green: "#66bb6a"
    readonly property color gold: "#ffd54f"

    // Ticks every second for the advent style's clock, every minute otherwise
    property real now: Date.now()

    readonly property date today: new Date(root.now)
    readonly property bool christmasDay: root.today.getMonth() === 11 && root.today.getDate() === 25
    // The next Christmas morning still to come: this year's, or next year's from Boxing Day
    readonly property real target: {
        const y = root.today.getFullYear();
        const thisYear = new Date(y, 11, 25).getTime();
        return root.now < thisYear ? thisYear : new Date(y + 1, 11, 25).getTime();
    }
    readonly property real remaining: Math.max(0, root.target - root.now)
    // Whole days until the morning itself: a day and a bit is 1 day to go, not 2
    readonly property int days: Math.floor(root.remaining / 86400000)
    readonly property int hours: Math.floor(root.remaining / 3600000) % 24
    readonly property int minutes: Math.floor(root.remaining / 60000) % 60
    readonly property int seconds: Math.floor(root.remaining / 1000) % 60
    // Christmas Eve, the last sleep
    readonly property bool eve: !root.christmasDay && root.days === 0

    readonly property string headline: {
        if (root.christmasDay)
            return Tr.tr("Merry Christmas!");
        if (root.eve)
            return Tr.tr("It's Christmas Eve");
        return root.days === 1 ? Tr.tr("1 day to Christmas") : Tr.tr("%1 days to Christmas").arg(root.days);
    }

    function pad(n: int): string {
        return n < 10 ? `0${n}` : `${n}`;
    }

    title: root.style === "advent" ? Tr.tr("Christmas") : ""
    icon: "park"
    padding: root.style === "strip" ? Tokens.padding.large : Tokens.padding.largeIncreased

    Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: root.style === "advent" && !root.christmasDay ? 1000 : 30000
        onTriggered: root.now = Date.now()
    }

    // Countdown: the number of days, big, between a string of bulbs and what it counts
    Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: root.style === "countdown"
        visible: active

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.small

            Bulbs {
                Layout.fillWidth: true
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                StyledText {
                    anchors.centerIn: parent
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.christmasDay ? "🎄" : root.eve ? Tr.tr("Eve") : `${root.days}`
                    color: root.gold
                    fontSizeMode: Text.Fit
                    minimumPixelSize: 12
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    font: Tokens.font.clock.size(200).weight(Font.DemiBold).build()
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                text: root.christmasDay ? Tr.tr("Merry Christmas!") : root.eve ? Tr.tr("One more sleep") : root.days === 1 ? Tr.tr("day until Christmas") : Tr.tr("days until Christmas")
                font: Tokens.font.body.small
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                visible: !root.christmasDay
                elide: Text.ElideRight
                text: Tr.tr("and %1 h %2 min").arg(root.hours).arg(root.minutes)
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
            }
        }
    }

    // Advent: days and a live clock, then December's first 24 days, the ones gone lit up
    Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: root.style === "advent"
        visible: active

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium

            Bulbs {
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.large

                StyledText {
                    text: root.christmasDay ? "🎄" : `${root.days}`
                    color: root.gold
                    font: Tokens.font.clock.size(48).weight(Font.DemiBold).build()
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.christmasDay ? Tr.tr("Merry Christmas!") : root.days === 1 ? Tr.tr("day to go") : Tr.tr("days to go")
                        font: Tokens.font.title.small
                    }

                    // The rest of it, ticking
                    StyledText {
                        Layout.fillWidth: true
                        visible: !root.christmasDay
                        text: `${root.pad(root.hours)}:${root.pad(root.minutes)}:${root.pad(root.seconds)}`
                        color: root.green
                        font: Tokens.font.mono.large
                    }
                }
            }

            // The advent calendar: a door for each of the first 24 days of December
            GridLayout {
                Layout.fillWidth: true
                columns: 8
                rowSpacing: Tokens.spacing.extraSmall
                columnSpacing: Tokens.spacing.extraSmall

                Repeater {
                    model: 24

                    StyledRect {
                        id: door

                        required property int index
                        readonly property int day: index + 1
                        readonly property bool december: root.today.getMonth() === 11
                        readonly property bool opened: december && root.today.getDate() > day || december && root.today.getDate() >= 25
                        readonly property bool isToday: december && root.today.getDate() === day
                        readonly property color tint: root.festive[index % root.festive.length]

                        Layout.fillWidth: true
                        implicitHeight: 22
                        radius: Tokens.rounding.small
                        color: door.opened || door.isToday ? Qt.alpha(door.tint, door.isToday ? 0.9 : 0.55) : Qt.alpha(Colours.palette.m3onSurface, 0.06)
                        border.width: door.isToday ? 2 : 0
                        border.color: root.gold

                        StyledText {
                            anchors.centerIn: parent
                            text: `${door.day}`
                            color: door.opened || door.isToday ? "#ffffff" : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                    }
                }
            }

            // Whatever height is over goes under the calendar, not into it
            Item {
                Layout.fillHeight: true
            }
        }
    }

    // Strip: one line, a tree and the countdown
    Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: root.style === "strip"
        visible: active

        sourceComponent: RowLayout {
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: "park"
                color: root.green
                fill: 1
                font: Tokens.font.icon.large
            }

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                // Short enough for the strip: the tree says what it counts to
                text: root.christmasDay ? Tr.tr("Merry Christmas!") : root.eve ? Tr.tr("Christmas Eve") : root.days === 1 ? Tr.tr("1 day to go") : Tr.tr("%1 days to go").arg(root.days)
                font: Tokens.font.body.medium
            }

            // Only where there is room beside the words
            Bulbs {
                Layout.preferredWidth: 64
                visible: root.width > 300
                count: 4
            }
        }
    }

    // A short string of bulbs in the classic colours, each twinkling at its own pace. Still while
    // animations are off in Power & battery, and in a preview
    component Bulbs: Item {
        id: bulbs

        property int count: 0

        implicitHeight: 18

        // The wire they hang from, sagging a little between each
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            y: 3
            height: 1.5
            color: Qt.alpha(Colours.palette.m3onSurface, 0.25)
        }

        Row {
            readonly property int n: bulbs.count > 0 ? bulbs.count : Math.max(3, Math.floor(bulbs.width / 30))

            anchors.horizontalCenter: parent.horizontalCenter
            spacing: (bulbs.width - n * 8) / Math.max(1, n - 1)

            Repeater {
                model: parent.n

                Item {
                    id: bulb

                    required property int index
                    readonly property color tint: root.festive[index % root.festive.length]

                    width: 8
                    height: 16

                    // The cap
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 1
                        width: 4
                        height: 4
                        radius: 1
                        color: Qt.alpha(Colours.palette.m3onSurface, 0.4)
                    }

                    // The glow, then the glass
                    Rectangle {
                        anchors.centerIn: glass
                        width: 16
                        height: 16
                        radius: 8
                        color: Qt.alpha(bulb.tint, 0.3 * glass.opacity)
                    }

                    Rectangle {
                        id: glass

                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 5
                        width: 8
                        height: 11
                        radius: 4
                        color: bulb.tint

                        SequentialAnimation on opacity {
                            running: PowerSaving.animations && !root.preview
                            loops: Animation.Infinite

                            PauseAnimation {
                                duration: (bulb.index * 377) % 1300
                            }
                            NumberAnimation {
                                to: 0.35
                                duration: 700 + (bulb.index * 211) % 600
                                easing.type: Easing.InOutSine
                            }
                            NumberAnimation {
                                to: 1
                                duration: 700 + (bulb.index * 173) % 600
                                easing.type: Easing.InOutSine
                            }
                        }
                    }
                }
            }
        }
    }
}
