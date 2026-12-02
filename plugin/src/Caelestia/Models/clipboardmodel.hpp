#pragma once
#include <qabstractitemmodel.h>
#include <qbytearray.h>
#include <qdatetime.h>
#include <qlist.h>
#include <qobject.h>
#include <qprocess.h>
#include <qqmlintegration.h>
#include <qstring.h>
namespace caelestia::shell::models {
class ClipboardModel : public QAbstractListModel {
  Q_OBJECT
  QML_ELEMENT
  Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
  Q_PROPERTY(int maxItems READ maxItems WRITE setMaxItems NOTIFY maxItemsChanged)
  Q_PROPERTY(bool expire24h READ expire24h WRITE setExpire24h NOTIFY expire24hChanged)
  Q_PROPERTY(int maxBytes READ maxBytes WRITE setMaxBytes NOTIFY maxBytesChanged)
  Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY searchChanged)
  Q_PROPERTY(int count READ count NOTIFY countChanged)
public:
  enum Roles : int { IdRole = Qt::UserRole + 1, PreviewRole, MimeTypeRole, IsImageRole, PinnedRole, CreatedAtRole, AgeTextRole, TtlTextRole, FilePathRole };
  Q_ENUM(Roles)
  explicit ClipboardModel(QObject* parent = nullptr);
  ~ClipboardModel() override;
  [[nodiscard]] int rowCount(const QModelIndex& parent = QModelIndex()) const override;
  [[nodiscard]] QVariant data(const QModelIndex& index, int role = Qt::DisplayRole) const override;
  [[nodiscard]] QHash<int, QByteArray> roleNames() const override;
  [[nodiscard]] bool enabled() const; void setEnabled(bool enabled);
  [[nodiscard]] int maxItems() const; void setMaxItems(int maxItems);
  [[nodiscard]] bool expire24h() const; void setExpire24h(bool expire24h);
  [[nodiscard]] int maxBytes() const; void setMaxBytes(int maxBytes);
  [[nodiscard]] QString search() const; void setSearch(const QString& search);
  [[nodiscard]] int count() const;
  Q_INVOKABLE void pruneExpired(); Q_INVOKABLE void copyItem(const QString& id); Q_INVOKABLE void togglePin(const QString& id); Q_INVOKABLE void removeItem(const QString& id); Q_INVOKABLE void clearUnpinned(); Q_INVOKABLE void captureNow();
signals:
  void enabledChanged(); void maxItemsChanged(); void expire24hChanged(); void maxBytesChanged(); void searchChanged(); void countChanged();
private:
  struct Entry { QString id; QString preview; QString mimeType; bool isImage = false; bool pinned = false; qint64 createdAt = 0; QByteArray hash; };
  static constexpr qint64 kTtlSeconds = 86400;
  QString m_stateDir; QString m_itemsDir; QString m_dbConnName; QList<Entry> m_allEntries; QList<Entry> m_filteredEntries; QProcess* m_watcher = nullptr; QByteArray m_lastCapturedHash; QByteArray m_ignoreNextHash;
  bool m_enabled = true; int m_maxItems = 100; bool m_expire24h = true; int m_maxBytes = 524288; QString m_search;
  void initStorage(); void loadFromDb(); void rebuildFiltered(); void startWatcher(); void stopWatcher(); void storePayload(const QByteArray& bytes, const QString& mimeType, bool isImage); void trimUnpinnedOverflow();
  [[nodiscard]] QString payloadPathFor(const QString& id) const; [[nodiscard]] static QString makePreview(const QByteArray& bytes, bool isImage); [[nodiscard]] static QString formatAge(qint64 createdAt, qint64 now); [[nodiscard]] static QString formatTtl(qint64 createdAt, qint64 now);
};
} // namespace caelestia::shell::models
