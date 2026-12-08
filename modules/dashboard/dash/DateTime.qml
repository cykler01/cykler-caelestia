pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.lock.center as LockCenter

Item {
    id: root

    // Analogue dial instead of the stacked digital readout, as on the lock screen
    readonly property bool analogue: Config.dashboard.analogueClock
    // NOTE(fork): a tile wider than it is tall reads the time across in one line, sized to the
    // tile, rather than the narrow stack lost in the middle of it
    readonly property bool wide: root.width > root.height * 1.3

    anchors.top: parent.top
    anchors.bottom: parent.bottom
    implicitWidth: Tokens.sizes.dashboard.dateTimeWidth
    // What the stacked readout needs to show without clipping. The card itself stretches to
    // whatever height its column gives it, but DashColumn.qml floors that at this so a clock
    // sharing a short column cannot squeeze the digits off the bottom. The analogue dial
    // scales to fit whatever it gets, so it has nothing to ask for here
    implicitHeight: root.analogue ? 0 : digital.implicitHeight + Tokens.padding.largeIncreased * 2

    // This card shows seconds, so the shared clock has to tick every second for as long as it exists
    Component.onCompleted: Time.secondsUsers++
    Component.onDestruction: Time.secondsUsers--

    ColumnLayout {
        id: digital

        visible: !root.analogue && !root.wide
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        StyledText {
            Layout.bottomMargin: -(font.pointSize * 0.4)
            Layout.alignment: Qt.AlignHCenter
            text: Time.hourStr
            color: Colours.palette.m3secondary
            font: Tokens.font.clock.size(28).weight(Font.DemiBold).build()
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: "•••"
            color: Colours.palette.m3primary
            font: Tokens.font.clock.size(28 * 0.9).build()
        }

        StyledText {
            Layout.topMargin: -(font.pointSize * 0.4)
            Layout.alignment: Qt.AlignHCenter
            text: Time.minuteStr
            color: Colours.palette.m3secondary
            font: Tokens.font.clock.size(28).weight(Font.DemiBold).build()
        }

        Loader {
            Layout.topMargin: -(((item as StyledText)?.font.pointSize ?? 0) * 0.4)
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.dashboard.showClockSeconds
            visible: active

            sourceComponent: StyledText {
                text: "•••"
                color: Colours.palette.m3primary
                font: Tokens.font.clock.size(28 * 0.9).build()
            }
        }
        Loader {
            Layout.topMargin: -(((item as StyledText)?.font.pointSize ?? 0) * 0.4)
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.dashboard.showClockSeconds
            visible: active

            sourceComponent: StyledText {
                text: Time.format("ss")
                color: Colours.palette.m3secondary
                font: Tokens.font.clock.size(28).weight(Font.DemiBold).build()
            }
        }

        Loader {
            asynchronous: true
            Layout.alignment: Qt.AlignHCenter

            active: Units.twelveHourClock
            visible: active

            sourceComponent: StyledText {
                text: Time.amPmStr
                color: Colours.palette.m3primary
                font: Tokens.font.clock.size(18).weight(Font.DemiBold).build()
            }
        }
    }

    Row {
        id: across

        // As big as the tile's height allows, and no wider than it
        readonly property real size: Math.max(10, Math.min(root.height * 0.42, root.width / (Config.dashboard.showClockSeconds ? 7.2 : 4.8)))

        visible: !root.analogue && root.wide
        anchors.centerIn: parent
        spacing: across.size * 0.12

        StyledText {
            anchors.baseline: amPm.baseline
            text: Config.dashboard.showClockSeconds ? `${Time.hourStr}:${Time.minuteStr}:${Time.format("ss")}` : `${Time.hourStr}:${Time.minuteStr}`
            color: Colours.palette.m3secondary
            font: Tokens.font.clock.size(across.size).weight(Font.DemiBold).build()
        }

        StyledText {
            id: amPm

            anchors.verticalCenter: parent.verticalCenter
            visible: Units.twelveHourClock
            text: Time.amPmStr
            color: Colours.palette.m3primary
            font: Tokens.font.clock.size(across.size * 0.55).weight(Font.DemiBold).build()
        }
    }

    // Same dial the lock screen uses, scaled to fit inside the card
    LockCenter.AnalogueClock {
        anchors.centerIn: parent
        visible: root.analogue
        centerScale: Math.max(0.4, Math.min(1, (Math.min(root.width, root.height) - Tokens.padding.largeIncreased * 2) / 220))
    }
}
