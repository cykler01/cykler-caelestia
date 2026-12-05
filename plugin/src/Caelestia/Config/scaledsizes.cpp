#include "scaledsizes.hpp"

#include <algorithm>
#include <qguiapplication.h>
#include <qhash.h>
#include <qmetaobject.h>
#include <qscreen.h>

#include "appearanceconfig.hpp"
#include "common.hpp"
#include "font.hpp"
#include "rootnodes.hpp"

namespace caelestia::shell::config {

ScaledGroup::ScaledGroup(const settings::ObjectNode* source, QObject* parent)
    : QObject(parent)
    , m_source(source) {}

void ScaledGroup::bindSource() {
    const auto* srcMeta = m_source->metaObject();
    const auto* meta = metaObject();
    const auto changed = meta->method(meta->indexOfSignal("changed()"));

    for (int i = srcMeta->propertyOffset(); i < srcMeta->propertyCount(); ++i) {
        const auto prop = srcMeta->property(i);
        if (prop.hasNotifySignal())
            connect(m_source, prop.notifySignal(), this, changed);

        const auto* desc = m_source->schema().get(QString::fromLatin1(prop.name()));
        if (desc && !desc->globalOnly() && meta->indexOfProperty(prop.name()) < 0)
            qCWarning(lcConfig, "%s has no scaled copy of the size token %s; add it to scaledsizes.hpp",
                meta->className(), prop.name());
    }
}

void ScaledGroup::setScale(qreal scale) {
    if (qFuzzyCompare(m_scale, scale))
        return;
    m_scale = scale;
    notifyChanged();
}

ScaledSizes::ScaledSizes(const SizeTokens* source, QObject* parent)
    : QObject(parent)
    , m_bar(new ScaledBar(source->bar(), this))
    , m_dashboard(new ScaledDashboard(source->dashboard(), this))
    , m_launcher(new ScaledLauncher(source->launcher(), this))
    , m_notifs(new ScaledNotifs(source->notifs(), this))
    , m_osd(new ScaledOsd(source->osd(), this))
    , m_session(new ScaledSession(source->session(), this))
    , m_sidebar(new ScaledSidebar(source->sidebar(), this))
    , m_utilities(new ScaledUtilities(source->utilities(), this))
    , m_lock(new ScaledLock(source->lock(), this))
    , m_winfo(new ScaledWInfo(source->winfo(), this))
    , m_nexus(new ScaledNexus(source->nexus(), this)) {}

void ScaledSizes::setScale(qreal scale) {
    for (auto* group : std::initializer_list<ScaledGroup*>{ m_bar, m_dashboard, m_launcher, m_notifs, m_osd, m_session, m_sidebar, m_utilities, m_lock, m_winfo, m_nexus })
        group->setScale(scale);
}

ShellScale* ShellScale::forScreen(const QString& screen) {
    static QHash<QString, ShellScale*> instances;
    auto*& instance = instances[screen];
    if (!instance)
        instance = new ShellScale(screen, QGuiApplication::instance());
    return instance;
}

const ScaledSizes* ShellScale::globalSizes() {
    static auto* const sizes = new ScaledSizes(TokensSingleton::instance()->sizes(), TokensSingleton::instance());
    return sizes;
}

qreal ShellScale::autoFor(const QString& screen) {
    const auto screens = QGuiApplication::screens();
    for (const auto* s : screens) {
        if (s->name() != screen)
            continue;
        // Logical pixels, so a 4K panel at 1.5x counts as the 1440p it is drawn like. The short side, so a
        // portrait screen isn't judged by its length
        const auto size = s->geometry().size();
        const qreal h = qMin(size.width(), size.height());
        return std::clamp(0.85 + (h - 1080.0) / 360.0 * 0.15, 0.85, 1.0);
    }
    return 1;
}

ShellScale::ShellScale(const QString& screen, QObject* parent)
    : QObject(parent)
    , m_screen(screen)
    , m_config(ConfigSingleton::instance()->forScreen(screen))
    , m_sizes(new ScaledSizes(TokensSingleton::instance()->forScreen(screen)->sizes(), this)) {
    connect(m_config->appearance(), &AppearanceConfig::shellScaleChanged, this, &ShellScale::update);
    connect(qGuiApp, &QGuiApplication::screenAdded, this, &ShellScale::trackScreen);
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, &ShellScale::trackScreen);
    trackScreen();
}

qreal ShellScale::scale() const {
    return m_scale;
}

const ScaledSizes* ShellScale::sizes() const {
    return m_sizes;
}

void ShellScale::trackScreen() {
    QScreen* found = nullptr;
    const auto screens = QGuiApplication::screens();
    for (auto* s : screens) {
        if (s->name() == m_screen) {
            found = s;
            break;
        }
    }

    if (found != m_qscreen) {
        if (m_qscreen)
            disconnect(m_qscreen, nullptr, this, nullptr);
        m_qscreen = found;
        if (found)
            connect(found, &QScreen::geometryChanged, this, &ShellScale::update);
    }

    update();
}

void ShellScale::update() {
    const qreal set = m_config->appearance()->shellScale();
    const qreal scale = set > 0 ? std::clamp(set, 0.5, 2.0) : autoFor(m_screen);
    m_scale = scale;

    auto* appearance = m_config->appearance();
    appearance->rounding()->setShellScale(scale);
    appearance->spacing()->setShellScale(scale);
    appearance->padding()->setShellScale(scale);
    m_config->mutableFontTokens()->setShellScale(scale);
    m_sizes->setScale(scale);
}

} // namespace caelestia::shell::config
