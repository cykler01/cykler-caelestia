#pragma once

#include "settings/objectnode.hpp"
#include "common.hpp"

#include <qstring.h>
#include <qstringlist.h>

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;

// NOTE(fork): plugins that only make sense on some hardware. Each one is off unless it is switched
// on in Nexus -> Plugins, so a feature like the GPU switcher is not offered to machines that have
// no supergfxctl to talk to
class PluginsSupergfxctl : public settings::ObjectNode {
    CONFIG_NODE(PluginsSupergfxctl, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
};

// NOTE(fork): snow falling over the wallpaper, settling on the desktop widgets and piling up along
// the bottom of the screen. Purely decorative, so off unless asked for; see modules/background/Snow.qml
class PluginsSnow : public settings::ObjectNode {
    CONFIG_NODE(PluginsSnow, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // How many flakes are in the air at once, per screen
    CONFIG_GLOBAL_PROPERTY(int, amount, 150)
    // How fast they fall, as a multiple of the usual
    CONFIG_GLOBAL_PROPERTY(qreal, speed, 1.0)
    // A steady push sideways: negative blows to the left, positive to the right (-1 - 1)
    CONFIG_GLOBAL_PROPERTY(qreal, wind, 0.0)
    // Whether flakes land and build up on top of the desktop widgets
    CONFIG_GLOBAL_PROPERTY(bool, settle, true)
    // Whether flakes pile up along the bottom edge of the screen
    CONFIG_GLOBAL_PROPERTY(bool, ground, true)
    // Whether snow builds up on the top edges of windows, and falls off them when they move
    CONFIG_GLOBAL_PROPERTY(bool, windows, true)
    // Whether the flakes fall in front of windows rather than behind them
    CONFIG_GLOBAL_PROPERTY(bool, inFront, false)
    // Step the fall every frame, at the screen's full refresh rate, rather than 60 times a second
    // (30 on battery). Smoother, for recording, but costs a good deal more CPU
    CONFIG_GLOBAL_PROPERTY(bool, smooth, false)
};

// NOTE(fork): strings of Christmas lights, along the top of the screen and around Nexus. See
// modules/festive/LightString.qml
class PluginsLights : public settings::ObjectNode {
    CONFIG_NODE(PluginsLights, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // Hang a string along the top edge of every screen
    CONFIG_GLOBAL_PROPERTY(bool, screen, true)
    // Wrap a string around the Nexus settings window
    CONFIG_GLOBAL_PROPERTY(bool, settings, true)
    // "twinkle" (each bulb at its own pace), "chase" (a wave running along) or "steady"
    CONFIG_GLOBAL_PROPERTY(QString, pattern, u"twinkle"_s)
    // "classic" (red, green, gold, blue), "warm" (warm white), "candy" (red and white), "theme" or
    // "custom" (customColours, in order along the string)
    CONFIG_GLOBAL_PROPERTY(QString, colours, u"classic"_s)
    CONFIG_GLOBAL_PROPERTY(QStringList, customColours, (QStringList{ u"#ff3b30"_s, u"#ffcc00"_s, u"#2f8cff"_s }))
    // Space between bulbs, in pixels
    CONFIG_GLOBAL_PROPERTY(int, spacing, 34)
};

// NOTE(fork): a selection box when dragging across the bare desktop. It selects nothing, it is just
// there to fidget with; see modules/background/DragSelect.qml
class PluginsDragSelect : public settings::ObjectNode {
    CONFIG_NODE(PluginsDragSelect, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
};

// NOTE(fork): reads a QR code or barcode out of a part of the screen. Off unless it is switched on,
// since it needs zbarimg (the zbar package) and the launcher action, right-click menu entry, hot
// corner and keybind are all offered by this switch; see assets/qrscan.sh
class PluginsQrScan : public settings::ObjectNode {
    CONFIG_NODE(PluginsQrScan, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // What a code it reads is for: copied to the clipboard, or opened with the desktop's handler
    CONFIG_GLOBAL_ENUM_PROPERTY(QrScanAction, action, QrScanAction::Copy)
};

// NOTE(fork): a live picture from the webcam in a small window over the desktop. Off unless it is
// switched on; the launcher action, right-click menu entry and utilities button all follow that
// switch; see modules/webcam/WebcamWindow.qml
class PluginsWebcam : public settings::ObjectNode {
    CONFIG_NODE(PluginsWebcam, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // Whether the picture is flipped horizontally, the way a mirror shows it
    CONFIG_GLOBAL_PROPERTY(bool, mirror, true)
};

class PluginsConfig : public settings::ObjectNode {
    CONFIG_NODE(PluginsConfig, settings::ObjectNode)

    CONFIG_GLOBAL_SUBOBJECT(PluginsSupergfxctl, supergfxctl)
    CONFIG_GLOBAL_SUBOBJECT(PluginsSnow, snow)
    CONFIG_GLOBAL_SUBOBJECT(PluginsLights, lights)
    CONFIG_GLOBAL_SUBOBJECT(PluginsDragSelect, dragSelect)
    CONFIG_GLOBAL_SUBOBJECT(PluginsQrScan, qrScan)
    CONFIG_GLOBAL_SUBOBJECT(PluginsWebcam, webcam)
};

} // namespace caelestia::shell::config
