pragma ComponentBehavior: Bound

import "../../../utils/widgetgrid.js" as WidgetGrid
import QtQuick
import qs.utils

// One widget, drawn for real, so the Add-widget picker can show what you are about to put on the
// desktop instead of only naming it.
//
// This is the genuine card from widgets/, not a mock-up of one: it reads the same services and draws
// the same layout, so a preview cannot drift from what actually lands on the desktop. Its data is live
// too - the real forecast, the real month, the real CPU load.
//
// The card is laid out at desktop width and then scaled down to fit, rather than being given the
// preview's width directly: a card squeezed into 150px reflows into something the desktop never shows,
// which would make the preview a liar in exactly the way it is here to prevent.
Item {
    id: root

    // Which widget, and which of its styles: ids from utils/WidgetCatalog.qml
    required property string kind
    required property string variant

    // Cells, taken from the catalog so a preview is the shape the card will actually be
    readonly property int cells: WidgetCatalog.heightFor(root.kind, root.variant)
    readonly property int widthCells: WidgetCatalog.widthFor(root.kind, root.variant)

    // The size the card is built at before scaling: exactly what it gets on the desktop
    readonly property real cardWidth: root.widthCells * WidgetGrid.unit - WidgetGrid.gap
    // NOTE(fork): by the desktop's own rule (WidgetCard.qml): never shorter than the content, rounded
    // up to whole cells. The catalog's height is only where a card starts; one whose content needs
    // more grows on the desktop, and a preview held to the catalog's height clipped that extra off -
    // so a card dragged out of the picker grew a row the moment it was dropped
    readonly property int contentCells: card.item ? Math.ceil((card.item.implicitHeight + WidgetGrid.gap) / WidgetGrid.unit) : 0
    readonly property int effectiveCells: Math.max(root.cells, root.contentCells)
    readonly property real cardHeight: root.effectiveCells * WidgetGrid.unit - WidgetGrid.gap

    // NOTE(fork): never above 1. A card narrower than the tile it is shown in used to be blown up to
    // fill it, which is both a lie about the size it will be on the desktop and a soft, scaled-up
    // picture of text that was laid out at the real size. Given room it is drawn at exactly its own
    // size instead, and only ever scaled down to fit a tile too small for it
    readonly property real scaleFactor: Math.min(1, Math.min(width / root.cardWidth, height / root.cardHeight))

    // So a caller only has to pick a width: the height then keeps the card's real proportions, and a
    // tall widget reads as taller than a short one in the picker just as it will on the desktop
    implicitWidth: root.cardWidth
    implicitHeight: width > 0 ? root.cardHeight * Math.min(1, width / root.cardWidth) : root.cardHeight

    clip: true

    Loader {
        id: card

        // Centred on the preview, then scaled about that same centre
        x: (root.width - root.cardWidth) / 2
        y: (root.height - root.cardHeight) / 2
        width: root.cardWidth
        height: root.cardHeight

        transform: Scale {
            origin.x: card.width / 2
            origin.y: card.height / 2
            xScale: root.scaleFactor
            yScale: root.scaleFactor
        }

        sourceComponent: {
            switch (root.kind) {
            case "calendar":
                return calendarCard;
            case "day":
                return dayCard;
            case "events":
                return eventsCard;
            case "clock":
                return clockCard;
            case "weather":
                return weatherCard;
            case "pomodoro":
                return focusCard;
            case "resources":
                return systemCard;
            case "network":
                return networkCard;
            case "media":
                return mediaCard;
            case "lyrics":
                return lyricsCard;
            case "battery":
                return batteryCard;
            case "claude":
                return claudeCard;
            case "shelf":
                return shelfCard;
            case "builds":
                return buildsCard;
            case "bluetooth":
                return bluetoothCard;
            case "fetch":
                return fetchCard;
            case "visualiser":
                return visualiserCard;
            case "sticky":
                return stickyCard;
            case "photo":
                return photoCard;
            case "github":
                return contributionsCard;
            case "stocks":
                return root.variant === "portfolio" ? portfolioCard : stockCard;
            case "portfolio":
                return portfolioCard;
            case "progress":
                return progressCard;
            case "todo":
                return todoCard;
            case "glance":
                return glanceCard;
            case "search":
                return searchCard;
            case "christmas":
                return christmasCard;
            case "sun":
                return sunCard;
            case "palette":
                return paletteCard;
            case "shortcuts":
                return shortcutsCard;
            case "toggles":
                return togglesCard;
            case "timer":
                return timerCard;
            case "games":
                return gamesCard;
            case "thermal":
                return thermalCard;
            case "phone":
                return phoneCard;
            default:
                return null;
            }
        }
    }

    // Nothing in a preview is clickable: the card is there to be looked at, and the row or tile around
    // it owns the press. Without this a preview's own buttons - the media card's play button, the todo
    // card's checkboxes - would swallow the click that is meant to add the widget
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => mouse.accepted = false
    }

    // Each card below is the real widget, told which style to draw and given no grid host, so it lays
    // itself out at the size above rather than from a cell it does not have
    Component {
        id: calendarCard

        CalendarCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: dayCard

        DayCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: eventsCard

        EventsCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: clockCard

        ClockCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: weatherCard

        WeatherCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: focusCard

        FocusCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: systemCard

        SystemCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: networkCard

        NetworkCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: mediaCard

        MediaCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: lyricsCard

        LyricsCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: shelfCard

        ShelfCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: buildsCard

        BuildsCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: claudeCard

        ClaudeLimitsCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: batteryCard

        BatteryCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: bluetoothCard

        BluetoothBatteryCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: fetchCard

        FetchCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: visualiserCard

        VisualiserCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: stickyCard

        StickyCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: photoCard

        PhotoCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: contributionsCard

        ContributionsCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: stockCard

        StockCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: portfolioCard

        PortfolioCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: progressCard

        ProgressCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: todoCard

        TodoCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: glanceCard

        GlanceCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: searchCard

        SearchCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: christmasCard

        ChristmasCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: sunCard

        SunCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: paletteCard

        PaletteCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: shortcutsCard

        ShortcutsCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: togglesCard

        TogglesCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: timerCard

        TimersCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: gamesCard

        GamesCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: thermalCard

        ThermalCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }

    Component {
        id: phoneCard

        PhoneCard {
            variant: root.variant
            widgetId: root.kind
            entryIndex: -1
        }
    }
}
