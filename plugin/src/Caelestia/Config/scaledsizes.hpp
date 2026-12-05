#pragma once

#include <qobject.h>
#include <qpointer.h>
#include <qqmlintegration.h>

#include "tokens.hpp"

class QScreen;

namespace caelestia::shell::config {

class ConfigRoot;

// NOTE(fork): the size tokens as the shell reads them through Tokens.sizes - each pixel size multiplied by the
// screen's shell scale (see ShellScale below), so a 1080p screen gets narrower panels to go with its smaller
// fonts and padding. Kept apart from SizeTokens itself so nothing scaled is ever written back to a config file.
// Ratios, height multipliers and angles pass through unscaled.
//
// One class per SizeTokens group, property for property. A size token added to tokens.hpp needs a line here
// as well, or Tokens.sizes won't have it - ScaledGroup warns at startup when the two fall out of step.
class ScaledGroup : public QObject {
    Q_OBJECT

public:
    ScaledGroup(const settings::ObjectNode* source, QObject* parent);

    void setScale(qreal scale);

protected:
    // Wires every change on the source to changed(), and checks this group covers all of its options
    void bindSource();
    virtual void notifyChanged() = 0;

    [[nodiscard]] int px(int value) const { return value > 0 ? qMax(1, qRound(value * m_scale)) : value; }
    [[nodiscard]] qreal px(qreal value) const { return value * m_scale; }

    const settings::ObjectNode* m_source;
    qreal m_scale = 1;
};

#define SCALED_GROUP(Class, Source)                                                                                    \
    Q_OBJECT                                                                                                           \
    QML_ANONYMOUS                                                                                                      \
                                                                                                                       \
public:                                                                                                                \
    Class(const Source* source, QObject* parent)                                                                       \
        : ScaledGroup(source, parent) {                                                                                \
        bindSource();                                                                                                  \
    }                                                                                                                  \
                                                                                                                       \
    Q_SIGNAL void changed();                                                                                           \
                                                                                                                       \
protected:                                                                                                             \
    void notifyChanged() override {                                                                                    \
        emit changed();                                                                                                \
    }                                                                                                                  \
                                                                                                                       \
private:                                                                                                               \
    [[nodiscard]] const Source* src() const {                                                                          \
        return static_cast<const Source*>(m_source);                                                                   \
    }

#define SCALED_PX(name)                                                                                                \
    Q_PROPERTY(int name READ name NOTIFY changed FINAL)                                                                \
                                                                                                                       \
public:                                                                                                                \
    [[nodiscard]] int name() const {                                                                                   \
        return px(src()->name());                                                                                      \
    }                                                                                                                  \
                                                                                                                       \
private:

#define SCALED_PX_REAL(name)                                                                                           \
    Q_PROPERTY(qreal name READ name NOTIFY changed FINAL)                                                              \
                                                                                                                       \
public:                                                                                                                \
    [[nodiscard]] qreal name() const {                                                                                 \
        return px(src()->name());                                                                                      \
    }                                                                                                                  \
                                                                                                                       \
private:

#define SCALED_RAW(Type, name)                                                                                         \
    Q_PROPERTY(Type name READ name NOTIFY changed FINAL)                                                               \
                                                                                                                       \
public:                                                                                                                \
    [[nodiscard]] Type name() const {                                                                                  \
        return src()->name();                                                                                          \
    }                                                                                                                  \
                                                                                                                       \
private:

class ScaledBar : public ScaledGroup {
    SCALED_GROUP(ScaledBar, BarTokens)

    SCALED_PX(innerWidth)
    SCALED_PX(windowPreviewSize)
    SCALED_PX(trayMenuWidth)
    SCALED_PX(batteryWidth)
    SCALED_PX(networkWidth)
    SCALED_PX(audioWidth)
    SCALED_PX(kbLayoutWidth)
};

class ScaledDashboard : public ScaledGroup {
    SCALED_GROUP(ScaledDashboard, DashboardTokens)

    SCALED_PX(tabIndicatorHeight)
    SCALED_PX(tabIndicatorSpacing)
    SCALED_PX(userWidth)
    SCALED_PX(logoSize)
    SCALED_PX(uptimeSize)
    SCALED_PX(dateTimeWidth)
    SCALED_PX(mediaWidth)
    SCALED_RAW(int, mediaProgressSweep)
    SCALED_PX(mediaProgressThickness)
    SCALED_PX(resourceProgressThickness)
    SCALED_PX(weatherWidth)
    SCALED_PX(calendarWidth)
    SCALED_PX(homeMinHeight)
    SCALED_PX(homeClockMinHeight)
    SCALED_PX(homeProfileMinHeight)
    SCALED_PX(homeResourcesMinHeight)
    SCALED_PX(homeMediaMinHeight)
    SCALED_PX(mediaCoverArtSize)
    SCALED_PX(mediaTabWidth)
    SCALED_PX(mediaTabHeight)
    SCALED_PX(mediaSectionWidth)
    SCALED_PX(perfHeroCardWidth)
    SCALED_PX(perfUsageShapeSize)
    SCALED_PX(perfStorageTextWidth)
    SCALED_PX(perfNetworkCardWidth)
    SCALED_PX(perfNetworkCardHeight)
    SCALED_PX(perfBattWidth)
    SCALED_PX(perfBattWidthSingle)
    SCALED_PX(perfBattHeight)
    SCALED_PX(perfPlaceholderWidth)
};

class ScaledLauncher : public ScaledGroup {
    SCALED_GROUP(ScaledLauncher, LauncherTokens)

    SCALED_PX(itemWidth)
    SCALED_PX(itemHeight)
    SCALED_PX(wallpaperWidth)
    SCALED_PX(wallpaperHeight)
};

class ScaledNotifs : public ScaledGroup {
    SCALED_GROUP(ScaledNotifs, NotifsTokens)

    SCALED_PX(width)
    // image is global only: read it from TokenConfig, not per screen
    SCALED_PX(badge)
};

class ScaledOsd : public ScaledGroup {
    SCALED_GROUP(ScaledOsd, OsdTokens)

    SCALED_PX(sliderWidth)
    SCALED_PX(sliderHeight)
};

class ScaledSession : public ScaledGroup {
    SCALED_GROUP(ScaledSession, SessionTokens)

    SCALED_PX(button)
};

class ScaledSidebar : public ScaledGroup {
    SCALED_GROUP(ScaledSidebar, SidebarTokens)

    SCALED_PX(width)
};

class ScaledUtilities : public ScaledGroup {
    SCALED_GROUP(ScaledUtilities, UtilitiesTokens)

    SCALED_PX(width)
    SCALED_PX(toastWidth)
};

class ScaledLock : public ScaledGroup {
    SCALED_GROUP(ScaledLock, LockTokens)

    SCALED_RAW(qreal, heightMult)
    SCALED_RAW(qreal, ratio)
    SCALED_PX(centerWidth)
    SCALED_PX(showWeatherDetailsHeight)
    SCALED_PX(showForecastHeight)
    SCALED_PX(forecastItemWidth)
    SCALED_PX(largeLogoWidth)
    SCALED_PX(largeFontWidth)
    SCALED_PX(fetch4LinesHeight)
    SCALED_PX(fetch3LinesHeight)
    SCALED_PX(showColourBoxRowHeight)
};

class ScaledWInfo : public ScaledGroup {
    SCALED_GROUP(ScaledWInfo, WInfoTokens)

    SCALED_RAW(qreal, heightMult)
    SCALED_PX_REAL(detailsWidth)
};

class ScaledNexus : public ScaledGroup {
    SCALED_GROUP(ScaledNexus, NexusTokens)

    SCALED_RAW(qreal, heightMult)
    SCALED_RAW(qreal, ratio)
    SCALED_PX(minWidth)
    SCALED_PX(minHeight)
    SCALED_PX(maxNavWidth)
    SCALED_PX(maxContentWidth)
    SCALED_PX(popupWidth)
    SCALED_PX(minPopupHeight)
    SCALED_PX(maxPopupHeight)
    SCALED_PX(networkShowEthDetailWidth)
    SCALED_PX(networkShowVpnDetailWidth)
    SCALED_PX(maxDialogWidth)
    SCALED_PX(maxDialogHeight)
    SCALED_PX(textFieldWidth)
    SCALED_PX(smallTextFieldWidth)
};

#undef SCALED_GROUP
#undef SCALED_PX
#undef SCALED_PX_REAL
#undef SCALED_RAW

class ScaledSizes : public QObject {
    Q_OBJECT
    QML_ANONYMOUS

    Q_PROPERTY(const caelestia::shell::config::ScaledBar* bar READ bar CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledDashboard* dashboard READ dashboard CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledLauncher* launcher READ launcher CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledNotifs* notifs READ notifs CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledOsd* osd READ osd CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledSession* session READ session CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledSidebar* sidebar READ sidebar CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledUtilities* utilities READ utilities CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledLock* lock READ lock CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledWInfo* winfo READ winfo CONSTANT FINAL)
    Q_PROPERTY(const caelestia::shell::config::ScaledNexus* nexus READ nexus CONSTANT FINAL)

public:
    ScaledSizes(const SizeTokens* source, QObject* parent);

    void setScale(qreal scale);

    [[nodiscard]] const ScaledBar* bar() const { return m_bar; }
    [[nodiscard]] const ScaledDashboard* dashboard() const { return m_dashboard; }
    [[nodiscard]] const ScaledLauncher* launcher() const { return m_launcher; }
    [[nodiscard]] const ScaledNotifs* notifs() const { return m_notifs; }
    [[nodiscard]] const ScaledOsd* osd() const { return m_osd; }
    [[nodiscard]] const ScaledSession* session() const { return m_session; }
    [[nodiscard]] const ScaledSidebar* sidebar() const { return m_sidebar; }
    [[nodiscard]] const ScaledUtilities* utilities() const { return m_utilities; }
    [[nodiscard]] const ScaledLock* lock() const { return m_lock; }
    [[nodiscard]] const ScaledWInfo* winfo() const { return m_winfo; }
    [[nodiscard]] const ScaledNexus* nexus() const { return m_nexus; }

private:
    ScaledBar* m_bar;
    ScaledDashboard* m_dashboard;
    ScaledLauncher* m_launcher;
    ScaledNotifs* m_notifs;
    ScaledOsd* m_osd;
    ScaledSession* m_session;
    ScaledSidebar* m_sidebar;
    ScaledUtilities* m_utilities;
    ScaledLock* m_lock;
    ScaledWInfo* m_winfo;
    ScaledNexus* m_nexus;
};

// NOTE(fork): how big the shell is drawn on one screen, and the scaled tokens that go with it. It is
// appearance.shellScale from that screen's config when set, otherwise picked from the screen's logical height:
// 1x from 1440 up, easing down to 0.85x at 1080. The scale is pushed into that screen's padding, spacing,
// rounding and fonts, and into its ScaledSizes.
class ShellScale : public QObject {
    Q_OBJECT

public:
    // One per screen name, made on first use and kept for the life of the shell
    static ShellScale* forScreen(const QString& screen);
    // The unscaled sizes, for Tokens read without a screen
    static const ScaledSizes* globalSizes();
    // What the shell scale would be picked as for this screen with appearance.shellScale left on auto
    static qreal autoFor(const QString& screen);

    [[nodiscard]] qreal scale() const;
    [[nodiscard]] const ScaledSizes* sizes() const;

private:
    ShellScale(const QString& screen, QObject* parent);

    void trackScreen();
    void update();

    QString m_screen;
    ConfigRoot* m_config;
    ScaledSizes* m_sizes;
    QPointer<QScreen> m_qscreen;
    qreal m_scale = 1;
};

} // namespace caelestia::shell::config
