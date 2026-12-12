#pragma once

#include <qstring.h>
#include <qstringlist.h>
#include <qvariantlist.h>

#include "settings/objectnode.hpp"
#include "util/i18n.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;
using settings::vmap;
using util::i18n::mark;

class GeneralApps : public settings::ObjectNode {
    CONFIG_NODE(GeneralApps, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QStringList, terminal, { u"foot"_s })
    CONFIG_GLOBAL_PROPERTY(QStringList, audio, { u"pwvucontrol"_s })
    CONFIG_GLOBAL_PROPERTY(QStringList, playback, { u"mpv"_s })
    CONFIG_GLOBAL_PROPERTY(QStringList, explorer, { u"thunar"_s })
    // NOTE(fork): what the shell opens web links in (the launcher's >b and >lens, links in
    // notifications). Empty leaves it to the desktop's default browser, through xdg-open
    CONFIG_GLOBAL_PROPERTY(QStringList, browser, {})
};

class GeneralIdle : public settings::ObjectNode {
    CONFIG_NODE(GeneralIdle, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, lockBeforeSleep, true)
    CONFIG_GLOBAL_PROPERTY(bool, inhibitWhenAudio, true)
    CONFIG_GLOBAL_PROPERTY(bool, inhibitWhenCharging, false)
    CONFIG_GLOBAL_PROPERTY(QVariantList, timeouts,
        DEFAULT_ARG({
            vmap({
                { u"timeout"_s, 180 },
                { u"idleAction"_s, u"lock"_s },
            }),
            vmap({
                { u"timeout"_s, 300 },
                { u"idleAction"_s, u"dpms off"_s },
                { u"returnAction"_s, u"dpms on"_s },
            }),
            vmap({
                { u"timeout"_s, 600 },
                { u"idleAction"_s, QStringList{ u"suspendThenHibernate"_s } },
            }),
        }))
};

// NOTE(fork): Battery power management (ported from feat/low-battery-optimization).
// The behavior classes intentionally do NOT share a base class: the settings
// schema only registers properties declared directly on each class, so
// inherited properties would be unknown keys when written.
class GeneralChargingBehavior : public settings::ObjectNode {
    CONFIG_NODE(GeneralChargingBehavior, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QString, setPowerProfile, u"restore"_s)
    CONFIG_GLOBAL_PROPERTY(QString, setRefreshRate, u"restore"_s)
    CONFIG_GLOBAL_PROPERTY(QString, disableAnimations, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableBlur, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableRounding, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableShadows, QString())
};

class GeneralUnpluggedBehavior : public settings::ObjectNode {
    CONFIG_NODE(GeneralUnpluggedBehavior, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QString, setPowerProfile, u"restore"_s)
    CONFIG_GLOBAL_PROPERTY(QString, setRefreshRate, u"restore"_s)
    CONFIG_GLOBAL_PROPERTY(QString, disableAnimations, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableBlur, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableRounding, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableShadows, QString())
    CONFIG_GLOBAL_PROPERTY(bool, evaluateThresholds, true)
};

class GeneralProfileBehavior : public settings::ObjectNode {
    CONFIG_NODE(GeneralProfileBehavior, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QString, setPowerProfile, QString())
    CONFIG_GLOBAL_PROPERTY(QString, setRefreshRate, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableAnimations, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableBlur, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableRounding, QString())
    CONFIG_GLOBAL_PROPERTY(QString, disableShadows, QString())
};

class GeneralProfileBehaviors : public settings::ObjectNode {
    CONFIG_NODE(GeneralProfileBehaviors, settings::ObjectNode)

    CONFIG_GLOBAL_SUBOBJECT(GeneralProfileBehavior, powerSaver)
    CONFIG_GLOBAL_SUBOBJECT(GeneralProfileBehavior, balanced)
    CONFIG_GLOBAL_SUBOBJECT(GeneralProfileBehavior, performance)
};

// NOTE(fork): at a critical battery level the shell warns, then unloads itself to save what is left
class GeneralShellShutdown : public settings::ObjectNode {
    CONFIG_NODE(GeneralShellShutdown, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, true)
    // Battery percentage at or below which the countdown starts (while unplugged)
    CONFIG_GLOBAL_PROPERTY(int, level, 5)
    // Seconds between the warning and the shell being unloaded
    CONFIG_GLOBAL_PROPERTY(int, delay, 60)
};

class GeneralPowerManagement : public settings::ObjectNode {
    CONFIG_NODE(GeneralPowerManagement, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // Shell features paused while the Power Saver profile is active
    CONFIG_GLOBAL_PROPERTY(bool, pauseGraphInPowerSaver, true)
    CONFIG_GLOBAL_PROPERTY(bool, pauseVisualisersInPowerSaver, true)
    // NOTE(fork): keep the notch's music visualiser moving on battery, rather than only for the
    // moment after a track changes
    CONFIG_GLOBAL_PROPERTY(bool, notchVisualiserOnBattery, false)
    CONFIG_GLOBAL_PROPERTY(QVariantList, thresholds, {})
    CONFIG_GLOBAL_SUBOBJECT(GeneralShellShutdown, shellShutdown)
    CONFIG_GLOBAL_SUBOBJECT(GeneralChargingBehavior, onCharging)
    CONFIG_GLOBAL_SUBOBJECT(GeneralUnpluggedBehavior, onUnplugged)
    CONFIG_GLOBAL_SUBOBJECT(GeneralProfileBehaviors, profileBehaviors)
};

// NOTE(fork): charge limit. Laptops that support it stop charging at a level written into a sysfs
// file; the shell hides the setting where the firmware has no such file
class GeneralChargeLimit : public settings::ObjectNode {
    CONFIG_NODE(GeneralChargeLimit, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // Percentage the battery stops charging at (100 is a full charge)
    CONFIG_GLOBAL_PROPERTY(int, limit, 80)
};

class GeneralBattery : public settings::ObjectNode {
    CONFIG_NODE(GeneralBattery, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QVariantList, warnLevels,
        DEFAULT_ARG({
            vmap({
                { u"level"_s, 20 },
                { u"title"_s, mark(u"Low battery"_s) },
                { u"message"_s, mark(u"You might want to plug in a charger"_s) },
                { u"icon"_s, u"battery_android_frame_2"_s },
            }),
            vmap({
                { u"level"_s, 10 },
                { u"title"_s, mark(u"Did you see the previous message?"_s) },
                { u"message"_s, mark(u"You should probably plug in a charger <b>now</b>"_s) },
                { u"icon"_s, u"battery_android_frame_1"_s },
            }),
            vmap({
                { u"level"_s, 5 },
                { u"title"_s, mark(u"Critical battery level"_s) },
                { u"message"_s, mark(u"PLUG THE CHARGER RIGHT NOW!!"_s) },
                { u"icon"_s, u"battery_android_alert"_s },
                { u"critical"_s, true },
            }),
        }))
    CONFIG_GLOBAL_PROPERTY(int, criticalLevel, 3)

    CONFIG_GLOBAL_SUBOBJECT(GeneralChargeLimit, chargeLimit)
    CONFIG_GLOBAL_SUBOBJECT(GeneralPowerManagement, powerManagement)
};

// NOTE(fork): screen time (daemons/UsageTracker.qml): off, nothing is recorded at all
class GeneralScreenTime : public settings::ObjectNode {
    CONFIG_NODE(GeneralScreenTime, settings::ObjectNode)

    // NOTE(fork): off unless the Screen time plugin is installed (Nexus -> Plugins), which is this
    CONFIG_GLOBAL_PROPERTY(bool, enabled, false)
    // Also record which websites a Firefox-family browser was on, by domain
    CONFIG_GLOBAL_PROPERTY(bool, websites, true)
};

class GeneralConfig : public settings::ObjectNode {
    CONFIG_NODE(GeneralConfig, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QString, logo, QString())
    CONFIG_GLOBAL_PROPERTY(QString, language, QString())
    CONFIG_PROPERTY(bool, showOverFullscreen, false)
    CONFIG_PROPERTY(qreal, mediaGifSpeedAdjustment, 300)
    CONFIG_PROPERTY(qreal, sessionGifSpeed, 0.7)
    CONFIG_SUBOBJECT(GeneralApps, apps)
    CONFIG_SUBOBJECT(GeneralIdle, idle)
    CONFIG_SUBOBJECT(GeneralBattery, battery)
    CONFIG_SUBOBJECT(GeneralScreenTime, screenTime)
};

} // namespace caelestia::shell::config
