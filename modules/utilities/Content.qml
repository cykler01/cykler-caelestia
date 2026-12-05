pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar.popouts as BarPopouts
import qs.modules.utilities.cards

Item {
    id: root

    required property var props
    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts
    required property matrix4x4 deformMatrix

    // Bumped as cards come and go, so the height below is worked out again for them: itemAt() on its own
    // doesn't tell a binding that an item has been created
    property int cardsRevision

    // NOTE(fork): rearranging the cards from the panel. Holding a card anywhere that isn't a button turns this
    // on; the cards then stop taking clicks and can be dragged up and down, and a tap without a drag finishes.
    // Writes go to the same cards.order list the Nexus page edits
    property bool reordering
    property string draggingCard
    // Where the dragged card would land among the other shown cards, which slide aside to make room for it
    property int dragSlot: -1
    // Off for the instant the new order is written, so the cards don't slide back from where they already are
    property bool animateShifts: true

    readonly property real nonAnimHeight: {
        root.cardsRevision;

        let height = 0;
        let shown = 0;
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (!card?.active)
                continue;

            height += card.cardHeight;
            shown++;
        }
        return height + layout.spacing * Math.max(0, shown - 1);
    }

    // The shown cards, top to bottom
    function shownCards(): list<Item> {
        const shown = [];
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (card?.active)
                shown.push(card);
        }
        return shown;
    }

    // Works out the slot the dragged card is over and slides the others out of its way
    function updateShifts(dragged: Item): void {
        const shown = shownCards();
        const others = shown.filter(c => c !== dragged);
        const from = shown.indexOf(dragged);
        const middle = dragged.y + dragged.dragOffset + dragged.height / 2;
        const slot = others.filter(c => c.y + c.height / 2 < middle).length;
        const gap = dragged.height + layout.spacing;

        others.forEach((card, j) => {
            const above = shown.indexOf(card) < from;
            card.shift = above && j >= slot ? gap : !above && j < slot ? -gap : 0;
        });
        dragSlot = slot;
    }

    // Glides the dragged card into its slot, then writes the new order
    function dropCard(dragged: Item): void {
        const shown = shownCards();
        const others = shown.filter(c => c !== dragged);
        if (dragSlot < 0 || shown.length === 0) {
            dragged.dragOffset = 0;
            draggingCard = "";
            return;
        }

        const prev = others[dragSlot - 1];
        const targetY = prev ? prev.y + prev.shift + prev.height + layout.spacing : shown[0].y;
        settle.target = dragged;
        settle.to = targetY - dragged.y;
        settle.restart();
    }

    function commitDrop(dragged: Item): void {
        const shown = shownCards();
        const others = shown.filter(c => c !== dragged);
        const order = Config.utilities.cards.order.values;
        const indexOf = card => order.findIndex(c => c.id === card.cardId);
        const from = indexOf(dragged);

        let to = from;
        if (dragSlot < others.length) {
            const before = indexOf(others[dragSlot]);
            to = from < before ? before - 1 : before;
        } else if (others.length > 0) {
            const last = indexOf(others[others.length - 1]);
            to = from < last ? last : from;
        }

        animateShifts = false;
        if (from >= 0 && to !== from)
            GlobalConfig.utilities.cards.order.move(from, to);
        for (const card of shown) {
            card.shift = 0;
            card.dragOffset = 0;
        }
        draggingCard = "";
        dragSlot = -1;
        Qt.callLater(() => animateShifts = true);
    }

    function cardEnabled(id: string): bool {
        switch (id) {
        case "keepAwake":
            return Config.utilities.cards.keepAwake;
        case "recorder":
            return Config.utilities.cards.recorder;
        case "phoneShare":
            return Config.utilities.cards.phoneShare;
        case "quickToggles":
            return Config.utilities.cards.quickToggles;
        case "appVolumes":
            return Config.utilities.cards.appVolumes;
        }
        return false;
    }

    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight

    NumberAnimation {
        id: settle

        property: "dragOffset"
        duration: Tokens.anim.durations.expressiveFastSpatial
        easing.type: Easing.OutCubic
        onFinished: root.commitDrop(target as Item)
    }

    // Leaves reordering when the panel closes, so it opens back up as plain cards
    Connections {
        function onUtilitiesChanged(): void {
            if (!root.screenState.utilities)
                root.reordering = false;
        }

        target: root.screenState
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.medium

        // The cards, in the order Config.utilities.cards.order gives. A card that is not in the list is not shown
        Repeater {
            id: cards

            model: ScriptModel {
                values: Config.utilities.cards.order.values
            }

            onItemAdded: root.cardsRevision++
            onItemRemoved: root.cardsRevision++

            Loader {
                id: card

                required property var modelData

                readonly property string cardId: modelData.id
                readonly property bool compact: modelData.size === "compact"
                readonly property bool vertical: modelData.size === "vertical"
                // What the card settles at rather than what it is passing through, where it has one
                readonly property real cardHeight: item ? (item.nonAnimHeight ?? item.implicitHeight) : 0
                readonly property bool dragging: root.draggingCard === cardId
                property real dragOffset
                // How far it has slid aside to make room for a card being dragged past it
                property real shift

                Layout.fillWidth: true
                active: root.cardEnabled(cardId)
                visible: active
                // The recorder's menu opens over the cards under it, and a card being dragged goes over everything
                z: dragging ? 3 : cardId === "recorder" ? 1 : 0
                scale: dragging ? 1.03 : root.reordering ? 0.97 : 1
                transform: Translate {
                    y: card.dragOffset + card.shift
                }

                sourceComponent: {
                    switch (cardId) {
                    case "keepAwake":
                        return keepAwakeCard;
                    case "recorder":
                        return recorderCard;
                    case "phoneShare":
                        return phoneShareCard;
                    case "quickToggles":
                        return togglesCard;
                    case "appVolumes":
                        return appVolumesCard;
                    }
                    return null;
                }

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on shift {
                    enabled: root.animateShifts

                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                // Only these have a compact form
                Binding {
                    target: card.item
                    property: "compact"
                    value: card.compact
                    when: card.item && (card.cardId === "keepAwake" || card.cardId === "recorder" || card.cardId === "appVolumes")
                }

                // The app volumes card also has a sideways layout of its own
                Binding {
                    target: card.item
                    property: "vertical"
                    value: card.vertical
                    when: card.item && card.cardId === "appVolumes"
                }

                // Under the card's own content, so it only hears presses on the card itself rather than its
                // buttons, until reordering lifts it over the top to take every press for dragging
                MouseArea {
                    property real startY
                    // A drag still ends in a click when it's let go over the card, which mustn't end reordering
                    property bool moved

                    anchors.fill: parent
                    z: root.reordering ? 2 : -1
                    cursorShape: root.reordering ? (card.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor

                    onPressAndHold: root.reordering = true
                    onPressed: mouse => {
                        startY = mapToItem(root, mouse.x, mouse.y).y;
                        moved = false;
                    }
                    onPositionChanged: mouse => {
                        if (!root.reordering)
                            return;
                        const dy = mapToItem(root, mouse.x, mouse.y).y - startY;
                        if (!card.dragging && Math.abs(dy) > 6) {
                            root.draggingCard = card.cardId;
                            moved = true;
                        }
                        if (card.dragging) {
                            card.dragOffset = dy;
                            root.updateShifts(card);
                        }
                    }
                    onReleased: {
                        if (card.dragging)
                            root.dropCard(card);
                    }
                    onClicked: {
                        if (root.reordering && !moved)
                            root.reordering = false;
                    }
                }

                // Marks the cards as movable while reordering
                StyledRect {
                    anchors.fill: parent
                    z: 1
                    visible: root.reordering
                    color: "transparent"
                    radius: Tokens.rounding.large
                    border.width: card.dragging ? 2 : 1
                    border.color: card.dragging ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
                }
            }
        }
    }

    Component {
        id: keepAwakeCard

        IdleInhibit {
            objectName: "utilitiesKeepAwake"
        }
    }

    Component {
        id: recorderCard

        Record {
            objectName: "utilitiesScreenRecorder"

            props: root.props
            screenState: root.screenState
        }
    }

    Component {
        id: phoneShareCard

        PhoneShare {
            objectName: "utilitiesPhoneShare"

            screenState: root.screenState
        }
    }

    Component {
        id: appVolumesCard

        AppVolumesCard {
            objectName: "utilitiesAppVolumes"
        }
    }

    Component {
        id: togglesCard

        Toggles {
            objectName: "utilitiesQuickToggles"

            screenState: root.screenState
            popouts: root.popouts
        }
    }

    RecordingDeleteModal {
        props: root.props
        deformMatrix: root.deformMatrix
    }
}
