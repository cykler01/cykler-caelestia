#pragma once

#include <qqmlintegration.h>
#include <qqmlparserstatus.h>
#include <qquickattachedpropertypropagator.h>

#include "anim.hpp"
#include "rootnodes.hpp"
#include "scaledsizes.hpp"

namespace caelestia::shell::config {

class Tokens : public QQuickAttachedPropertyPropagator, public QQmlParserStatus {
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT
    QML_UNCREATABLE("")
    QML_ATTACHED(Tokens)

    Q_PROPERTY(QString screen READ screen WRITE inheritScreen NOTIFY sourceChanged)
    Q_PROPERTY(const caelestia::shell::config::AppearanceRounding* rounding READ rounding NOTIFY sourceChanged)
    Q_PROPERTY(const caelestia::shell::config::AppearanceSpacing* spacing READ spacing NOTIFY sourceChanged)
    Q_PROPERTY(const caelestia::shell::config::AppearancePadding* padding READ padding NOTIFY sourceChanged)
    Q_PROPERTY(
        const caelestia::shell::config::AppearanceTransparency* transparency READ transparency NOTIFY sourceChanged)
    Q_PROPERTY(const caelestia::shell::config::ScaledSizes* sizes READ sizes NOTIFY sourceChanged)
    Q_PROPERTY(const caelestia::shell::config::FontTokens* font READ font NOTIFY sourceChanged)
    Q_PROPERTY(const caelestia::shell::config::AnimTokens* anim READ anim CONSTANT)

public:
    explicit Tokens(QObject* parent = nullptr);

    [[nodiscard]] QString screen() const;
    void inheritScreen(const QString& screen);

    [[nodiscard]] const AppearanceRounding* rounding() const;
    [[nodiscard]] const AppearanceSpacing* spacing() const;
    [[nodiscard]] const AppearancePadding* padding() const;
    [[nodiscard]] static const AppearanceTransparency* transparency();

    [[nodiscard]] const ScaledSizes* sizes() const;
    [[nodiscard]] const FontTokens* font() const;
    [[nodiscard]] static const AnimTokens* anim();

    [[nodiscard]] Q_INVOKABLE static caelestia::shell::config::TokensRoot* forScreen(const QString& screen);
    // NOTE(fork): the shell scale a screen is drawn at, and what it would be with appearance.shellScale on auto
    [[nodiscard]] Q_INVOKABLE static qreal shellScaleFor(const QString& screen);
    [[nodiscard]] Q_INVOKABLE static qreal autoShellScaleFor(const QString& screen);

    static Tokens* qmlAttachedProperties(QObject* object);

    void classBegin() override;
    void componentComplete() override;

signals:
    void sourceChanged();

protected:
    void attachedParentChange(
        QQuickAttachedPropertyPropagator* newParent, QQuickAttachedPropertyPropagator* oldParent) override;

private:
    void propagateScreen();

    bool m_complete = false;
    QString m_screen;
    ConfigRoot* m_config = nullptr;
    TokensRoot* m_tokens = nullptr;
    ShellScale* m_shellScale = nullptr;
};

} // namespace caelestia::shell::config
