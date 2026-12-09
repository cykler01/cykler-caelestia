pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services
import qs.modules.drawers

MouseArea {
    id: root

    enum Side {
        Top,
        Bottom,
        Left,
        Right
    }

    required property Item attachTo
    property int attachSideX: Menu.Right
    property int attachSideY: Menu.Bottom
    property int thisSideX: Menu.Right
    property int thisSideY: Menu.Top
    property real marginX
    property real marginY

    // thisSideY above is the *preferred* vertical side; if the menu doesn't fit there
    // (e.g. attached to something near the top of the screen with menuOnTop), it opens
    // on the other side instead rather than clipping off-screen.
    readonly property bool preferAbove: thisSideY === Menu.Bottom
    readonly property real itemTopY: {
        watcher.transform;
        return attachTo.mapToItem(parent, 0, 0).y;
    }
    readonly property real itemBottomY: {
        watcher.transform;
        return attachTo.mapToItem(parent, 0, attachTo.height).y;
    }
    readonly property real spaceAbove: itemTopY
    readonly property real spaceBelow: (parent?.height ?? 0) - itemBottomY
    readonly property bool effectiveAbove: preferAbove ? (spaceAbove >= menu.height || spaceBelow < menu.height) : !(spaceBelow >= menu.height || spaceAbove < menu.height)
    readonly property real effectiveMarginY: effectiveAbove === preferAbove ? marginY : -marginY

    property list<MenuItem> items
    property MenuItem active: items[0] ?? null
    property bool expanded
    // Tighter rows and no minimum width, for menus that hang off something small such as a bar icon
    property bool compact
    // Breathing room kept between the menu and the edge of the area it opens in
    readonly property real screenMargin: Tokens.padding.small

    signal itemSelected(item: MenuItem)

    parent: {
        const win = QsWindow.window;
        const contentWin = win as ContentWindow; // If inside the drawer content window, put it inside the interaction wrapper so hover works
        return contentWin ? contentWin.interactionWrapper : (win as QsWindow).contentItem;
    }
    anchors.fill: parent

    enabled: expanded
    hoverEnabled: expanded
    cursorShape: expanded ? Qt.ArrowCursor : undefined
    onClicked: expanded = false

    opacity: expanded ? 1 : 0
    layer.enabled: opacity < 1

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    // NOTE(fork): the menu is reparented into the interaction wrapper, so it outlives whatever it
    // was opened from. When that goes away - a panel closing, a card folded out of sight - the
    // control it hangs off stops being visible (Qt passes a parent's visible down to its
    // children), and the menu goes with it rather than being left on its own over the desktop
    Connections {
        function onVisibleChanged(): void {
            if (!root.attachTo?.visible)
                root.expanded = false;
        }

        target: root.attachTo
    }

    TransformWatcher {
        id: watcher

        a: root.parent
        b: root.attachTo
    }

    Item {
        id: menu

        x: {
            CUtils.dependency(watcher.transform); // mapToItem is not reactive so this forces updates
            const item = root.attachTo;
            let off = root.attachSideX === Menu.Left ? 0 : item.width;
            if (root.thisSideX === Menu.Right)
                off -= width;
            const preferred = item.mapToItem(root.parent, off, 0).x + root.marginX;
            return Math.max(root.screenMargin, Math.min(root.parent.width - width - root.screenMargin, preferred));
        }
        y: {
            CUtils.dependency(watcher.transform); // mapToItem is not reactive so this forces updates
            const item = root.attachTo;
            let off = root.effectiveAbove ? 0 : item.height;
            if (root.effectiveAbove)
                off -= height;
            const preferred = item.mapToItem(root.parent, 0, off).y + root.effectiveMarginY;
            return Math.max(root.screenMargin, Math.min(root.parent.height - height - root.screenMargin, preferred));
        }

        width: Math.min(implicitWidth, root.parent.width - root.screenMargin * 2)
        height: Math.min(implicitHeight, root.parent.height - root.screenMargin * 2)
        implicitWidth: Math.max(root.compact ? 0 : 200, column.implicitWidth + column.anchors.margins * 2)
        implicitHeight: column.implicitHeight + column.anchors.margins * 2

        transform: Scale {
            yScale: root.expanded ? 1 : 0.1
            origin.y: root.effectiveAbove ? menu.height : 0

            Behavior on yScale {
                Anim {}
            }
        }

        // Shadow only. Elevation hides itself when shadows are off in Power & battery, so the menu's
        // own contents sit outside it and keep rendering either way.
        Elevation {
            anchors.fill: parent
            radius: Tokens.rounding.large
            level: 2
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onWheel: e => e.accepted = true
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.large
            color: Colours.palette.m3surfaceContainerLow

            ColumnLayout {
                id: column

                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall
                spacing: 0

                Repeater {
                    id: repeater

                    model: root.items

                    StyledRect {
                        id: item

                        required property int index
                        required property MenuItem modelData
                        readonly property bool active: modelData === root?.active
                        readonly property int itemPadding: root?.compact ? Tokens.padding.small : Tokens.padding.medium

                        Layout.fillWidth: true
                        implicitWidth: menuOptionRow.implicitWidth + itemPadding * 2
                        implicitHeight: menuOptionRow.implicitHeight + itemPadding * 2

                        radius: active ? Tokens.rounding.medium : Tokens.rounding.extraSmall
                        topLeftRadius: index === 0 ? Tokens.rounding.medium : radius
                        topRightRadius: index === 0 ? Tokens.rounding.medium : radius
                        bottomLeftRadius: index === repeater?.count - 1 ? Tokens.rounding.medium : radius
                        bottomRightRadius: index === repeater?.count - 1 ? Tokens.rounding.medium : radius

                        color: Qt.alpha(Colours.palette.m3tertiaryContainer, active ? 1 : 0)

                        Behavior on radius {
                            Anim {}
                        }

                        StateLayer {
                            topLeftRadius: parent.topLeftRadius
                            topRightRadius: parent.topRightRadius
                            bottomLeftRadius: parent.bottomLeftRadius
                            bottomRightRadius: parent.bottomRightRadius

                            color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                            disabled: !root.expanded
                            onClicked: {
                                root.itemSelected(item.modelData);
                                root.active = item.modelData;
                                item.modelData.clicked();
                                root.expanded = false;
                            }
                        }

                        RowLayout {
                            id: menuOptionRow

                            anchors.fill: parent
                            anchors.margins: item.itemPadding
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                Layout.alignment: Qt.AlignVCenter
                                text: item.modelData?.icon ?? ""
                                color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.fillWidth: true
                                text: item.modelData?.text ?? ""
                                color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurface
                            }

                            Loader {
                                asynchronous: true
                                Layout.alignment: Qt.AlignVCenter
                                active: item.modelData?.trailingIcon.length > 0
                                visible: active

                                sourceComponent: MaterialIcon {
                                    text: item.modelData.trailingIcon
                                    color: item.active ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSurfaceVariant
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
