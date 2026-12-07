// sddm-preview — the login theme in a window, without sddm.
//
// sddm-greeter hands a theme five things: sddm (the auth, power and the machine's
// name), userModel, sessionModel, keyboard and config (theme.conf). this stands in
// for all five as root context properties, the way the greeter does, so the theme
// runs unchanged -- singletons such as components/Lock.qml included.
//
// nothing is authenticated. any password logs in; "wrong" is turned away so the
// failure can be filmed too; an empty one is the fingerprint wait, which gives up
// after ten seconds like a reader nobody touched. after a login the greeter starts
// over, ready for another take.
//
//   sddm-preview <theme dir> [--user <name>] [--size WxH] [--fullscreen]
//
// sddm/preview.sh builds and runs it; see there.

#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickView>
#include <QStandardItemModel>
#include <QTimer>
#include <QUrl>

#include <pwd.h>
#include <unistd.h>

class Sddm : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString hostName MEMBER m_host CONSTANT)
    Q_PROPERTY(bool canPowerOff READ yes CONSTANT)
    Q_PROPERTY(bool canReboot READ yes CONSTANT)
    Q_PROPERTY(bool canSuspend READ yes CONSTANT)
    Q_PROPERTY(bool canHibernate READ no CONSTANT)
    Q_PROPERTY(bool canHybridSleep READ no CONSTANT)

public:
    explicit Sddm(const QString& host, QObject* parent = nullptr)
        : QObject(parent)
        , m_host(host) {}

    bool yes() const { return true; }
    bool no() const { return false; }

    Q_INVOKABLE void login(const QString& user, const QString& password, int session) {
        Q_UNUSED(user)
        Q_UNUSED(session)
        if (password.isEmpty()) {
            // the fingerprint path: nobody is touching a reader
            QTimer::singleShot(10000, this, &Sddm::loginFailed);
        } else if (password == QLatin1String("wrong")) {
            QTimer::singleShot(700, this, &Sddm::loginFailed);
        } else {
            QTimer::singleShot(700, this, [this] {
                emit loginSucceeded();
                QTimer::singleShot(3500, this, &Sddm::restart);
            });
        }
    }

    Q_INVOKABLE void powerOff() { qInfo("sddm-preview: power off (ignored)"); }
    Q_INVOKABLE void reboot() { qInfo("sddm-preview: reboot (ignored)"); }
    Q_INVOKABLE void suspend() { qInfo("sddm-preview: suspend (ignored)"); }
    Q_INVOKABLE void hibernate() { qInfo("sddm-preview: hibernate (ignored)"); }
    Q_INVOKABLE void hybridSleep() { qInfo("sddm-preview: hybrid sleep (ignored)"); }

signals:
    void loginFailed();
    void loginSucceeded();
    void informationMessage(const QString& message);
    void restart();

private:
    QString m_host;
};

class UserModel : public QStandardItemModel {
    Q_OBJECT
    Q_PROPERTY(QString lastUser MEMBER m_last CONSTANT)
    Q_PROPERTY(int lastIndex READ zero CONSTANT)
    Q_PROPERTY(bool containsAllUsers READ yes CONSTANT)

public:
    enum Roles { Name = Qt::UserRole + 1, RealName, HomeDir, Icon, NeedsPassword };

    UserModel(const QString& last, QObject* parent = nullptr)
        : QStandardItemModel(parent)
        , m_last(last) {}

    int zero() const { return 0; }
    bool yes() const { return true; }

    void add(const QString& name, const QString& realName, const QString& home, const QString& icon) {
        auto* item = new QStandardItem;
        item->setData(name, Name);
        item->setData(realName, RealName);
        item->setData(home, HomeDir);
        item->setData(icon, Icon);
        item->setData(true, NeedsPassword);
        appendRow(item);
    }

    QHash<int, QByteArray> roleNames() const override {
        return { { Name, "name" }, { RealName, "realName" }, { HomeDir, "homeDir" }, { Icon, "icon" },
            { NeedsPassword, "needsPassword" } };
    }

private:
    QString m_last;
};

class SessionModel : public QStandardItemModel {
    Q_OBJECT
    Q_PROPERTY(int lastIndex READ zero CONSTANT)

public:
    enum Roles { Name = Qt::UserRole + 1, Comment, File };

    using QStandardItemModel::QStandardItemModel;

    int zero() const { return 0; }

    void add(const QString& name, const QString& comment, const QString& file) {
        auto* item = new QStandardItem;
        item->setData(name, Name);
        item->setData(comment, Comment);
        item->setData(file, File);
        appendRow(item);
    }

    QHash<int, QByteArray> roleNames() const override {
        return { { Name, "name" }, { Comment, "comment" }, { File, "file" } };
    }
};

class Keyboard : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool capsLock MEMBER m_caps NOTIFY capsLockChanged)
    Q_PROPERTY(bool numLock MEMBER m_num NOTIFY numLockChanged)
    Q_PROPERTY(int currentLayout MEMBER m_current NOTIFY currentLayoutChanged)
    Q_PROPERTY(QVariantList layouts MEMBER m_layouts CONSTANT)

public:
    explicit Keyboard(const QVariantList& layouts, QObject* parent = nullptr)
        : QObject(parent)
        , m_layouts(layouts) {}

signals:
    void capsLockChanged();
    void numLockChanged();
    void currentLayoutChanged();

private:
    bool m_caps = false;
    bool m_num = true;
    int m_current = 0;
    QVariantList m_layouts;
};

// theme.conf's [General], as sddm hands it over: plain strings. read by hand, since QSettings
// takes the commas in the comments and values as lists
static QVariantMap readConfig(const QString& path) {
    QVariantMap out;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    bool general = false;
    for (const auto& raw : QString::fromUtf8(f.readAll()).split('\n')) {
        const auto line = raw.trimmed();
        if (line.isEmpty() || line.startsWith('#') || line.startsWith(';'))
            continue;
        if (line.startsWith('[')) {
            general = line == QLatin1String("[General]");
            continue;
        }
        const auto at = line.indexOf('=');
        if (general && at > 0)
            out.insert(line.left(at).trimmed(), line.mid(at + 1).trimmed());
    }
    return out;
}

// "us,de" from the session, else just one
static QVariantList readLayouts() {
    QVariantList out;
    const auto env = qEnvironmentVariable("SDDM_PREVIEW_LAYOUTS", QStringLiteral("us"));
    for (const auto& l : env.split(',', Qt::SkipEmptyParts))
        out.append(QVariantMap{ { "shortName", l.trimmed() }, { "longName", l.trimmed().toUpper() } });
    return out;
}

int main(int argc, char* argv[]) {
    // the theme reads sysfs (battery, link state) the way the greeter lets it
    qputenv("QML_XHR_ALLOW_FILE_READ", "1");
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("sddm-preview"));

    const auto args = app.arguments();
    if (args.size() < 2) {
        qWarning("usage: sddm-preview <theme dir> [--user <name>] [--size WxH] [--fullscreen]");
        return 2;
    }
    const QDir theme(args.at(1));
    const QString mainQml = theme.filePath(QStringLiteral("Main.qml"));
    if (!QFile::exists(mainQml)) {
        qWarning("sddm-preview: no Main.qml in %s", qPrintable(theme.path()));
        return 2;
    }

    const passwd* pw = getpwuid(getuid());
    QString user = pw ? QString::fromLocal8Bit(pw->pw_name) : qEnvironmentVariable("USER");
    QSize size(1920, 1080);
    bool fullscreen = false;
    for (int i = 2; i < args.size(); i++) {
        if (args.at(i) == QLatin1String("--user") && i + 1 < args.size())
            user = args.at(++i);
        else if (args.at(i) == QLatin1String("--size") && i + 1 < args.size()) {
            const auto wh = args.at(++i).split('x');
            if (wh.size() == 2)
                size = QSize(wh.at(0).toInt(), wh.at(1).toInt());
        } else if (args.at(i) == QLatin1String("--fullscreen"))
            fullscreen = true;
    }

    const passwd* who = getpwnam(user.toLocal8Bit().constData());
    const QString home = who ? QString::fromLocal8Bit(who->pw_dir) : QDir::homePath();
    const QString realName = who ? QString::fromLocal8Bit(who->pw_gecos).section(',', 0, 0) : QString();
    QString icon;
    for (const auto& f : { QStringLiteral("/.face.icon"), QStringLiteral("/.face") })
        if (QFile::exists(home + f)) {
            icon = home + f;
            break;
        }

    char host[256] = {};
    gethostname(host, sizeof(host) - 1);

    Sddm sddm(QString::fromLocal8Bit(host));
    UserModel users(user);
    users.add(user, realName, home, icon);
    SessionModel sessions;
    sessions.add(QStringLiteral("Hyprland"), QStringLiteral("An intelligent dynamic tiling Wayland compositor"),
        QStringLiteral("hyprland.desktop"));
    Keyboard keyboard(readLayouts());
    const QVariantMap config = readConfig(theme.filePath(QStringLiteral("theme.conf")));

    QQuickView* view = nullptr;
    auto build = [&] {
        // a fresh engine, so singletons like Lock start over with the greeter
        if (view)
            view->deleteLater();
        view = new QQuickView;
        view->setTitle(QStringLiteral("SDDM preview"));
        view->setResizeMode(QQuickView::SizeRootObjectToView);
        auto* ctx = view->engine()->rootContext();
        ctx->setContextProperty(QStringLiteral("sddm"), &sddm);
        ctx->setContextProperty(QStringLiteral("userModel"), &users);
        ctx->setContextProperty(QStringLiteral("sessionModel"), &sessions);
        ctx->setContextProperty(QStringLiteral("keyboard"), &keyboard);
        ctx->setContextProperty(QStringLiteral("config"), config);
        ctx->setContextProperty(QStringLiteral("primaryScreen"), true);
        view->setSource(QUrl::fromLocalFile(mainQml));
        if (view->status() == QQuickView::Error) {
            for (const auto& e : view->errors())
                qWarning("%s", qPrintable(e.toString()));
            QCoreApplication::exit(1);
            return;
        }
        view->resize(size);
        fullscreen ? view->showFullScreen() : view->show();
    };
    QObject::connect(&sddm, &Sddm::restart, &app, build);
    // the view goes before the objects it reads, or its bindings see them vanish on the way out
    QObject::connect(&app, &QCoreApplication::aboutToQuit, [&] { delete view; view = nullptr; });
    build();

    // SDDM_PREVIEW_SHOT=<png>: one frame once the entrance has played, then out. for checking
    // the theme from a script, under QT_QPA_PLATFORM=offscreen
    const auto shot = qEnvironmentVariable("SDDM_PREVIEW_SHOT");
    if (!shot.isEmpty())
        QTimer::singleShot(4000, &app, [&] {
            view->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    return app.exec();
}

#include "main.moc"
