#pragma once

#include <qobject.h>
#include <qqmlintegration.h>

namespace caelestia::shell::config {

#define ENUM(Name, ...)                                                                                                \
    namespace Name {                                                                                                   \
                                                                                                                       \
    Q_NAMESPACE                                                                                                        \
    QML_NAMED_ELEMENT(Name)                                                                                            \
                                                                                                                       \
    enum Enum : quint8 {                                                                                               \
        __VA_ARGS__                                                                                                    \
    };                                                                                                                 \
    Q_ENUM_NS(Enum)                                                                                                    \
                                                                                                                       \
    };

ENUM(BarPosition, Left, Right, Top, Bottom)
// Which screen edge a horizontal panel (launcher, dashboard) hangs from, and where along that edge it sits
ENUM(PanelEdge, Top, Bottom)
ENUM(PanelAlign, Start, Center, End)
// Which side edge a panel that opens from the left or right (OSD, session menu, sidebar) comes from
ENUM(PanelSide, Left, Right)
// What resting the pointer in a screen corner does. A corner can only ever do one thing, so this is
// per corner rather than a set of flags. The capture actions run the same scripts as their launcher
// actions. Appended so the existing values keep their numbers in the config file
ENUM(HotCornerAction, None, Overview, Sidebar, Screenshot, Ocr, Lens, ColourPicker, Qr)
// What the QR & barcode scanner plugin does with a code it reads: copy it to the clipboard, or
// open it with the desktop's handler. Appended so the existing values keep their numbers
ENUM(QrScanAction, Copy, Open)
ENUM(BarWorkspaceDisplay, Shapes, Text, Icons)
ENUM(BarWorkspaceCapitalisation, Preserve, Upper, Lower)
// SpicyLyrics is where word timings come from; it is not offered as a preferred backend, since the
// other sources still answer when it has nothing for a track. Appended so the existing values keep
// their numbers in the config file.
ENUM(LyricsBackend, Auto, Local, LRCLIB, NetEase, SpicyLyrics)
ENUM(GpuType, Auto, Nvidia, Generic, None)
ENUM(NotifsFullscreen, On, Off)
// What a notification source rule does with the notifications it matches
ENUM(NotifSourceAction, Allow, Discard, Silence)
ENUM(TemperatureUnit, Auto, Celsius, Fahrenheit, Kelvin)
ENUM(DataUnit, Binary, Decimal)
ENUM(ClockFormat, Auto, TwelveHour, TwentyFourHour)
// How long a checked-off to-do task stays in the list before it is removed by itself
// (modules/launcher/services/Todo.qml)
ENUM(TodoClearAfter, Never, FiveMinutes, OneDay, SevenDays, EndOfWeek)
ENUM(PerfGraphColours, Scheme, Vibrant, Monochrome, Custom)
ENUM(FaceAuthProvider, Howdy, Visage)
ENUM(WallpaperTransition,
    // clang-format off
    ChromaticBloom,
    ColourDistance,
    Crossfade,
    Crosshatch,
    Crosswarp,
    Directional,
    DirectionalWipe,
    FadeColour,
    Glitch,
    GlitchDisplace,
    HeatMelt,
    InkSplash,
    InkwellDrop,
    Iris,
    Morph,
    ParametricGlitch,
    Perlin,
    Pixelate,
    PixelfadeWave,
    PlasmaFlow,
    PolkaDotsCurtain,
    PuzzleRight,
    RandomSquares,
    Smoke,
    SoftWarpFade,
    VoronoiShatter,
    ZoomBlurPull,
    // clang-format on
)

#undef ENUM

} // namespace caelestia::shell::config
