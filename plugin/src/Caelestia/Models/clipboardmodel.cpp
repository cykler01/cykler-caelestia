#include "clipboardmodel.hpp"

#include <algorithm>
#include <qcryptographichash.h>
#include <qdir.h>
#include <qfile.h>
#include <qfiledevice.h>
#include <qregularexpression.h>
#include <qsqldatabase.h>
#include <qsqlquery.h>
#include <qstandardpaths.h>
#include <quuid.h>

namespace caelestia::shell::models {

ClipboardModel::ClipboardModel(QObject* parent)
    : QAbstractListModel(parent)
    , m_dbConnName(QStringLiteral("caelestia_clipboard_%1").arg(QUuid::createUuid().toString(QUuid::Id128)))
    , m_watcherRestartTimer(new QTimer(this))
    , m_tickTimer(new QTimer(this)) {
    initStorage();
    loadFromDb();
    pruneExpired();
    rebuildFiltered();

    m_watcherRestartTimer->setSingleShot(true);
    m_watcherRestartTimer->setInterval(kWatcherRestartMs);
    connect(m_watcherRestartTimer, &QTimer::timeout, this, [this]() {
        if (m_enabled) {
            startWatcher();
        }
    });

    m_tickTimer->setInterval(kTickIntervalMs);
    connect(m_tickTimer, &QTimer::timeout, this, [this]() {
        pruneExpired();
        refreshDynamicRoles();
    });
    m_tickTimer->start();

    if (m_enabled) {
        startWatcher();
    }
}

ClipboardModel::~ClipboardModel() {
    stopWatcher();
    if (QSqlDatabase::contains(m_dbConnName)) {
        QSqlDatabase::removeDatabase(m_dbConnName);
    }
}

int ClipboardModel::rowCount(const QModelIndex& parent) const {
    if (parent.isValid()) {
        return 0;
    }
    return static_cast<int>(m_filteredEntries.size());
}

QVariant ClipboardModel::data(const QModelIndex& index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filteredEntries.size()) {
        return {};
    }

    const Entry& e = m_filteredEntries.at(index.row());
    const qint64 now = QDateTime::currentSecsSinceEpoch();

    switch (role) {
    case IdRole:
        return e.id;
    case PreviewRole:
        return e.preview;
    case MimeTypeRole:
        return e.mimeType;
    case IsImageRole:
        return e.isImage;
    case PinnedRole:
        return e.pinned;
    case CreatedAtRole:
        return e.createdAt;
    case AgeTextRole:
        return formatAge(e.createdAt, now);
    case TtlTextRole:
        if (e.pinned || m_expireHours <= 0) {
            return QString();
        }
        return formatTtl(e.createdAt, now, expireSeconds());
    case FilePathRole:
        return payloadPathFor(e.id);
    default:
        return {};
    }
}

QHash<int, QByteArray> ClipboardModel::roleNames() const {
    return {
        { IdRole, "entryId" },
        { PreviewRole, "preview" },
        { MimeTypeRole, "mimeType" },
        { IsImageRole, "isImage" },
        { PinnedRole, "pinned" },
        { CreatedAtRole, "createdAt" },
        { AgeTextRole, "ageText" },
        { TtlTextRole, "ttlText" },
        { FilePathRole, "filePath" }
    };
}

bool ClipboardModel::enabled() const {
    return m_enabled;
}

void ClipboardModel::setEnabled(bool enabled) {
    if (m_enabled == enabled) {
        return;
    }

    m_enabled = enabled;
    emit enabledChanged();

    if (m_enabled) {
        startWatcher();
        captureNow();
    } else {
        stopWatcher();
    }
}

int ClipboardModel::maxItems() const {
    return m_maxItems;
}

void ClipboardModel::setMaxItems(int maxItems) {
    // Keep a sensible lower bound so history remains usable
    const int clamped = std::max(5, maxItems);
    if (m_maxItems == clamped) {
        return;
    }

    m_maxItems = clamped;
    emit maxItemsChanged();
    trimUnpinnedOverflow();
    rebuildFiltered();
}

int ClipboardModel::expireHours() const {
    return m_expireHours;
}

void ClipboardModel::setExpireHours(int expireHours) {
    // Negative and zero both mean the history is kept until it is cleared by hand
    const int clamped = std::max(0, expireHours);
    if (m_expireHours == clamped) {
        return;
    }

    m_expireHours = clamped;
    emit expireHoursChanged();
    pruneExpired();
    rebuildFiltered();
}

int ClipboardModel::maxBytes() const {
    return m_maxBytes;
}

void ClipboardModel::setMaxBytes(int maxBytes) {
    const int clamped = std::max(1024, maxBytes);
    if (m_maxBytes == clamped) {
        return;
    }

    m_maxBytes = clamped;
    emit maxBytesChanged();
}

QString ClipboardModel::search() const {
    return m_search;
}

void ClipboardModel::setSearch(const QString& search) {
    if (m_search == search) {
        return;
    }

    m_search = search;
    emit searchChanged();
    rebuildFiltered();
}

int ClipboardModel::count() const {
    return static_cast<int>(m_filteredEntries.size());
}

void ClipboardModel::applyStrictPermissions(const QString& path, bool isDir) const {
    // Restrict clipboard payloads and history DB to the owning user only
    QFileDevice::Permissions perms = QFileDevice::ReadOwner | QFileDevice::WriteOwner;
    if (isDir) {
        perms |= QFileDevice::ExeOwner;
    }
    QFile::setPermissions(path, perms);
}

void ClipboardModel::initStorage() {
    const QString base = QStandardPaths::writableLocation(QStandardPaths::StateLocation);
    m_stateDir = QDir(base).filePath(QStringLiteral("caelestia/clipboard"));
    m_itemsDir = QDir(m_stateDir).filePath(QStringLiteral("items"));

    QDir().mkpath(m_itemsDir);
    applyStrictPermissions(QDir(base).filePath(QStringLiteral("caelestia")), true);
    applyStrictPermissions(m_stateDir, true);
    applyStrictPermissions(m_itemsDir, true);

    QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), m_dbConnName);
    db.setDatabaseName(QDir(m_stateDir).filePath(QStringLiteral("history.db")));
    if (!db.open()) {
        return;
    }

    applyStrictPermissions(db.databaseName(), false);

    QSqlQuery createTable(db);
    createTable.exec(
        QStringLiteral("CREATE TABLE IF NOT EXISTS clipboard_entries ("
                       "id TEXT PRIMARY KEY, "
                       "preview TEXT NOT NULL, "
                       "mime_type TEXT NOT NULL, "
                       "is_image INTEGER NOT NULL DEFAULT 0, "
                       "pinned INTEGER NOT NULL DEFAULT 0, "
                       "created_at INTEGER NOT NULL, "
                       "hash BLOB NOT NULL)")
    );

    QSqlQuery createIndex(db);
    createIndex.exec(QStringLiteral("CREATE INDEX IF NOT EXISTS idx_created_at ON clipboard_entries(created_at DESC)"));
}

void ClipboardModel::loadFromDb() {
    m_allEntries.clear();
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    if (!db.isOpen()) {
        return;
    }

    QSqlQuery q(db);
    q.exec(
        QStringLiteral("SELECT id, preview, mime_type, is_image, pinned, created_at, hash "
                       "FROM clipboard_entries ORDER BY pinned DESC, created_at DESC")
    );
    while (q.next()) {
        Entry e {
            q.value(0).toString(),
            q.value(1).toString(),
            q.value(2).toString(),
            q.value(3).toInt() != 0,
            q.value(4).toInt() != 0,
            q.value(5).toLongLong(),
            q.value(6).toByteArray()
        };
        if (QFile::exists(payloadPathFor(e.id))) {
            m_allEntries.append(e);
        }
    }
}

void ClipboardModel::rebuildFiltered() {
    beginResetModel();
    m_filteredEntries.clear();
    const QString needle = m_search.trimmed();
    for (const Entry& e : std::as_const(m_allEntries)) {
        const bool matchesPreview = e.preview.contains(needle, Qt::CaseInsensitive);
        const bool matchesMime = e.mimeType.contains(needle, Qt::CaseInsensitive);
        if (needle.isEmpty() || matchesPreview || matchesMime) {
            m_filteredEntries.append(e);
        }
    }
    endResetModel();
    emit countChanged();
}

void ClipboardModel::refreshDynamicRoles() {
    if (m_filteredEntries.isEmpty()) {
        return;
    }

    const QModelIndex first = index(0, 0);
    const QModelIndex last = index(static_cast<int>(m_filteredEntries.size()) - 1, 0);
    emit dataChanged(first, last, { AgeTextRole, TtlTextRole });
}

void ClipboardModel::startWatcher() {
    if (m_watcher || !m_enabled) {
        return;
    }

    // Use `cat` so wl-paste emits a stdout event on each new clipboard selection
    auto* proc = new QProcess(this);
    m_watcher = proc;
    proc->setProgram(QStringLiteral("wl-paste"));
    proc->setArguments({ QStringLiteral("--watch"), QStringLiteral("cat") });

    connect(proc, &QProcess::readyReadStandardOutput, this, [this, proc]() {
        proc->readAllStandardOutput();
        captureNow();
    });

    auto handleWatcherDown = [this, proc]() {
        if (m_watcher == proc) {
            m_watcher = nullptr;
        }
        proc->deleteLater();
        if (m_enabled && !m_watcherRestartTimer->isActive()) {
            m_watcherRestartTimer->start();
        }
    };

    connect(proc, &QProcess::finished, this, [handleWatcherDown](int, QProcess::ExitStatus) {
        handleWatcherDown();
    });
    connect(proc, &QProcess::errorOccurred, this, [handleWatcherDown](QProcess::ProcessError) {
        handleWatcherDown();
    });

    proc->start();
}

void ClipboardModel::stopWatcher() {
    m_watcherRestartTimer->stop();
    if (!m_watcher) {
        return;
    }

    m_watcher->disconnect();
    m_watcher->kill();
    m_watcher->deleteLater();
    m_watcher = nullptr;
}

void ClipboardModel::captureNow() {
    if (!m_enabled || m_captureInFlight) {
        return;
    }

    m_captureInFlight = true;
    auto* listProc = new QProcess(this);

    connect(listProc, &QProcess::errorOccurred, this, [this, listProc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            m_captureInFlight = false;
            listProc->deleteLater();
        }
    });

    connect(listProc, &QProcess::finished, this, [this, listProc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray rawOut = listProc->readAllStandardOutput();
        listProc->deleteLater();
        m_captureInFlight = false;

        if (!m_enabled || exitStatus != QProcess::NormalExit || exitCode != 0) {
            return;
        }

        const QStringList types = QString::fromUtf8(rawOut).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        QString chosenMime;
        bool isImage = false;

        // Prefer raster images over SVG since SVG is often text/XML
        for (const QString& t : types) {
            const QString tr = t.trimmed();
            if (tr.startsWith(QStringLiteral("image/")) && !tr.contains(QStringLiteral("svg"))) {
                chosenMime = tr;
                isImage = true;
                break;
            }
        }

        if (chosenMime.isEmpty()) {
            for (const QString& t : types) {
                if (t.trimmed().startsWith(QStringLiteral("text/plain"))) {
                    chosenMime = QStringLiteral("text/plain;charset=utf-8");
                    break;
                }
            }
        }

        if (!chosenMime.isEmpty()) {
            fetchPayloadForMime(chosenMime, isImage);
        }
    });

    listProc->start(QStringLiteral("wl-paste"), { QStringLiteral("--list-types") });
}

void ClipboardModel::fetchPayloadForMime(const QString& chosenMime, bool isImage) {
    auto* dataProc = new QProcess(this);

    connect(dataProc, &QProcess::errorOccurred, this, [dataProc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            dataProc->deleteLater();
        }
    });

    connect(dataProc, &QProcess::finished, this, [this, dataProc, chosenMime, isImage](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray bytes = dataProc->readAllStandardOutput();
        dataProc->deleteLater();

        if (!m_enabled || exitStatus != QProcess::NormalExit || exitCode != 0 || bytes.isEmpty() || bytes.size() > m_maxBytes) {
            return;
        }

        const QByteArray hash = QCryptographicHash::hash(bytes, QCryptographicHash::Sha256);
        // Ignore the re-capture triggered when copying an existing entry back to the clipboard
        if (hash == m_ignoreNextHash) {
            m_ignoreNextHash.clear();
            m_lastCapturedHash = hash;
            return;
        }

        if (hash == m_lastCapturedHash) {
            return;
        }

        m_lastCapturedHash = hash;
        storePayload(bytes, hash, chosenMime, isImage);
    });

    dataProc->start(QStringLiteral("wl-paste"), { QStringLiteral("--type"), chosenMime });
}

void ClipboardModel::storePayload(const QByteArray& bytes, const QByteArray& hash, const QString& mimeType, bool isImage) {
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    if (!db.isOpen()) {
        return;
    }

    for (int i = 0; i < m_allEntries.size(); ++i) {
        if (m_allEntries[i].hash == hash) {
            Entry existing = m_allEntries.takeAt(i);
            existing.createdAt = now;
            m_allEntries.prepend(existing);

            QSqlQuery upd(db);
            upd.prepare(QStringLiteral("UPDATE clipboard_entries SET created_at = :ts WHERE id = :id"));
            upd.bindValue(QStringLiteral(":ts"), now);
            upd.bindValue(QStringLiteral(":id"), existing.id);
            upd.exec();
            rebuildFiltered();
            return;
        }
    }

    Entry entry {
        QUuid::createUuid().toString(QUuid::Id128),
        makePreview(bytes, isImage),
        mimeType,
        isImage,
        false,
        now,
        hash
    };

    const QString path = payloadPathFor(entry.id);
    QFile out(path);
    if (!out.open(QIODevice::WriteOnly)) {
        return;
    }
    out.write(bytes);
    out.close();
    applyStrictPermissions(path, false);

    QSqlQuery ins(db);
    ins.prepare(
        QStringLiteral("INSERT INTO clipboard_entries(id, preview, mime_type, is_image, pinned, created_at, hash) "
                       "VALUES(:id, :preview, :mime, :img, 0, :ts, :hash)")
    );
    ins.bindValue(QStringLiteral(":id"), entry.id);
    ins.bindValue(QStringLiteral(":preview"), entry.preview);
    ins.bindValue(QStringLiteral(":mime"), entry.mimeType);
    ins.bindValue(QStringLiteral(":img"), entry.isImage ? 1 : 0);
    ins.bindValue(QStringLiteral(":ts"), entry.createdAt);
    ins.bindValue(QStringLiteral(":hash"), entry.hash);
    if (!ins.exec()) {
        return;
    }

    m_allEntries.prepend(entry);
    trimUnpinnedOverflow();
    rebuildFiltered();
}

void ClipboardModel::trimUnpinnedOverflow() {
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    int unpinnedCount = 0;
    for (const Entry& e : std::as_const(m_allEntries)) {
        if (!e.pinned) {
            ++unpinnedCount;
        }
    }

    for (int i = static_cast<int>(m_allEntries.size()) - 1; i >= 0 && unpinnedCount > m_maxItems; --i) {
        if (!m_allEntries[i].pinned) {
            const QString id = m_allEntries[i].id;
            QFile::remove(payloadPathFor(id));
            if (db.isOpen()) {
                QSqlQuery del(db);
                del.prepare(QStringLiteral("DELETE FROM clipboard_entries WHERE id = :id"));
                del.bindValue(QStringLiteral(":id"), id);
                del.exec();
            }
            m_allEntries.removeAt(i);
            --unpinnedCount;
        }
    }
}

void ClipboardModel::pruneExpired() {
    if (m_expireHours <= 0) {
        return;
    }

    const qint64 cutoff = QDateTime::currentSecsSinceEpoch() - expireSeconds();
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    bool changed = false;

    for (int i = static_cast<int>(m_allEntries.size()) - 1; i >= 0; --i) {
        if (!m_allEntries[i].pinned && m_allEntries[i].createdAt < cutoff) {
            const QString id = m_allEntries[i].id;
            QFile::remove(payloadPathFor(id));
            if (db.isOpen()) {
                QSqlQuery del(db);
                del.prepare(QStringLiteral("DELETE FROM clipboard_entries WHERE id = :id"));
                del.bindValue(QStringLiteral(":id"), id);
                del.exec();
            }
            m_allEntries.removeAt(i);
            changed = true;
        }
    }

    if (changed) {
        rebuildFiltered();
    }
}

void ClipboardModel::copyItem(const QString& id) {
    for (const Entry& e : std::as_const(m_allEntries)) {
        if (e.id == id) {
            QFile f(payloadPathFor(id));
            if (!f.open(QIODevice::ReadOnly)) {
                emit copyFinished(false);
                return;
            }
            const QByteArray bytes = f.readAll();
            f.close();

            m_ignoreNextHash = e.hash;
            auto* copyProc = new QProcess(this);

            connect(copyProc, &QProcess::errorOccurred, this, [this, copyProc](QProcess::ProcessError error) {
                if (error == QProcess::FailedToStart) {
                    m_ignoreNextHash.clear();
                    copyProc->deleteLater();
                    emit copyFinished(false);
                }
            });

            connect(copyProc, &QProcess::finished, this, [this, copyProc](int exitCode, QProcess::ExitStatus exitStatus) {
                copyProc->deleteLater();
                const bool ok = exitStatus == QProcess::NormalExit && exitCode == 0;
                if (!ok) {
                    m_ignoreNextHash.clear();
                }
                emit copyFinished(ok);
            });

            copyProc->setProgram(QStringLiteral("wl-copy"));
            copyProc->setArguments({ QStringLiteral("--type"), e.mimeType });
            connect(copyProc, &QProcess::started, copyProc, [copyProc, bytes]() {
                copyProc->write(bytes);
                copyProc->closeWriteChannel();
            });
            copyProc->start();
            return;
        }
    }
    emit copyFinished(false);
}

void ClipboardModel::togglePin(const QString& id) {
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    for (Entry& e : m_allEntries) {
        if (e.id == id) {
            e.pinned = !e.pinned;
            if (db.isOpen()) {
                QSqlQuery upd(db);
                upd.prepare(QStringLiteral("UPDATE clipboard_entries SET pinned = :p WHERE id = :id"));
                upd.bindValue(QStringLiteral(":p"), e.pinned ? 1 : 0);
                upd.bindValue(QStringLiteral(":id"), id);
                upd.exec();
            }
            std::stable_sort(m_allEntries.begin(), m_allEntries.end(), [](const Entry& a, const Entry& b) {
                if (a.pinned != b.pinned) {
                    return a.pinned > b.pinned;
                }
                return a.createdAt > b.createdAt;
            });
            rebuildFiltered();
            return;
        }
    }
}

void ClipboardModel::removeItem(const QString& id) {
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    for (int i = 0; i < m_allEntries.size(); ++i) {
        if (m_allEntries[i].id == id) {
            QFile::remove(payloadPathFor(id));
            if (db.isOpen()) {
                QSqlQuery del(db);
                del.prepare(QStringLiteral("DELETE FROM clipboard_entries WHERE id = :id"));
                del.bindValue(QStringLiteral(":id"), id);
                del.exec();
            }
            m_allEntries.removeAt(i);
            rebuildFiltered();
            return;
        }
    }
}

void ClipboardModel::clearUnpinned() {
    QSqlDatabase db = QSqlDatabase::database(m_dbConnName, false);
    for (int i = static_cast<int>(m_allEntries.size()) - 1; i >= 0; --i) {
        if (!m_allEntries[i].pinned) {
            const QString id = m_allEntries[i].id;
            QFile::remove(payloadPathFor(id));
            if (db.isOpen()) {
                QSqlQuery del(db);
                del.prepare(QStringLiteral("DELETE FROM clipboard_entries WHERE id = :id"));
                del.bindValue(QStringLiteral(":id"), id);
                del.exec();
            }
            m_allEntries.removeAt(i);
        }
    }
    rebuildFiltered();
}

QString ClipboardModel::payloadPathFor(const QString& id) const {
    return QDir(m_itemsDir).filePath(id);
}

QString ClipboardModel::makePreview(const QByteArray& bytes, bool isImage) {
    if (isImage) {
        return QStringLiteral("Image");
    }

    static const QRegularExpression whitespaceRe(QStringLiteral("[\\r\\n\\t]+"));
    QString text = QString::fromUtf8(bytes).replace(whitespaceRe, QStringLiteral(" ")).trimmed();
    if (text.isEmpty()) {
        return QStringLiteral("Empty");
    }
    if (text.size() > 140) {
        return text.left(137) + QStringLiteral("...");
    }
    return text;
}

QString ClipboardModel::formatAge(qint64 createdAt, qint64 now) {
    const qint64 diff = std::max<qint64>(0, now - createdAt);
    if (diff < 60) {
        return QStringLiteral("%1s").arg(diff);
    }
    if (diff < 3600) {
        return QStringLiteral("%1m").arg(diff / 60);
    }
    if (diff < 86400) {
        return QStringLiteral("%1h").arg(diff / 3600);
    }
    return QStringLiteral("%1d").arg(diff / 86400);
}

QString ClipboardModel::formatTtl(qint64 createdAt, qint64 now, qint64 ttlSeconds) {
    const qint64 rem = std::max<qint64>(0, (createdAt + ttlSeconds) - now);
    if (rem < 3600) {
        return QStringLiteral("%1m left").arg(std::max<qint64>(1, rem / 60));
    }
    if (rem < 86400) {
        return QStringLiteral("%1h left").arg(rem / 3600);
    }
    return QStringLiteral("%1d left").arg(rem / 86400);
}

} // namespace caelestia::shell::models
