#pragma once

#include <qstandardpaths.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qvariantlist.h>

#include "settings/objectnode.hpp"
#include "common.hpp"
#include "enums.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;
using settings::vmap;

class DesktopClockBackground : public settings::ObjectNode {
    CONFIG_NODE(DesktopClockBackground, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    CONFIG_PROPERTY(qreal, opacity, 0.7)
    CONFIG_PROPERTY(bool, blur, true)
};

class DesktopClockShadow : public settings::ObjectNode {
    CONFIG_NODE(DesktopClockShadow, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(qreal, opacity, 0.7)
    CONFIG_PROPERTY(qreal, blur, 0.4)
};

class DesktopClock : public settings::ObjectNode {
    CONFIG_NODE(DesktopClock, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    CONFIG_PROPERTY(qreal, scale, 1.0)
    CONFIG_PROPERTY(QString, position, u"bottom-right"_s)
    CONFIG_PROPERTY(bool, invertColors, false)
    CONFIG_SUBOBJECT(DesktopClockBackground, background)
    CONFIG_SUBOBJECT(DesktopClockShadow, shadow)
};

class BackgroundVisualiser : public settings::ObjectNode {
    CONFIG_NODE(BackgroundVisualiser, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    CONFIG_PROPERTY(bool, autoHide, true)
    CONFIG_PROPERTY(bool, blur, false)
    CONFIG_PROPERTY(qreal, rounding, 1)
    CONFIG_PROPERTY(qreal, spacing, 1)
    CONFIG_PROPERTY(qreal, centerGap, 0.2)
};

// NOTE(fork): a second, larger spectrum along the bottom edge of the wallpaper, opt-in and
// off by default like the visualiser itself
class BackgroundFloorEqualizer : public settings::ObjectNode {
    CONFIG_NODE(BackgroundFloorEqualizer, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    // "floor" along the bottom edge, or "ceiling" hanging from just under the top bar
    CONFIG_PROPERTY(QString, position, u"floor"_s)
    // "bars", "wave" (filled curve with a slower echo behind it) or "line" (the curve's outline only)
    CONFIG_PROPERTY(QString, style, u"bars"_s)
    // Fade it out while nothing is making a sound, and back in as soon as something does
    CONFIG_PROPERTY(bool, autoHide, true)
    // How tall it reaches, as a multiple of its original height (0.5 - 3)
    CONFIG_PROPERTY(qreal, amplitude, 1.0)
    // How slowly it eases between readings, as a multiple of the original (0 jumps straight to
    // each reading, 2 is twice as slow)
    CONFIG_PROPERTY(qreal, smoothness, 1.0)
    // How a level maps to height: "linear", "log" (decibel-like, lifts quiet detail), "sqrt"
    // (lifts the very quietest levels hardest, background noise included) or "exp" (only strong
    // hits stand out). cava already spaces the bands logarithmically in frequency, so this is
    // the loudness side of it
    CONFIG_PROPERTY(QString, response, u"linear"_s)
    // The bars' ends: "rounded" pills or "square" blocks (the bars style only)
    CONFIG_PROPERTY(QString, barShape, u"rounded"_s)
    // How many bars (or points along the wave) it is drawn with. Resampled from cava's bands, so
    // it can be denser than the other visualisers without changing them. 0 follows
    // services.visualiserBars
    CONFIG_PROPERTY(int, bars, 0)
    // "theme" (the scheme's primary), "gradient" (primary into tertiary across the screen) or
    // "chroma" (the whole hue wheel across the spectrum, slowly turning)
    CONFIG_PROPERTY(QString, colour, u"theme"_s)
    // Fade out while the active workspace has windows on it
    CONFIG_PROPERTY(bool, hideWithWindows, false)
};

class DesktopLyrics : public settings::ObjectNode {
    CONFIG_NODE(DesktopLyrics, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    // Fade out while the active workspace has windows on it
    CONFIG_PROPERTY(bool, hideWithWindows, true)
    // Fade out while audio is paused or stopped
    CONFIG_PROPERTY(bool, autoHide, true)
    // "none" (plain text), "outline" (solid text stroke), or "pill" (translucent capsule)
    CONFIG_PROPERTY(QString, backdrop, u"none"_s)
    // "bottom", "center", or "top"
    CONFIG_PROPERTY(QString, position, u"bottom"_s)
    // "theme" (scheme primary), "light" (bright white), or "dark" (dark ink)
    CONFIG_PROPERTY(QString, colour, u"theme"_s)
    CONFIG_PROPERTY(qreal, scale, 1)
    CONFIG_PROPERTY(qreal, opacity, 1)
    CONFIG_PROPERTY(qreal, backdropOpacity, 0.85)
    CONFIG_PROPERTY(qreal, backdropSize, 1)
};

class DesktopIcons : public settings::ObjectNode {
    CONFIG_NODE(DesktopIcons, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    // Desktop entry ids (e.g. "firefox", "org.kde.dolphin") shown in order
    CONFIG_PROPERTY(QStringList, apps, {})
    CONFIG_PROPERTY(QString, position, u"top-left"_s)
    CONFIG_PROPERTY(int, iconSize, 48)
    CONFIG_PROPERTY(bool, showLabels, true)
    // Fade out while the active workspace has windows on it
    CONFIG_PROPERTY(bool, hideWithWindows, true)
};

class DesktopWidgetEntry : public settings::ObjectNode {
    CONFIG_NODE(DesktopWidgetEntry, settings::ObjectNode)

    CONFIG_PROPERTY(QString, id, {})
    // Which variant of that widget this entry shows, from utils/WidgetCatalog.qml ("month", "compact",
    // ...); empty falls back to the kind's first variant
    CONFIG_PROPERTY(QString, type, {})
    CONFIG_PROPERTY(bool, enabled, true)
    // Cell on the desktop grid, counted from the top. -1 until the widget is placed by hand, when it flows into the
    // default layout
    CONFIG_PROPERTY(int, col, -1)
    CONFIG_PROPERTY(int, row, -1)
    // Whether col counts from the right edge (to the widget's right side) rather than the left, so a widget placed on
    // the right of one screen stays on the right of a wider one
    CONFIG_PROPERTY(bool, right, false)
    // This card's own surface, overriding background.desktopWidgets.surfaceStyle ("glass", "blur", "frosted",
    // "material"); empty follows the default
    CONFIG_PROPERTY(QString, style, {})
    // NOTE(fork): the card's own size in grid cells, stretched or squeezed from its style's by dragging
    // its corner while rearranging; 0 keeps the style's own. Held within bounds round the style's size
    // (WidgetCatalog.boundsFor)
    CONFIG_PROPERTY(int, w, 0)
    CONFIG_PROPERTY(int, h, 0)
    // NOTE(fork): a photo card's own pictures, by path; empty shows the whole photo folder
    // (background.desktopWidgets.photoDir). A single one is shown on its own
    CONFIG_PROPERTY(QStringList, photos, {})
    // How often a photo card moves on to its next picture, in minutes; 0 leaves it where it is
    CONFIG_PROPERTY(int, photoInterval, 0)
};
CONFIG_LIST_TYPE(DesktopWidgetEntry, DesktopWidgetList)

class ProgressEntry : public settings::ObjectNode {
    CONFIG_NODE(ProgressEntry, settings::ObjectNode)

    // A name to show; empty falls back to the mode's own name
    CONFIG_PROPERTY(QString, label, {})
    // "day" and "week" run from the current calendar; "daily" uses end as HH:mm and repeats
    // every day; "weekly" uses end as a weekday with optional HH:mm and repeats every week;
    // "date" and "interval" use the fields below (YYYY-MM-DD or YYYY-MM-DD HH:mm, local time);
    // "yearly" uses end as MM-DD or MM-DD HH:mm and repeats every year
    CONFIG_PROPERTY(QString, mode, u"date"_s)
    // The hours a repeating milestone counts: HH:mm for "day" and "daily", a weekday with an
    // optional HH:mm for "week" and "weekly". Left empty they cover the whole cycle; given, the
    // time between the end and the next start shows as completed instead of starting over at once
    CONFIG_PROPERTY(QString, start, {})
    CONFIG_PROPERTY(QString, end, {})
    CONFIG_PROPERTY(bool, enabled, true)
};
CONFIG_LIST_TYPE(ProgressEntry, ProgressEntryList)

class StockShare : public settings::ObjectNode {
    CONFIG_NODE(StockShare, settings::ObjectNode)

    // Ticker the amount belongs to; a zero amount simply watches the stock
    CONFIG_PROPERTY(QString, symbol, {})
    CONFIG_PROPERTY(qreal, shares, 0.0)
};
CONFIG_LIST_TYPE(StockShare, StockShareList)

class DesktopWidgets : public settings::ObjectNode {
    CONFIG_NODE(DesktopWidgets, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    CONFIG_PROPERTY(QString, position, u"top-right"_s)
    // Number of columns in the widget grid; the widgets flow into it in the order given below
    CONFIG_PROPERTY(int, columns, 2)
    // Which widgets show and where. Empty by default: widgets are picked one at a time, kind first and then
    // variant, from Settings › Panels › Widgets › Add widget. Kinds are listed in utils/WidgetCatalog.qml
    CONFIG_LIST(DesktopWidgetList, entries, DEFAULT_ARG({}))
    CONFIG_PROPERTY(bool, hideWithWindows, true)
    // GitHub user whose contributions the contributions card shows
    CONFIG_PROPERTY(QString, githubUser, {})
    // Yahoo Finance tickers shown by the stocks card, in display order
    CONFIG_PROPERTY(QStringList, stockSymbols, DEFAULT_ARG({ u"AAPL"_s, u"MSFT"_s, u"NVDA"_s }))
    // How many shares of each ticker are held. Symbols with no entry here are watchlist-only
    CONFIG_LIST(StockShareList, stockShares, DEFAULT_ARG({}))
    // "relative" shows the quote price in the stocks card; "holdings" shows the value of the shares
    CONFIG_PROPERTY(QString, stockValueMode, u"relative"_s)
    // How long the spotlight card keeps one stock on its chart before moving to the next (ms)
    CONFIG_PROPERTY(int, stockSpotlightInterval, 60000)
    // Progress card targets. Day and week are always available out of the box; the settings page
    // adds custom dates and intervals to this list
    CONFIG_LIST(ProgressEntryList, progressEntries,
        DEFAULT_ARG({
            vmap({ { u"mode"_s, u"day"_s } }),
            vmap({ { u"mode"_s, u"week"_s } }),
        }))
    // The readings each style of system card shows, in slot order. Ids are from services/WidgetData.qml
    // ("cpu", "ram", "disk", "temp", "gpu", "gputemp"); the two-reading variants show the first two
    CONFIG_PROPERTY(QStringList, systemRingMetrics, DEFAULT_ARG({ u"cpu"_s, u"ram"_s, u"temp"_s }))
    CONFIG_PROPERTY(QStringList, systemBarMetrics, DEFAULT_ARG({ u"cpu"_s, u"ram"_s, u"disk"_s }))
    CONFIG_PROPERTY(QStringList, systemLineMetrics, DEFAULT_ARG({ u"cpu"_s, u"ram"_s, u"disk"_s }))
    // The folder the photo card picks from; the user's pictures unless told otherwise
    CONFIG_PROPERTY(QString, photoDir, QStandardPaths::writableLocation(QStandardPaths::PicturesLocation))
    CONFIG_PROPERTY(qreal, opacity, 0.7)
    CONFIG_PROPERTY(bool, blur, true)
    // NOTE(fork): how the cards are drawn, from modules/background/DesktopCard.qml: "glass" (a tinted plate with the
    // wallpaper blurred behind it), "blur" (the blur alone), "frosted" (a milky, more opaque plate), "clear" (no surface at all) or "material" (a
    // solid surface with no blur). A card can pick its own with the entry's `style`
    CONFIG_PROPERTY(QString, surfaceStyle, u"glass"_s)
};

class BackgroundConfig : public settings::ObjectNode {
    CONFIG_NODE(BackgroundConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(bool, wallpaperEnabled, true)
    CONFIG_ENUM_PROPERTY(WallpaperTransition, wallpaperTransition, WallpaperTransition::Crossfade)
    // NOTE(fork): a wallpaper of its own for each screen. Off, every screen shows the one wallpaper
    // as before; on, a wallpaper picked on a screen is kept for it (services/Wallpapers.qml)
    CONFIG_PROPERTY(bool, perScreenWallpapers, false)
    // NOTE(fork): wallpaper rotation, both off by default. Global only, since a single timer switches
    // the wallpaper for the whole session rather than per monitor. The interval is in milliseconds to
    // match the other update intervals; the page shows it in minutes.
    CONFIG_GLOBAL_PROPERTY(bool, randomWallpaperOnStart, false)
    CONFIG_GLOBAL_PROPERTY(bool, wallpaperCycle, false)
    CONFIG_GLOBAL_PROPERTY(int, wallpaperCycleInterval, 1800000)
    CONFIG_SUBOBJECT(DesktopClock, desktopClock)
    CONFIG_SUBOBJECT(DesktopIcons, desktopIcons)
    CONFIG_SUBOBJECT(DesktopWidgets, desktopWidgets)
    CONFIG_SUBOBJECT(BackgroundVisualiser, visualiser)
    CONFIG_SUBOBJECT(BackgroundFloorEqualizer, floorEqualizer)
    CONFIG_SUBOBJECT(DesktopLyrics, desktopLyrics)
    // NOTE(fork): what the desktop's right-click menu (modules/background/DeskMenu.qml) offers, top to
    // bottom. A divider can be listed any number of times; ones that would sit at either end or next
    // to another are dropped when the menu is built. The entries after the wallpaper one are off by
    // default, there to be switched on from Nexus > Panels > Right-click menu
    CONFIG_LIST(EntryList, deskMenu,
        DEFAULT_ARG({
            LIST_ENTRY(editDesktop, true),
            LIST_ENTRY(addWidgets, true),
            LIST_ENTRY(splashText, true),
            LIST_ENTRY(divider, true),
            LIST_ENTRY(utilities, true),
            LIST_ENTRY(taskbar, true),
            LIST_ENTRY(dashboard, true),
            LIST_ENTRY(sidebar, true),
            LIST_ENTRY(divider, true),
            LIST_ENTRY(wallpaper, true),
            LIST_ENTRY(randomWallpaper, false),
            LIST_ENTRY(divider, false),
            LIST_ENTRY(screenshot, false),
            LIST_ENTRY(ocr, false),
            LIST_ENTRY(lens, false),
            LIST_ENTRY(colourPicker, false),
            LIST_ENTRY(qrscan, false),
            LIST_ENTRY(webcam, false),
            LIST_ENTRY(divider, false),
            LIST_ENTRY(terminal, false),
            LIST_ENTRY(files, false),
            LIST_ENTRY(launcher, false),
            LIST_ENTRY(clipboard, false),
            LIST_ENTRY(overview, false),
            LIST_ENTRY(nexus, false),
            LIST_ENTRY(customiseMenu, false),
            LIST_ENTRY(divider, false),
            LIST_ENTRY(lock, false),
            LIST_ENTRY(session, false),
        }))
};

} // namespace caelestia::shell::config
