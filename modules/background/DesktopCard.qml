pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Translucent, optionally wallpaper-blurred card with an icon + title header
Item {
    id: root

    // What the card blurs to see through itself. Null in the Add-widget previews, which are not drawn
    // over the wallpaper and so turn `blur` off as well (see WidgetCard.qml)
    property Item wallpaper: null
    property string title
    property string icon

    // NOTE(fork): which of four surfaces the card is drawn as, set per card or left to the desktop's
    // default (background.desktopWidgets.surfaceStyle, see modules/nexus/pages/panels/WidgetsPanel.qml):
    //   "glass"    the original plate: a tinted fill with the wallpaper blurred behind it
    //   "blur"     the blur alone, with only a whisper of plate over it
    //   "frosted"  a milky, more opaque plate that keeps the blur and adds a sheen down from the top
    //   "material" a solid surface: no blur, no tint, and a firmer hairline
    //   "clear"    no surface at all: just the card's content on the wallpaper, with a soft shadow
    //              under the content so it still reads
    // Empty is glass, which is what a preview gets
    property string surfaceStyle: ""

    readonly property string surface: root.surfaceStyle === "" ? "glass" : root.surfaceStyle
    readonly property bool frosted: root.surface === "frosted"
    readonly property bool material: root.surface === "material"
    readonly property bool pureBlur: root.surface === "blur"
    readonly property bool clear: root.surface === "clear"

    // How badly the wallpaper fights the text: light text over a bright wallpaper (or dark over a dark
    // one) reads as 1, a wallpaper that already contrasts with the scheme as 0. Below a third it is fine
    readonly property real clash: Math.max(0, ((Colours.light ? 1 - Colours.wallLuminance : Colours.wallLuminance) - 0.35) / 0.65)
    // The least plate a card keeps for its text to stay readable over that wallpaper. Only lifts a
    // plate that is there at all: an opacity of 0 is asking for bare content and still gets it
    readonly property real legibleFloor: root.clash * (root.pureBlur ? 0.55 : 0.8)
    readonly property real stylePlate: root.clear ? 0 : root.material ? 1 : root.frosted ? Math.max(GlobalConfig.background.desktopWidgets.opacity, 0.55) : root.pureBlur ? GlobalConfig.background.desktopWidgets.opacity * 0.3 : GlobalConfig.background.desktopWidgets.opacity
    property real plateOpacity: root.stylePlate > 0 ? Math.max(root.stylePlate, root.legibleFloor) : 0
    // At 0 the card is its bare content on the wallpaper: the plate, its tint and hairline, the blur
    // behind it and the shadow under it all go away, and only what the widget draws itself is left
    readonly property bool plateVisible: root.plateOpacity > 0
    // Blur, shadow and rounding follow the Power & battery settings as well as the widget's own.
    // "blur" and "frosted" ask for the blur by name, so they keep it where the desktop's own blur
    // toggle is off - asking for a frosted card and getting flat paint would be the toggle winning
    // over the style rather than the two agreeing
    property bool blur: root.wallpaper !== null && root.plateVisible && !root.material && !GameMode.enabled && PowerSaving.blur && (root.pureBlur || root.frosted || GlobalConfig.background.desktopWidgets.blur)
    readonly property color plateColour: root.material ? Colours.palette.m3surfaceContainer : root.frosted ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surface
    property real radius: Tokens.rounding.extraLarge
    property real padding: Tokens.padding.largeIncreased
    default property alias content: col.data

    property point origin: Qt.point(0, 0)
    // Press and hold anywhere on the card that isn't something interactive. Sits under the card's
    // own content, so a hold on a button or a note still belongs to that, and off in the previews
    property bool holdEnabled

    // Emitted once the card has been held down; the desktop drops into rearrange mode on it.
    // Not `held`, which the desktop cards already use for "this is the card being dragged"
    signal longPressed

    // Emitted for a plain click on the card's empty space. A card that acts on a click connects to this;
    // one that doesn't ignores it. A hold is not a click, so rearranging never also activates a card
    signal clicked

    function updateOrigin(): void {
        if (wallpaper)
            origin = mapToItem(wallpaper, 0, 0);
    }

    implicitWidth: 300
    implicitHeight: col.implicitHeight + padding * 2

    onXChanged: updateOrigin()
    onYChanged: updateOrigin()
    onWidthChanged: updateOrigin()
    onHeightChanged: updateOrigin()
    onParentChanged: updateOrigin()
    Component.onCompleted: updateOrigin()

    // A clear card keeps the shadow too, but tight under the content itself: with no plate it is
    // what keeps the text off a busy wallpaper
    layer.enabled: (root.plateVisible || root.clear) && PowerSaving.shadows
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: Colours.palette.m3shadow
        // A light card wants a lighter, softer shadow: the dark one it shares with dark mode made light
        // cards look smudged at the edges rather than lifted
        shadowOpacity: root.clear ? (Colours.light ? 0.35 : 0.6) : (root.material ? 0.25 : 0.35) * (Colours.light ? 0.55 : 1)
        shadowBlur: root.clear ? 0.3 : 0.6
        shadowVerticalOffset: root.clear ? 1 : 4
    }

    Loader {
        anchors.fill: parent
        active: root.blur

        sourceComponent: MultiEffect {
            source: ShaderEffectSource {
                sourceItem: root.wallpaper
                sourceRect: Qt.rect(root.origin.x, root.origin.y, root.width, root.height)
            }
            maskSource: plate
            maskEnabled: true
            blurEnabled: true
            // Frosted keeps a slightly tighter blur than plain blur, so the two read as different
            // amounts of the same effect rather than the same card with a different fill
            blur: root.frosted ? 0.8 : 1
            blurMax: 64
            autoPaddingEnabled: false
        }
    }

    StyledRect {
        id: plate

        anchors.fill: parent
        radius: root.radius
        color: root.plateColour
        opacity: root.plateOpacity
        visible: root.plateVisible
        layer.enabled: root.blur

        // Frosted's sheen: a soft highlight down from the top edge, which is what makes the plate
        // read as glass that has been frosted rather than as a flat fill
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            visible: root.frosted
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.palette.m3onSurface, 0.10)
                }
                GradientStop {
                    position: 0.45
                    color: "transparent"
                }
            }
        }
    }

    // Soft tint + hairline so cards read against any wallpaper. Fades with the plate rather than
    // staying on it, so a nearly transparent card is nearly nothing and a fully transparent one is
    // nothing at all. A material card has no tint to speak of: its own fill is the surface
    StyledRect {
        anchors.fill: parent
        radius: root.radius
        color: Qt.alpha(Colours.palette.m3primary, root.material ? 0 : root.pureBlur ? 0.02 : 0.04)
        border.width: 1
        // In light mode the edge of glass catches the light rather than darkening, so a see-through card
        // gets a bright rim there instead of a grey line (a material one keeps its outline)
        border.color: Colours.light && !root.material ? Qt.rgba(1, 1, 1, 0.6) : Qt.alpha(Colours.palette.m3outlineVariant, root.material ? 0.7 : 0.5)
        opacity: root.plateOpacity
        visible: root.plateVisible
    }

    // Declared before the content, so anything the card puts on top of it - a button, a note, a
    // checkbox - takes the press first and only the card's bare areas reach this
    MouseArea {
        anchors.fill: parent
        enabled: root.holdEnabled
        onPressAndHold: root.longPressed()
        onClicked: root.clicked()
    }

    // NOTE(fork): a card squeezed smaller than its content (resized by hand) shrinks the content to
    // fit rather than cutting it off, so a smaller card is the same card, smaller. It is laid out at
    // its own natural height and scaled about its top middle; the width is left as it is, since
    // widening it to make up for the scale would reflow it and change the very height being fitted.
    // Below `minFitScale` text stops reading, so past that it keeps that size and is cut off at the
    // card's padding instead (a long list, say, simply shows fewer rows)
    readonly property real minFitScale: 0.6
    readonly property real fitScale: {
        const avail = root.height - root.padding * 2;
        const need = col.implicitHeight;
        if (need <= 0 || avail >= need - 1)
            return 1;
        return Math.max(root.minFitScale, avail / need);
    }

    Item {
        id: body

        anchors.fill: parent
        anchors.margins: root.padding
        clip: col.implicitHeight * root.fitScale > height + 1
    }

    ColumnLayout {
        id: col

        parent: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.fitScale < 1 ? implicitHeight : body.height
        transformOrigin: Item.Top
        scale: root.fitScale
        spacing: Tokens.spacing.medium

        RowLayout {
            visible: root.title !== ""
            spacing: Tokens.spacing.small

            MaterialIcon {
                visible: root.icon !== ""
                text: root.icon
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.small
            }

            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: root.title.toUpperCase()
                // The muted variant washes out against a busy or clashing wallpaper, so the header
                // steps up to the full text colour once the wallpaper starts to fight it
                color: root.clash > 0.3 ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.builders.small.letterSpacing(1.5).weight(Font.DemiBold).build()
            }
        }
    }
}
