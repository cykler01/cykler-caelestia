pragma ComponentBehavior: Bound

import "../../utils/widgetgrid.js" as WidgetGrid
import QtQuick
import qs.components

// The root of every desktop widget. Each widget lives in widgets/ as its own file with this as its
// root and reads `variant` to decide which of its styles to draw.
//
// A widget's body must not reach outside its own file, which is what lets the same card render in
// both of the places that want it:
//
//   on the desktop  DesktopWidgets.qml sets `gridHost` to itself, and the card looks up its own grid
//                   cell and drag state and sizes and positions itself from them
//   in the picker   WidgetPreview.qml leaves `gridHost` null and sets `variant` and a width, and the
//                   card lays itself out at its natural height with no grid, blur or shadow
//
// Before this split the cards were inline components of DesktopWidgets.qml reading its `root`
// directly, so nothing could draw one anywhere else - which is why the Add-widget list could only
// offer names and never a preview of what you were adding.
DesktopCard {
    id: root

    // The DesktopWidgets instance this card is placed on, or null while being previewed. Everything
    // grid-shaped is read through it, so a preview simply has none of it
    property var gridHost: null

    // Filled in from the model by the Repeater on the desktop; a preview sets them itself
    required property string widgetId
    required property int entryIndex

    readonly property bool preview: !gridHost

    // The cell this card occupies. Null while previewing, which is what every geometry binding below
    // keys off
    readonly property var slot: gridHost ? gridHost.slotFor(entryIndex) : null

    // Which style to draw, from the catalog (utils/WidgetCatalog.qml). On the desktop it is the
    // entry's `type`; a preview assigns it directly, replacing this binding
    property string variant: slot?.type ?? ""

    readonly property bool held: gridHost ? gridHost.heldIndex === entryIndex : false
    // While rearranging, every move the card makes - landing in its cell, closing up behind a removed
    // card, reflowing round a new one - is a glide rather than a jump. Off outside the mode, so the
    // cards don't fly in as the shell starts or as the screen changes size, and off while it follows
    // the pointer, which has to be immediate
    readonly property bool glides: (gridHost?.editMode ?? false) && gridHost.liftedIndex !== entryIndex
    // NOTE(fork): while a corner of it is dragged, its size eases from cell to cell along with its
    // position, all four on the same quick curve. Only the position used to move smoothly, and on
    // a left or top corner that left the card a cell past its far edge, over its neighbour, until
    // the glide caught up; moving together, the edge not being dragged stays where it is
    readonly property bool sizing: gridHost ? gridHost.resizingIndex === entryIndex : false

    // A card that needs the keyboard says so here rather than writing to the shell: the desktop
    // passes it up to the background surface, and a preview ignores it
    signal keyboardWanted(bool wanted)

    // What the card blurs to see through itself: the desktop's wallpaper when placed, and nothing in a
    // preview, which is what turns the blur off there (see DesktopCard.qml)
    wallpaper: gridHost?.wallpaper ?? null

    // Holding a card is how rearranging is reached without going through the settings. Only on a
    // desktop with nothing over it, and never while already rearranging - the drag handles own the
    // press then (see DesktopWidgets.qml)
    holdEnabled: gridHost?.holdToRearrange ?? false
    onLongPressed: {
        // NOTE(fork): opens the desk editor on its Widgets page
        if (gridHost?.screenState) {
            gridHost.screenState.deskEditPage = "widgets";
            gridHost.screenState.deskEdit = true;
        }
    }

    // NOTE(fork): which surface the card is drawn as, from the entry's own style or the desktop's
    // default (see DesktopCard.qml for the four); a preview gets glass
    surfaceStyle: root.gridHost ? root.gridHost.surfaceStyleFor(root.entryIndex) : ""

    z: held ? 4 : 0
    // Picked up, the card grows a little towards the pointer (see `glides` for the moves after)
    scale: held ? WidgetGrid.liftScale : 1

    Behavior on x {
        enabled: root.glides

        Anim {
            type: root.sizing ? Anim.FastSpatial : Anim.DefaultSpatial
        }
    }

    Behavior on y {
        enabled: root.glides

        Anim {
            type: root.sizing ? Anim.FastSpatial : Anim.DefaultSpatial
        }
    }

    Behavior on width {
        enabled: root.sizing

        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on height {
        enabled: root.sizing

        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on scale {
        enabled: !root.preview

        Anim {
            type: Anim.FastSpatial
        }
    }

    // Geometry is applied through Bindings rather than plain bindings so that a preview, which has no
    // slot to read, is left with whatever size it was given instead of a binding loop on itself. A
    // Binding works its value out even while `when` is false, so the slot is read with a fallback
    // NOTE(fork): tells the grid how tall the card really is, so its handle covers all of it
    function reportHeight(): void {
        if (!root.preview && root.gridHost?.reportHeight)
            root.gridHost.reportHeight(root.entryIndex, root.height);
    }

    onHeightChanged: reportHeight()
    onEntryIndexChanged: reportHeight()

    Binding {
        target: root
        property: "x"
        when: !root.preview
        value: root.held ? root.gridHost.pointer.x - root.gridHost.grab.x : (root.slot?.col ?? 0) * WidgetGrid.unit
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: root
        property: "y"
        when: !root.preview
        value: root.held ? root.gridHost.pointer.y - root.gridHost.grab.y : (root.slot?.row ?? 0) * WidgetGrid.unit
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: root
        property: "width"
        when: !root.preview
        value: (root.slot?.w ?? 0) * WidgetGrid.unit - WidgetGrid.gap
        restoreMode: Binding.RestoreNone
    }

    // Rounded up to the next square: a card whose content needs a little more than its footprint takes
    // a whole extra cell rather than a sliver, which is what keeps the desktop tiling evenly
    Binding {
        target: root
        property: "height"
        when: !root.preview
        // NOTE(fork): unless it has been resized by hand, when it is exactly the size it was given
        value: (root.slot?.sized ? (root.slot?.h ?? 0) : Math.max(root.slot?.h ?? 0, Math.ceil((root.implicitHeight + WidgetGrid.gap) / WidgetGrid.unit))) * WidgetGrid.unit - WidgetGrid.gap
        restoreMode: Binding.RestoreNone
    }
}
