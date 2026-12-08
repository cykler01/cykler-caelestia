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
        return height + root.spacing * Math.max(0, shown - 1);
    }

    // NOTE(fork): the cards are stacked by hand rather than by a ColumnLayout so they can slide about.
    // Holding the bare part of a card (anywhere its own controls don't take the press) picks it up: it
    // follows the pointer up and down, the others slide out of its way, and letting go drops it into
    // the gap and saves the order - the same one Nexus -> Utilities edits
    readonly property real spacing: Tokens.spacing.medium
    property string heldCard
    property string landingCard
    property real grabY
    property real heldY
    property var dragOrder: null
    readonly property bool cardsAnimate: heldCard !== "" || cardSettle.running

    // Which cards there are, in a fixed order, so reordering never rebuilds them
    readonly property string cardKey: Config.utilities.cards.order.values.map(e => e.id).sort().join(",")
    readonly property var cardOrder: dragOrder ?? Config.utilities.cards.order.values.map(e => e.id)
    // NOTE(fork): whether the phone card has nothing to show. A phone waiting to be paired still
    // counts, since pairing happens on the card, and so does a daemon that is not running, since the
    // card is where that is explained
    readonly property bool phoneCardAway: KdeConnect.available && KdeConnect.devices.length === 0 && KdeConnect.unpairedDevices.length === 0

    function cardById(id: string): var {
        root.cardsRevision;
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (card?.cardId === id)
                return card;
        }
        return null;
    }

    // Where each shown card sits, and how tall they all are together
    readonly property var stack: {
        root.cardsRevision;
        const ys = {};
        let y = 0;
        for (const id of root.cardOrder) {
            const card = root.cardById(id);
            if (!card?.active)
                continue;
            ys[id] = y;
            y += card.height + root.spacing;
        }
        return {
            ys: ys,
            height: Math.max(0, y - root.spacing)
        };
    }

    function pickUpCard(id: string, y: real): void {
        root.landingCard = "";
        root.dragOrder = [...root.cardOrder];
        root.heldY = root.stack.ys[id] ?? 0;
        root.grabY = y - root.heldY;
        root.heldCard = id;
    }

    function moveCard(y: real): void {
        const id = root.heldCard;
        const card = root.cardById(id);
        if (!card)
            return;
        root.heldY = Math.max(-12, Math.min(root.stack.height - card.height + 12, y - root.grabY));

        // The held card goes before the first other card whose middle is below its own middle
        const centre = root.heldY + card.height / 2;
        const others = root.dragOrder.filter(o => o !== id);
        let at = others.length;
        let acc = 0;
        for (let i = 0; i < others.length; i++) {
            const other = root.cardById(others[i]);
            if (!other?.active)
                continue;
            if (centre < acc + other.height / 2) {
                at = i;
                break;
            }
            acc += other.height + root.spacing;
        }
        others.splice(at, 0, id);
        if (others.join() !== root.dragOrder.join())
            root.dragOrder = others;
    }

    function dropCard(): void {
        const order = root.dragOrder;
        root.landingCard = root.heldCard;
        cardSettle.restart();
        root.heldCard = "";
        root.dragOrder = null;
        if (!order)
            return;

        const list = GlobalConfig.utilities.cards.order;
        for (let k = 0; k < order.length; k++) {
            for (let j = k; j < list.count; j++) {
                if (list.at(j).id === order[k]) {
                    if (j !== k)
                        list.move(j, k);
                    break;
                }
            }
        }
    }

    Timer {
        id: cardSettle

        interval: 450
    }

    function cardEnabled(id: string): bool {
        // NOTE(fork): the phone card can hide itself while there is no phone, so the panel does not
        // keep a card with nothing in it. Its place in the order is kept, so it comes back where it was
        if (id === "phoneShare" && Config.utilities.cards.phoneShareAutoHide && root.phoneCardAway)
            return false;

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

    implicitWidth: {
        root.cardsRevision;
        let w = 0;
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (card?.active)
                w = Math.max(w, card.implicitWidth);
        }
        return w;
    }
    implicitHeight: stack.height

    Item {
        id: layout

        anchors.fill: parent

        // The cards, in the order Config.utilities.cards.order gives. A card that is not in the list is not shown
        Repeater {
            id: cards

            model: root.cardKey ? root.cardKey.split(",") : []

            onItemAdded: root.cardsRevision++
            onItemRemoved: root.cardsRevision++

            Loader {
                id: card

                required property string modelData

                readonly property string cardId: modelData
                readonly property var entry: Config.utilities.cards.order.values.find(e => e.id === cardId) ?? ({})
                readonly property bool compact: entry.size === "compact"
                // NOTE(fork): short, but with a heading row that opens the rest out
                readonly property bool collapsed: entry.size === "collapsed"
                readonly property bool vertical: entry.size === "vertical"
                // What the card settles at rather than what it is passing through, where it has one
                readonly property real cardHeight: item ? (item.nonAnimHeight ?? item.implicitHeight) : 0
                readonly property bool pickedUp: root.heldCard === cardId
                readonly property bool following: pickedUp

                width: layout.width
                y: following ? root.heldY : (root.stack.ys[cardId] ?? 0)
                active: root.cardEnabled(cardId)
                visible: active
                // The recorder's menu opens over the cards under it
                z: pickedUp ? 3 : root.landingCard === cardId ? 2 : cardId === "recorder" ? 1 : 0
                scale: pickedUp ? 1.03 : 1
                opacity: root.heldCard !== "" && !pickedUp ? 0.85 : 1

                Behavior on y {
                    enabled: root.cardsAnimate && (!card.following || root.landingCard === card.cardId)

                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }

                // Under the card's own content, so it only gets the presses nothing in the card wants
                MouseArea {
                    property bool holding

                    anchors.fill: parent
                    pressAndHoldInterval: 420
                    preventStealing: holding
                    onPressAndHold: e => {
                        holding = true;
                        root.pickUpCard(card.cardId, mapToItem(layout, e.x, e.y).y);
                    }
                    onPositionChanged: e => {
                        if (holding)
                            root.moveCard(mapToItem(layout, e.x, e.y).y);
                    }
                    onReleased: {
                        if (holding) {
                            holding = false;
                            root.dropCard();
                        }
                    }
                    onCanceled: {
                        if (holding) {
                            holding = false;
                            root.dropCard();
                        }
                    }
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

                // Only these have a compact form
                Binding {
                    target: card.item
                    property: "compact"
                    value: card.compact
                    when: card.item && (card.cardId === "keepAwake" || card.cardId === "recorder" || card.cardId === "appVolumes")
                }

                // The recorder's list can also sit shut under its heading
                Binding {
                    target: card.item
                    property: "collapsed"
                    value: card.collapsed
                    when: card.item && card.cardId === "recorder"
                }

                // The app volumes card also has a sideways layout of its own
                Binding {
                    target: card.item
                    property: "vertical"
                    value: card.vertical
                    when: card.item && card.cardId === "appVolumes"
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
