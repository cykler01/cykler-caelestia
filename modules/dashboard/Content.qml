pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.filedialog

Item {
    id: root

    required property ScreenState screenState
    required property ShellScreen screen
    required property FileDialog facePicker

    readonly property var dashboardTabs: {
        const allTabs = [
            {
                component: dashComponent,
                iconName: "dashboard",
                text: Tr.tr("Dashboard"),
                enabled: Config.dashboard.showDashboard
            },
            {
                component: mediaComponent,
                iconName: "queue_music",
                text: Tr.tr("Media"),
                enabled: Config.dashboard.showMedia
            },
            {
                component: performanceComponent,
                iconName: "speed",
                text: Tr.tr("Performance"),
                enabled: Config.dashboard.showPerformance
            },
            {
                component: weatherComponent,
                iconName: "cloud",
                text: Tr.tr("Weather"),
                enabled: Config.dashboard.showWeather
            }
        ];
        return allTabs.filter(tab => tab.enabled);
    }

    readonly property real nonAnimWidth: dashboardTabs.length > 0 ? view.implicitWidth + viewWrapper.anchors.margins * 2 : 0
    readonly property real nonAnimHeight: dashboardTabs.length > 0 ? tabs.implicitHeight + tabs.anchors.topMargin + view.implicitHeight + viewWrapper.anchors.margins * 2 : 0

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    Tabs {
        id: tabs

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: CUtils.clamp(anchors.margins - Config.border.thickness, 0, anchors.margins)
        anchors.margins: Tokens.padding.large

        nonAnimWidth: root.nonAnimWidth - anchors.margins * 2
        screenState: root.screenState
        tabs: root.dashboardTabs
    }

    ClipRect {
        id: viewWrapper

        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large

        radius: Tokens.rounding.large
        color: "transparent"

        Flickable {
            id: view

            readonly property int currentIndex: Math.min(root.screenState.dashboardTab, repeater.count - 1)
            readonly property Item currentItem: {
                CUtils.dependency(repeater.count); // Trigger update on count change
                return repeater.itemAt(currentIndex);
            }

            anchors.fill: parent

            flickableDirection: Flickable.HorizontalFlick
            // NOTE(fork): not while scrolling is coming in. The Flickable scrolls by the same events
            // the swipe below takes (vertical ones too, turned sideways), and its own rule of
            // changing tab once past half a page fired as well: the two fought, so a swipe bounced
            // between pages, and scrolling the swipe let run out moved the pages on their own and
            // left them stopped half-turned. Dragging with a held click still works
            interactive: !swipe.wheelActive

            implicitWidth: currentItem?.implicitWidth ?? 0
            implicitHeight: currentItem?.implicitHeight ?? 0

            contentX: currentItem?.x ?? 0
            contentWidth: row.implicitWidth
            contentHeight: row.implicitHeight

            onContentXChanged: {
                if (!moving || !currentItem || swipe.swiping || swipe.wheelActive)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 2)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 2)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
            }

            onDragEnded: {
                if (!currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 10)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 10)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
                else
                    contentX = Qt.binding(() => currentItem?.x ?? 0);
            }

            // NOTE(fork): a two-finger swipe on a touchpad arrives as scrolling, not as a drag, and the
            // Flickable's own handling of that wrote each step straight into contentX: it fought the
            // slide animation, broke the binding that keeps the pages lined up with the tab, and never
            // reached onDragEnded, so a swipe could leave the pages stopped halfway or a page past the
            // tab. The swipe is taken here instead: past a small dead zone, and only for scrolling that
            // is plainly sideways (twice as much across as down), the pages follow the fingers one to
            // one, no further than the next page either way; once the fingers lift it settles on
            // whole pages: a quarter of the page turns it, and so does a fast flick that has moved
            // the page a little way; less springs back. One swipe turns one page at most: whatever scrolling carries on
            // after it settles (the touchpad's momentum) is let run out rather than starting another.
            // Where Qt says the fingers lifted (the scroll's phase) it settles then; a short pause in
            // the scrolling settles it regardless, as that last event, which moves nothing, does not
            // always get this far, and a swipe waiting on it stayed half-turned until the next one.
            // Vertical scrolling is left alone for the pages' own lists
            WheelHandler {
                id: swipe

                property bool swiping
                // Set once a swipe has settled, until the scrolling after it has stopped
                property bool spent
                property real offset
                property real baseX
                // px per ms, from the last moves, for telling a flick from a slow push
                property real velocity
                property real lastTime
                // Scrolling gathered before it is taken for a swipe
                property real pendX
                property real pendY
                // Any scrolling at all over the pages, until it stops
                property bool wheelActive

                function settle(): void {
                    swipeEnd.stop();
                    if (!swipe.swiping)
                        return;
                    const width = view.currentItem?.implicitWidth ?? 1;
                    const tab = root.screenState.dashboardTab;
                    const flick = Math.abs(swipe.velocity) > 1 && Math.abs(swipe.offset) > 48 && Math.sign(swipe.velocity) === Math.sign(swipe.offset);
                    if (swipe.offset > width / 4 || (flick && swipe.offset > 0))
                        root.screenState.dashboardTab = Math.min(tab + 1, tabs.count - 1);
                    else if (swipe.offset < -width / 4 || (flick && swipe.offset < 0))
                        root.screenState.dashboardTab = Math.max(tab - 1, 0);
                    swipe.swiping = false;
                    swipe.spent = true;
                    swipeQuiet.restart();
                    view.contentX = Qt.binding(() => view.currentItem?.x ?? 0);
                }

                target: null
                orientation: Qt.Horizontal
                acceptedDevices: PointerDevice.TouchPad | PointerDevice.Mouse

                onWheel: e => {
                    swipe.wheelActive = true;
                    wheelIdle.restart();
                    const phase = e.phase;
                    // Fingers down again: a new swipe, whatever came before
                    if (phase === Qt.ScrollBegin) {
                        swipe.spent = false;
                        swipeQuiet.stop();
                    }
                    if (phase === Qt.ScrollEnd) {
                        swipe.settle();
                        return;
                    }
                    if (swipe.spent || phase === Qt.ScrollMomentum) {
                        if (swipe.spent)
                            swipeQuiet.restart();
                        return;
                    }

                    const dx = e.pixelDelta.x !== 0 ? e.pixelDelta.x : e.angleDelta.x / 4;
                    const dy = e.pixelDelta.y !== 0 ? e.pixelDelta.y : e.angleDelta.y / 4;
                    if (!view.currentItem)
                        return;
                    const now = Date.now();
                    if (!swipe.swiping) {
                        // Gathered until it is clearly a sideways swipe: a little drift sideways
                        // while scrolling a page's list, or a hand resting on the pad, is not one
                        swipe.pendX += dx;
                        swipe.pendY += dy;
                        pendReset.restart();
                        if (Math.abs(swipe.pendX) < 12 || Math.abs(swipe.pendX) < Math.abs(swipe.pendY) * 2)
                            return;
                    }
                    if (!swipe.swiping) {
                        swipe.swiping = true;
                        swipe.pendX = 0;
                        swipe.pendY = 0;
                        swipe.offset = 0;
                        swipe.velocity = 0;
                        swipe.baseX = view.currentItem.x;
                    } else {
                        const dt = Math.max(1, now - swipe.lastTime);
                        swipe.velocity = swipe.velocity * 0.5 + (-dx / dt) * 0.5;
                    }
                    swipe.lastTime = now;
                    const i = view.currentIndex;
                    const prev = i > 0 ? repeater.itemAt(i - 1) : null;
                    const next = i < repeater.count - 1 ? repeater.itemAt(i + 1) : null;
                    const min = prev ? prev.x - swipe.baseX : 0;
                    const max = next ? next.x - swipe.baseX : 0;
                    swipe.offset = Math.max(min, Math.min(max, swipe.offset - dx));
                    view.contentX = swipe.baseX + swipe.offset;
                    swipeEnd.restart();
                }
            }

            Timer {
                id: swipeEnd

                interval: 160
                onTriggered: swipe.settle()
            }

            // The scrolling has stopped: the Flickable takes drags again, and whatever happened the
            // pages are put back in line with the tab
            Timer {
                id: wheelIdle

                interval: 300
                onTriggered: {
                    swipe.wheelActive = false;
                    if (!swipe.swiping)
                        view.contentX = Qt.binding(() => view.currentItem?.x ?? 0);
                }
            }

            // Scrolling that never became a swipe is forgotten once it stops
            Timer {
                id: pendReset

                interval: 200
                onTriggered: {
                    swipe.pendX = 0;
                    swipe.pendY = 0;
                }
            }

            // The scrolling after a swipe has stopped: the next is a swipe of its own
            Timer {
                id: swipeQuiet

                interval: 220
                onTriggered: swipe.spent = false
            }

            RowLayout {
                id: row

                Repeater {
                    id: repeater

                    model: ScriptModel {
                        values: root.dashboardTabs
                    }

                    onCountChanged: {
                        if (root.screenState.dashboardTab >= count)
                            root.screenState.dashboardTab = Math.max(0, count - 1);
                    }

                    delegate: Loader {
                        id: paneLoader

                        required property int index
                        required property var modelData

                        Layout.alignment: Qt.AlignTop

                        sourceComponent: modelData.component

                        Component.onCompleted: active = Qt.binding(() => {
                            if (index === view.currentIndex)
                                return true;
                            const vx = Math.floor(view.visibleArea.xPosition * view.contentWidth);
                            const vex = Math.floor(vx + view.visibleArea.widthRatio * view.contentWidth);
                            return (vx >= x && vx <= x + implicitWidth) || (vex >= x && vex <= x + implicitWidth);
                        })
                    }
                }
            }

            Component {
                id: dashComponent

                DashGrid {
                    screenState: root.screenState
                    facePicker: root.facePicker
                }
            }

            Component {
                id: mediaComponent

                Media {
                    screenState: root.screenState
                }
            }

            Component {
                id: performanceComponent

                Performance {
                    screen: root.screen
                }
            }

            Component {
                id: weatherComponent

                WeatherTab {}
            }

            // Not while the fingers are moving the pages, which has to follow them exactly
            Behavior on contentX {
                enabled: !swipe.swiping

                Anim {}
            }
        }
    }

    Behavior on implicitWidth {
        Anim {}
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
