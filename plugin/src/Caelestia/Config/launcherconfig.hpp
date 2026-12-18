#pragma once

#include <qstring.h>
#include <qstringlist.h>
#include <qvariantlist.h>

#include "settings/objectnode.hpp"
#include "util/i18n.hpp"
#include "common.hpp"
#include "enums.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;
using settings::vmap;
using util::i18n::mark;
using util::i18n::markCtx;

class LauncherUseFuzzy : public settings::ObjectNode {
    CONFIG_NODE(LauncherUseFuzzy, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, apps, false)
    CONFIG_GLOBAL_PROPERTY(bool, actions, false)
    CONFIG_GLOBAL_PROPERTY(bool, wallpapers, false)
};

// One command offered in the launcher when its action prefix is typed. A list node rather than a bare
// QVariantList so the add, remove and reorder controls in Nexus can use insert(), at() and move().
class LauncherAction : public settings::ObjectNode {
    CONFIG_NODE(LauncherAction, settings::ObjectNode)

    CONFIG_PROPERTY(QString, name, {})
    CONFIG_PROPERTY(QString, description, {})
    CONFIG_PROPERTY(QString, icon, u"help_outline"_s)
    // The command and its arguments, run as-is. A custom command added from Nexus runs through sh -c
    CONFIG_PROPERTY(QStringList, command, {})
    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(bool, dangerous, false)
};
CONFIG_LIST_TYPE(LauncherAction, LauncherActionList)

class LauncherConfig : public settings::ObjectNode {
    CONFIG_NODE(LauncherConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_ENUM_PROPERTY(PanelEdge, edge, PanelEdge::Bottom)
    CONFIG_ENUM_PROPERTY(PanelAlign, align, PanelAlign::Center)
    CONFIG_PROPERTY(bool, showOnHover, false)
    CONFIG_PROPERTY(int, maxShown, 7)
    CONFIG_PROPERTY(int, maxWallpapers, 9)
    CONFIG_GLOBAL_PROPERTY(QString, specialPrefix, u"@"_s)
    CONFIG_GLOBAL_PROPERTY(QString, actionPrefix, u">"_s)
    CONFIG_GLOBAL_PROPERTY(bool, enableDangerousActions, false)
    // AI search (">ai "): the service to ask, its key and model, and an endpoint
    // override for OpenAI-compatible ones. The provider ids and their defaults live
    // in modules/launcher/services/Ai.qml
    CONFIG_GLOBAL_PROPERTY(bool, enableAiSearch, false)
    // Clipboard history (">clip " or shortcut): off by default until opted in
    CONFIG_GLOBAL_PROPERTY(bool, enableClipboard, false)
    CONFIG_GLOBAL_PROPERTY(int, clipboardMaxItems, 100)
    // Hours before an unpinned entry is pruned, 0 keeps every entry
    CONFIG_GLOBAL_PROPERTY(int, clipboardExpireHours, 24)
    CONFIG_GLOBAL_PROPERTY(int, clipboardMaxBytes, 524288)
    CONFIG_GLOBAL_PROPERTY(QString, aiProvider, u"gemini"_s)
    CONFIG_GLOBAL_PROPERTY(QString, aiApiKey, u""_s)
    CONFIG_GLOBAL_PROPERTY(QString, aiBaseUrl, u""_s)
    // Empty asks for the provider's own default model
    CONFIG_GLOBAL_PROPERTY(QString, aiModel, u""_s)
    CONFIG_PROPERTY(int, dragThreshold, 50)
    CONFIG_GLOBAL_PROPERTY(bool, vimKeybinds, false)
    CONFIG_GLOBAL_PROPERTY(QStringList, favouriteApps, {})
    CONFIG_GLOBAL_PROPERTY(QStringList, hiddenApps, {})
    CONFIG_SUBOBJECT(LauncherUseFuzzy, useFuzzy)
    CONFIG_GLOBAL_LIST(LauncherActionList, actions,
        DEFAULT_ARG({
            vmap({
                { u"name"_s, markCtx(u"Clipboard"_s, u"launcher action"_s) },
                { u"icon"_s, u"content_paste"_s },
                { u"description"_s, mark(u"Search clipboard history"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"clip"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Emoji"_s, u"launcher action"_s) },
                { u"icon"_s, u"mood"_s },
                { u"description"_s, mark(u"Search emojis and symbols, and copy one"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"emoji"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Calculator"_s, u"launcher action"_s) },
                { u"icon"_s, u"calculate"_s },
                { u"description"_s, mark(u"Do simple maths equations (powered by Qalc)"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"calc"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"AI search"_s, u"launcher action"_s) },
                { u"icon"_s, u"auto_awesome"_s },
                { u"description"_s, mark(u"Ask a question with the configured AI service"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"ai"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Browser"_s, u"launcher action"_s) },
                { u"icon"_s, u"public"_s },
                { u"description"_s, mark(u"Open a link or search the web in your default browser"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"b"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"SSH"_s, u"launcher action"_s) },
                { u"icon"_s, u"terminal"_s },
                { u"description"_s, mark(u"Connect to a configured SSH host"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"ssh"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"GPU mode"_s, u"launcher action"_s) },
                { u"icon"_s, u"developer_board"_s },
                { u"description"_s, mark(u"Switch the graphics mode with Supergfxctl"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"gpu"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"OCR"_s, u"launcher action"_s) },
                { u"icon"_s, u"text_fields"_s },
                { u"description"_s, mark(u"Capture a region and copy detected text"_s) },
                { u"command"_s, QStringList{ u"ocr"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Google Lens"_s, u"launcher action"_s) },
                { u"icon"_s, u"image_search"_s },
                { u"description"_s, mark(u"Search a captured region with Google Lens"_s) },
                { u"command"_s, QStringList{ u"lens"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Colour picker"_s, u"launcher action"_s) },
                { u"icon"_s, u"colorize"_s },
                { u"description"_s, mark(u"Pick a colour from the screen and copy it to the clipboard"_s) },
                { u"command"_s, QStringList{ u"colourpicker"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"QR & barcode scanner"_s, u"launcher action"_s) },
                { u"icon"_s, u"qr_code_scanner"_s },
                { u"description"_s, mark(u"Capture a region and copy the QR code or barcode in it"_s) },
                { u"command"_s, QStringList{ u"qrscan"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Webcam mirror"_s, u"launcher action"_s) },
                { u"icon"_s, u"videocam"_s },
                { u"description"_s, mark(u"Show a live picture from the webcam"_s) },
                { u"command"_s, QStringList{ u"webcam"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Wallpaper"_s, u"launcher action"_s) },
                { u"icon"_s, u"image"_s },
                { u"description"_s, mark(u"Change the current wallpaper"_s) },
                { u"command"_s, QStringList{ u"autocomplete"_s, u"wallpaper"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Random"_s, u"launcher action"_s) },
                { u"icon"_s, u"casino"_s },
                { u"description"_s, mark(u"Switch to a random wallpaper"_s) },
                { u"command"_s, QStringList{ u"caelestia"_s, u"wallpaper"_s, u"-r"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Rearrange widgets"_s, u"launcher action"_s) },
                { u"icon"_s, u"dashboard_customize"_s },
                { u"description"_s, mark(u"Move the desktop widgets around on a snapping grid"_s) },
                { u"command"_s, QStringList{ u"widgets"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Shutdown"_s, u"launcher action"_s) },
                { u"icon"_s, u"power_settings_new"_s },
                { u"description"_s, mark(u"Shutdown the system"_s) },
                { u"command"_s, QStringList{ u"poweroff"_s } },
                { u"dangerous"_s, true },
            }),
            vmap({
                { u"name"_s, markCtx(u"Reboot"_s, u"launcher action"_s) },
                { u"icon"_s, u"cached"_s },
                { u"description"_s, mark(u"Reboot the system"_s) },
                { u"command"_s, QStringList{ u"reboot"_s } },
                { u"dangerous"_s, true },
            }),
            vmap({
                { u"name"_s, markCtx(u"Logout"_s, u"launcher action"_s) },
                { u"icon"_s, u"exit_to_app"_s },
                { u"description"_s, mark(u"Log out of the current session"_s) },
                { u"command"_s, QStringList{ u"logout"_s } },
                { u"dangerous"_s, true },
            }),
            vmap({
                { u"name"_s, markCtx(u"Lock"_s, u"launcher action"_s) },
                { u"icon"_s, u"lock"_s },
                { u"description"_s, mark(u"Lock the current session"_s) },
                { u"command"_s, QStringList{ u"loginctl"_s, u"lock-session"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Sleep"_s, u"launcher action"_s) },
                { u"icon"_s, u"bedtime"_s },
                { u"description"_s, mark(u"Suspend then hibernate"_s) },
                { u"command"_s, QStringList{ u"suspendThenHibernate"_s } },
            }),
            vmap({
                { u"name"_s, markCtx(u"Settings"_s, u"launcher action"_s) },
                { u"icon"_s, u"settings"_s },
                { u"description"_s, mark(u"Configure the shell"_s) },
                { u"command"_s, QStringList{ u"caelestia"_s, u"shell"_s, u"nexus"_s, u"open"_s } },
            }),
        }))
};

} // namespace caelestia::shell::config
