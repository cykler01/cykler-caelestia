#pragma once

#include <qabstractitemmodel.h>
#include <qbytearray.h>
#include <qdatetime.h>
#include <qlist.h>
#include <qobject.h>
#include <qprocess.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qtimer.h>

namespace caelestia::shell::models {

class ClipboardModel : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(int maxItems READ maxItems WRITE setMaxItems NOTIFY maxItemsChanged)
    Q_PROPERTY(int expireHours READ expireHours WRITE setExpireHours NOTIFY expireHoursChanged)
    Q_PROPERTY(int maxBytes READ maxBytes WRITE setMaxBytes NOTIFY maxBytesChanged)
    Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY searchChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles {
        IdRole = Qt::UserRole + 1,
        PreviewRole,
        MimeTypeRole,
        IsImageRole,
        PinnedRole,
        CreatedAtRole,
        AgeTextRole,
        TtlTextRole,
        FilePathRole
    };
    Q_ENUM(Roles)

    explicit ClipboardModel(QObject* parent = nullptr);
    ~ClipboardModel() override;

    int rowCount(const QModelIndex& parent = QModelIndex()) const override;
    QVariant data(const QModelIndex& index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool enabled() const;
    void setEnabled(bool enabled);

    int maxItems() const;
    void setMaxItems(int maxItems);

    int expireHours() const;
    void setExpireHours(int expireHours);

    int maxBytes() const;
    void setMaxBytes(int maxBytes);

    QString search() const;
    void setSearch(const QString& search);

    int count() const;

    Q_INVOKABLE void copyItem(const QString& id);
    Q_INVOKABLE void togglePin(const QString& id);
    Q_INVOKABLE void removeItem(const QString& id);
    Q_INVOKABLE void clearUnpinned();
    Q_INVOKABLE void captureNow();

signals:
    void enabledChanged();
    void maxItemsChanged();
    void expireHoursChanged();
    void maxBytesChanged();
    void searchChanged();
    void countChanged();
    void copyFinished(bool success);

private:
    struct Entry {
        QString id;
        QString preview;
        QString mimeType;
        bool isImage = false;
        bool pinned = false;
        qint64 createdAt = 0;
        QByteArray hash;
    };

    static constexpr int kTickIntervalMs = 60 * 1000;
    static constexpr int kWatcherRestartMs = 2000;

    void applyStrictPermissions(const QString& path, bool isDir) const;
    void initStorage();
    void loadFromDb();
    void rebuildFiltered();
    void refreshDynamicRoles();
    void startWatcher();
    void stopWatcher();
    void fetchPayloadForMime(const QString& chosenMime, bool isImage);
    void storePayload(const QByteArray& bytes, const QByteArray& hash, const QString& mimeType, bool isImage);
    void trimUnpinnedOverflow();
    void pruneExpired();
    QString payloadPathFor(const QString& id) const;

    static QString makePreview(const QByteArray& bytes, bool isImage);
    static QString formatAge(qint64 createdAt, qint64 now);
    static QString formatTtl(qint64 createdAt, qint64 now, qint64 ttlSeconds);

    qint64 expireSeconds() const {
        return static_cast<qint64>(m_expireHours) * 60 * 60;
    }

    QString m_dbConnName;
    QString m_stateDir;
    QString m_itemsDir;

    bool m_enabled = false;
    int m_maxItems = 100;
    int m_expireHours = 24;
    int m_maxBytes = 524288;
    QString m_search;

    bool m_captureInFlight = false;
    QByteArray m_lastCapturedHash;
    QByteArray m_ignoreNextHash;

    QProcess* m_watcher = nullptr;
    QTimer* m_watcherRestartTimer = nullptr;
    QTimer* m_tickTimer = nullptr;

    QList<Entry> m_allEntries;
    QList<Entry> m_filteredEntries;
};

} // namespace caelestia::shell::models
