pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

// NOTE(fork): one hour of today from the Screen time page, opened by double-clicking its bar. What
// the hour actually went on, in order: a strip across the hour coloured by what kind of thing was
// on screen (hover a stretch for what it was), how often attention moved and the longest it stayed
// put, how the hour compares with the usual for it, then each stretch with its times. Below that,
// the apps, websites or categories its time went on. An app or site opens its own page
PageBase {
    id: root

    readonly property int hour: nState.selectedUsageHour
    // "apps", "sites" or "categories"
    property string view: "apps"

    readonly property var apps: Usage.totals("hour", "screen", root.hour)
    readonly property var sites: Usage.totals("hour", "sites", root.hour)
    readonly property var categories: Usage.categoryTotals("hour", root.hour)
    readonly property var listed: root.view === "sites" ? root.sites : root.view === "categories" ? root.categories : root.apps
    readonly property real totalSecs: root.apps.reduce((a, e) => a + e.value, 0)

    readonly property var sessions: Usage.sessionsInHour(root.hour)
    // NOTE(fork): the hour as a few blocks rather than a row per switch: anything stayed on for five
    // minutes or more is a block of its own, and the hopping about between those is one block of
    // "switching around" each, with the apps and sites it went between
    readonly property int focusSecs: 300
    readonly property var blocks: {
        const out = [];
        let run = [];
        const flush = () => {
            if (run.length === 1) {
                out.push(Object.assign({
                    mixed: false,
                    ids: [run[0].id]
                }, run[0]));
            } else if (run.length > 1) {
                const secs = {};
                for (const p of run)
                    secs[p.id] = (secs[p.id] ?? 0) + p.end - p.start;
                out.push({
                    mixed: true,
                    start: run[0].start,
                    end: run[run.length - 1].end,
                    ids: Object.keys(secs).sort((a, b) => secs[b] - secs[a]),
                    id: "",
                    switches: run.length - 1
                });
            }
            run = [];
        };
        for (const ses of root.sessions) {
            if (ses.end - ses.start >= root.focusSecs) {
                flush();
                run = [ses];
                flush();
            } else {
                run.push(ses);
            }
        }
        flush();
        return out;
    }
    property bool showAllBlocks
    readonly property var longest: root.sessions.reduce((best, s) => !best || s.end - s.start > best.end - best.start ? s : best, null)
    readonly property real usual: Usage.usualFor(root.hour)
    // How much is known about when: "sessions", "minutes" (rebuilt, to the minute) or "none"
    readonly property string detail: Usage.hourDetail(root.hour)
    // Where the record of when begins, if partway into the hour
    readonly property real detailFrom: Usage.detailFrom(root.hour)

    function clock(h: int, m: int): string {
        return Qt.formatTime(new Date(2000, 0, 1, h, m), "hh:mm");
    }

    function nameFor(s: var): string {
        return Usage.nameOf(s.id);
    }

    title: `${root.clock(root.hour, 0)} – ${root.clock((root.hour + 1) % 24, 0)}`
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        // The headline numbers
        Card {
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                Stat {
                    value: Usage.duration(root.totalSecs)
                    label: root.usual < 0 ? Tr.tr("On screen") : root.usual < 60 ? Tr.tr("Usually nothing at this hour") : root.totalSecs >= root.usual ? Tr.tr("%1 more than usual").arg(Usage.duration(root.totalSecs - root.usual)) : Tr.tr("%1 less than usual").arg(Usage.duration(root.usual - root.totalSecs))
                }

                Stat {
                    value: root.detail !== "none" ? `${Math.max(0, root.sessions.length - 1)}` : "–"
                    label: Tr.tr("Switches between apps and sites")
                }

                Stat {
                    value: root.longest ? Usage.duration(root.longest.end - root.longest.start) : "–"
                    label: root.longest ? Tr.tr("Longest on one thing: %1").arg(root.nameFor(root.longest)) : Tr.tr("Longest on one thing")
                }
            }
        }

        // The hour, left to right
        Card {
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: Tr.tr("Through the hour")
                    font: Tokens.font.body.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: {
                        const s = root.sessions[timeline.hovered];
                        if (s)
                            return `${Usage.clock(s.start)} – ${Usage.clock(s.end)} · ${root.nameFor(s)} · ${Usage.duration(s.end - s.start)}`;
                        if (root.detail === "none")
                            return root.totalSecs > 0 ? Tr.tr("Only this hour's total was kept: when in it things were used is recorded from now on") : Tr.tr("Nothing on screen this hour");
                        const partial = root.detailFrom > root.hour * 3600 ? Tr.tr("Recorded from %1. ").arg(Usage.clock(root.detailFrom)) : "";
                        const rough = root.detail === "minutes" ? Tr.tr("To the nearest minute, apps only. ") : "";
                        return partial + rough + Tr.tr("Hover a stretch to see what it was");
                    }
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            Item {
                id: timeline

                property int hovered: -1

                Layout.fillWidth: true
                implicitHeight: 36

                StyledRect {
                    id: track

                    anchors.fill: parent
                    radius: Tokens.rounding.small
                    color: Colours.palette.m3surfaceContainerHighest
                    clip: true

                    // The part of the hour from before anything but its total was kept
                    StyledRect {
                        width: (root.detail === "none" ? 3600 : root.detailFrom - root.hour * 3600) / 3600 * track.width
                        height: track.height
                        visible: width > 0 && root.totalSecs > 0
                        color: Qt.alpha(Colours.palette.m3onSurface, 0.06)

                        StyledText {
                            anchors.centerIn: parent
                            visible: parent.width > implicitWidth + Tokens.padding.medium * 2
                            text: Tr.tr("not recorded")
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.small
                        }
                    }

                    Repeater {
                        model: root.sessions.length

                        StyledRect {
                            required property int index
                            readonly property var s: root.sessions[index] ?? {
                                start: 0,
                                end: 0,
                                id: ""
                            }

                            x: (s.start - root.hour * 3600) / 3600 * track.width
                            width: Math.max(2, (s.end - s.start) / 3600 * track.width)
                            height: track.height
                            color: Usage.categoryColour(Usage.categoryOf(s.id))
                            opacity: timeline.hovered < 0 || timeline.hovered === index ? 1 : 0.45

                            Behavior on opacity {
                                Anim {
                                    type: Anim.FastEffects
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: timeline.hovered >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onExited: timeline.hovered = -1
                    onPositionChanged: e => {
                        const at = root.hour * 3600 + e.x / width * 3600;
                        // The stretch under the pointer, or failing that the nearest within a minute
                        let best = -1;
                        let gap = 60;
                        for (let i = 0; i < root.sessions.length; i++) {
                            const s = root.sessions[i];
                            const d = at < s.start ? s.start - at : at > s.end ? at - s.end : 0;
                            if (d <= gap) {
                                gap = d;
                                best = i;
                            }
                        }
                        timeline.hovered = best;
                    }
                    onClicked: {
                        const s = root.sessions[timeline.hovered];
                        if (s && !s.id.startsWith("__")) {
                            root.nState.selectedUsage = s.id;
                            root.nState.openSubPage(1);
                        }
                    }
                }
            }

            // Quarter-hour marks under the strip, each under its own point of it
            Item {
                id: marksRow

                Layout.fillWidth: true
                Layout.topMargin: -Tokens.spacing.small
                implicitHeight: Tokens.font.label.small.pixelSize > 0 ? Tokens.font.label.small.pixelSize * 1.4 : 16

                Repeater {
                    model: 5

                    StyledText {
                        required property int index

                        x: Math.max(0, Math.min(marksRow.width - width, marksRow.width * index / 4 - width / 2))
                        text: index === 4 ? root.clock((root.hour + 1) % 24, 0) : root.clock(root.hour, index * 15)
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                    }
                }
            }

            // What the colours mean, for the kinds of thing in this hour
            Flow {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium
                visible: root.sessions.length > 0

                Repeater {
                    model: {
                        const seen = [];
                        for (const s of root.sessions) {
                            const c = Usage.categoryOf(s.id);
                            if (!seen.includes(c))
                                seen.push(c);
                        }
                        return seen;
                    }

                    Row {
                        required property string modelData

                        spacing: Tokens.spacing.extraSmall

                        StyledRect {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 10
                            implicitHeight: 10
                            radius: 5
                            color: Usage.categoryColour(parent.modelData)
                        }

                        StyledText {
                            text: Usage.categoryName(parent.modelData)
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                        }
                    }
                }
            }
        }

        // The hour in blocks, in order, with their times
        Card {
            visible: root.blocks.length > 0

            StyledText {
                text: Tr.tr("What you did")
                font: Tokens.font.body.medium
            }

            Repeater {
                model: Math.min(root.blocks.length, root.showAllBlocks ? 60 : 6)

                SessionRow {
                    required property int index

                    session: root.blocks[index] ?? null
                }
            }

            TextButton {
                Layout.alignment: Qt.AlignHCenter
                visible: root.blocks.length > 6
                type: TextButton.Text
                text: root.showAllBlocks ? Tr.tr("Show less") : Tr.tr("Show all %1").arg(root.blocks.length)
                onClicked: root.showAllBlocks = !root.showAllBlocks
            }
        }

        // On what
        Card {
            SegmentedButtons {
                Layout.alignment: Qt.AlignHCenter
                value: root.view
                options: [
                    {
                        text: Tr.tr("Apps"),
                        value: "apps"
                    },
                    {
                        text: Tr.tr("Websites"),
                        value: "sites"
                    },
                    {
                        text: Tr.tr("Categories"),
                        value: "categories"
                    }
                ]
                onPicked: v => root.view = v
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.listed.length === 0
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("Nothing recorded in this hour")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }

            Repeater {
                model: Math.min(root.listed.length, 20)

                AppRow {
                    required property int index
                    readonly property var modelData: root.listed[index] ?? {
                        id: "",
                        value: 0
                    }

                    Layout.fillWidth: true
                    appId: root.view === "categories" ? "" : modelData.id
                    label: root.view === "categories" ? Usage.categoryName(modelData.id) : Usage.nameOf(modelData.id)
                    symbol: root.view === "categories" ? Usage.categoryIcon(modelData.id) : Usage.symbolOf(modelData.id)
                    fraction: modelData.value / Math.max(1, root.listed[0]?.value ?? 1)
                    detail: `${Usage.duration(modelData.value)} · ${Math.round(modelData.value / Math.max(1, root.totalSecs) * 100)}%`
                    clickable: root.view !== "categories" && !modelData.id.startsWith("__")
                    onActivated: {
                        root.nState.selectedUsage = modelData.id;
                        root.nState.openSubPage(1);
                    }
                }
            }
        }
    }

    // One block: its times, what it was and for how long - one app or site, which opens its page, or
    // a stretch of switching between several, shown by their icons together
    component SessionRow: Item {
        id: sessionRow

        property var session
        readonly property bool mixed: session?.mixed ?? false
        readonly property string sid: session?.id ?? ""
        readonly property var ids: session?.ids ?? []

        Layout.fillWidth: true
        implicitHeight: sessionLayout.implicitHeight + Tokens.padding.small * 2

        StateLayer {
            anchors.fill: parent
            anchors.leftMargin: -Tokens.padding.small
            anchors.rightMargin: -Tokens.padding.small
            radius: Tokens.rounding.medium
            disabled: sessionRow.mixed || sessionRow.sid.startsWith("__")
            onClicked: {
                root.nState.selectedUsage = sessionRow.sid;
                root.nState.openSubPage(1);
            }
        }

        RowLayout {
            id: sessionLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.preferredWidth: 104
                text: sessionRow.session ? `${Usage.clock(sessionRow.session.start)} – ${Usage.clock(sessionRow.session.end)}` : ""
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
            }

            // The kind of thing it was; a mix of several is in the plain outline colour
            StyledRect {
                implicitWidth: 4
                implicitHeight: 28
                radius: 2
                color: sessionRow.mixed ? Colours.palette.m3outlineVariant : Usage.categoryColour(Usage.categoryOf(sessionRow.sid))
            }

            // Its icon, or up to three of a mix's, overlapping
            Item {
                implicitWidth: 24 + Math.max(0, Math.min(3, sessionRow.ids.length) - 1) * 14
                implicitHeight: 24

                Repeater {
                    model: Math.min(3, sessionRow.ids.length)

                    Item {
                        id: iconSlot

                        required property int index
                        readonly property string iid: sessionRow.ids[index] ?? ""

                        x: index * 14
                        z: 3 - index
                        width: 24
                        height: 24

                        IconImage {
                            id: sessionIcon

                            anchors.fill: parent
                            visible: source.toString() !== ""
                            asynchronous: true
                            source: iconSlot.iid ? Usage.iconSource(iconSlot.iid) : ""
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            visible: !sessionIcon.visible
                            text: Usage.symbolOf(iconSlot.iid)
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.icon.medium
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!sessionRow.mixed)
                            return Usage.nameOf(sessionRow.sid);
                        const names = sessionRow.ids.slice(0, 3).map(i => Usage.nameOf(i));
                        const more = sessionRow.ids.length - names.length;
                        if (more > 0)
                            return Tr.tr("%1 and %2 more").arg(names.join(", ")).arg(more);
                        return names.length > 1 ? Tr.tr("%1 and %2").arg(names.slice(0, -1).join(", ")).arg(names[names.length - 1]) : names[0];
                    }
                    elide: Text.ElideRight
                    font: Tokens.font.body.small
                }

                // A mix says how much it hopped about; a website says which browser it was in
                StyledText {
                    Layout.fillWidth: true
                    visible: sessionRow.mixed || Usage.isSite(sessionRow.sid)
                    text: sessionRow.mixed ? Tr.tr("Switching around · %1 switches").arg(sessionRow.session?.switches ?? 0) : Usage.nameOf(sessionRow.session?.app ?? "")
                    elide: Text.ElideRight
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }

            StyledText {
                text: sessionRow.session ? Usage.duration(sessionRow.session.end - sessionRow.session.start) : ""
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
            }
        }
    }

    component Card: StyledRect {
        default property alias content: cardLayout.data

        Layout.fillWidth: true
        implicitHeight: cardLayout.implicitHeight + Tokens.padding.large * 2
        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.extraLarge

        ColumnLayout {
            id: cardLayout

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.large
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.medium
        }
    }

    component Stat: ColumnLayout {
        property string value
        property string label

        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        Layout.preferredWidth: 1
        spacing: 0

        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: parent.value
            font: Tokens.font.title.small
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: parent.label
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
        }
    }
}
