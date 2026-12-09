#include "lyrics.hpp"

#include <qdiriterator.h>
#include <qfileinfo.h>
#include <qjsonarray.h>
#include <qnetworkcookiejar.h>
#include <qdbusconnection.h>
#include <qdbuspendingcall.h>
#include <qdbusmessage.h>
#include <qdbusreply.h>
#include <qdbusextratypes.h>
#include <qsavefile.h>
#include <qtimer.h>
#include <qregularexpression.h>
#include <qurlquery.h>
#include <qvariantmap.h>

#include <algorithm>

#include "config/rootnodes.hpp"
#include "config/serviceconfig.hpp"
#include "config/userpaths.hpp"

namespace {

Q_LOGGING_CATEGORY(lcLyrics, "caelestia.lyrics", QtInfoMsg)

} // namespace

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

constexpr int k_loadDebounceMs = 50;
constexpr qreal k_indexFudge = 0.1;

[[nodiscard]] QString cleanArtist(const QString& raw) {
    QString a = raw.trimmed();
    a.remove(QRegularExpression(uR"(\s*-\s*Topic$)"_s, QRegularExpression::CaseInsensitiveOption));
    const auto sep = a.indexOf(QRegularExpression(uR"(\s*(?:,|&|/|feat\.?|ft\.?|x)\s*)"_s,
        QRegularExpression::CaseInsensitiveOption));
    if (sep > 0) {
        a = a.left(sep).trimmed();
    }
    return a;
}

[[nodiscard]] QString cleanTitle(const QString& raw, const QString& artist) {
    QString t = raw.trimmed();
    if (!artist.isEmpty()) {
        const QString prefix = artist + u" - "_s;
        if (t.startsWith(prefix, Qt::CaseInsensitive)) {
            t = t.mid(prefix.size()).trimmed();
        }
    }
    t.remove(QRegularExpression(
        uR"(\s*[\(\[](?:official\s*(?:music\s*)?(?:video|audio|lyric(?:s)?)|lyrics?|mv|hd|4k|remaster(?:ed)?(?:\s*\d{4})?|feat\.?[^\)\]]*|ft\.?[^\)\]]*)[\)\]])"_s,
        QRegularExpression::CaseInsensitiveOption));
    t.remove(QRegularExpression(uR"(\s+(?:feat\.?|ft\.?)\s+.*$)"_s, QRegularExpression::CaseInsensitiveOption));
    return t.trimmed();
}

[[nodiscard]] bool titleMatches(const QString& a, const QString& b) {
    const QString la = a.trimmed().toLower();
    const QString lb = b.trimmed().toLower();
    if (la.isEmpty() || lb.isEmpty()) {
        return false;
    }
    return la == lb || la.contains(lb) || lb.contains(la);
}

[[nodiscard]] const QHash<QByteArray, QByteArray>& netEaseHeaders() {
    static const QHash<QByteArray, QByteArray> k_h = {
        { "User-Agent"_ba, "Mozilla/5.0 (X11; Linux x86_64; rv:120.0) Gecko/20100101 Firefox/120.0"_ba },
        { "Referer"_ba, "https://music.163.com/"_ba },
    };
    return k_h;
}

[[nodiscard]] const QHash<QByteArray, QByteArray>& lrclibHeaders() {
    static const QHash<QByteArray, QByteArray> k_h = {
        { "User-Agent"_ba, "caelestia-shell (https://github.com/caelestia-dots/shell)"_ba },
    };
    return k_h;
}

[[nodiscard]] QString joinArtists(const QString& s) {
    return s.trimmed();
}

[[nodiscard]] QString sanitizeFilenamePart(const QString& s) {
    QString out;
    out.reserve(s.size());
    for (const QChar c : s) {
        if (c == u'/' || c == u'\0') {
            out.append(u'_');
        } else {
            out.append(c);
        }
    }
    return out;
}

[[nodiscard]] bool containsCi(const QString& haystack, const QString& needle) {
    return haystack.contains(needle, Qt::CaseInsensitive);
}

} // namespace

Lyrics::Lyrics(QObject* parent)
    : QObject(parent)
    , m_nam(new QNetworkAccessManager(this))
    , m_loadDebounce(new QTimer(this))
    , m_keyWatcher(new QFileSystemWatcher(this)) {
    m_loadDebounce->setSingleShot(true);
    m_loadDebounce->setInterval(k_loadDebounceMs);
    QObject::connect(m_loadDebounce, &QTimer::timeout, this, &Lyrics::doLoad);

    const auto* cfg = config::ConfigSingleton::instance();
    const auto* svcCfg = cfg->services();
    const auto* paths = cfg->paths();

    m_preferredBackend = svcCfg->lyricsBackend();

    QObject::connect(
        svcCfg, &config::ServiceConfig::lyricsBackendChanged, this, &Lyrics::onPreferredBackendConfigChanged);
    QObject::connect(paths, &config::UserPaths::lyricsDirChanged, this, &Lyrics::onLyricsDirChanged);

    m_lastSpicyKey = spicyKey();
    QObject::connect(m_keyWatcher, &QFileSystemWatcher::fileChanged, this, &Lyrics::onSpicyKeyChanged);
    QObject::connect(m_keyWatcher, &QFileSystemWatcher::directoryChanged, this, &Lyrics::onSpicyKeyChanged);
    watchSpicyKey();

    loadLyricsMap();
}

QStringList Lyrics::lyrics() const {
    return m_lyrics;
}

namespace {

qreal progressThrough(const QList<LyricWord>& words, int word, qreal now) {
    if (word < 0 || word >= words.size()) {
        return 0.0;
    }
    const auto& w = words.at(word);
    if (w.end <= w.start) {
        return now >= w.start ? 1.0 : 0.0;
    }
    return std::clamp((now - w.start) / (w.end - w.start), 0.0, 1.0);
}

QVariantList wordsToVariant(const QList<LyricWord>& words) {
    QVariantList out;
    out.reserve(words.size());
    for (const auto& word : words) {
        out.append(QVariantMap{
            { u"text"_s, word.text },
            { u"start"_s, word.start },
            { u"end"_s, word.end },
            { u"joinNext"_s, word.joinNext },
        });
    }
    return out;
}

} // namespace

QVariantList Lyrics::lines() const {
    QVariantList out;
    out.reserve(m_lines.size());
    for (const auto& line : m_lines) {
        out.append(QVariantMap{
            { u"time"_s, line.time },
            { u"text"_s, line.text },
            { u"words"_s, wordsToVariant(line.words) },
            { u"background"_s, wordsToVariant(line.background) },
            { u"interlude"_s, line.interlude },
            { u"end"_s, line.end },
        });
    }
    return out;
}

bool Lyrics::wordTimed() const {
    return m_wordTimed;
}

LyricsBackend Lyrics::backend() const {
    return m_backend;
}

LyricsBackend Lyrics::preferredBackend() const {
    return m_preferredBackend;
}

void Lyrics::setPreferredBackend(LyricsBackend value) {
    if (m_preferredBackend == value) {
        return;
    }
    m_preferredBackend = value;
    emit preferredBackendChanged();

    config::ConfigSingleton::instance()->services()->set_lyricsBackend(value);

    scheduleLoad();
}

QList<LyricCandidate> Lyrics::lyricCandidates() const {
    return m_candidates;
}

LyricCandidate Lyrics::selectedCandidate() const {
    return m_selected;
}

void Lyrics::setSelectedCandidate(const LyricCandidate& value) {
    if (m_selected == value) {
        return;
    }
    m_selected = value;
    emit selectedCandidateChanged();

    if (!value.isValid()) {
        return;
    }

    // A pick made by hand stands: a Spicy retry still waiting must not replace it
    if (!m_settingFromPrefs) {
        ++m_loadGeneration;
    }

    const auto b = value.backend();
    setBackend(b);
    setLoading(true);

    cancelInFlight();
    const int reqId = newRequestId();

    if (b == LyricsBackend::LRCLIB || b == LyricsBackend::NetEase) {
        const QString cached = readCachedLrc(b, value.id());
        if (!cached.isEmpty()) {
            const auto lines = parseLrc(cached);
            if (!lines.isEmpty()) {
                setLines(lines, b);
                setLoading(false);
                if (!m_settingFromPrefs) {
                    persistTrackPrefs();
                }
                return;
            }
        }
    }

    if (b == LyricsBackend::LRCLIB) {
        fetchLrclibById(value.id(), reqId);
    } else if (b == LyricsBackend::NetEase) {
        fetchNetEaseLyricsById(value.id(), reqId);
    } else if (b == LyricsBackend::Local) {
        // For local, the id is the file path. Read directly.
        QFile f(value.id());
        if (f.open(QIODevice::ReadOnly)) {
            const QString text = QString::fromUtf8(f.readAll());
            setLines(parseLrc(text), LyricsBackend::Local);
            setLoading(false);
        } else {
            qCWarning(lcLyrics) << "selectedCandidate: cannot open local file" << value.id();
            setLoading(false);
        }
    }

    if (!m_settingFromPrefs) {
        persistTrackPrefs();
    }
}

bool Lyrics::loading() const {
    return m_loading;
}

bool Lyrics::hasLyrics() const {
    return m_hasLyrics;
}

qreal Lyrics::offset() const {
    return m_offset;
}

void Lyrics::setOffset(qreal value) {
    if (qFuzzyCompare(m_offset, value)) {
        return;
    }
    m_offset = value;
    emit offsetChanged();

    if (!m_settingFromPrefs) {
        persistTrackPrefs();
    }
}

QString Lyrics::trackArtist() const {
    return m_artist;
}

QString Lyrics::trackTitle() const {
    return m_title;
}

int Lyrics::indexForTime(qreal time) const {
    if (m_lines.isEmpty()) {
        return -1;
    }
    const qreal target = time - m_offset + k_indexFudge;
    qsizetype lo = 0;
    qsizetype hi = m_lines.size();
    while (lo < hi) {
        const qsizetype mid = lo + (hi - lo) / 2;
        if (m_lines.at(mid).time <= target) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return static_cast<int>(lo - 1);
}

qreal Lyrics::timeForIndex(int index) const {
    if (index < 0 || index >= m_lines.size()) {
        return -1.0;
    }
    return m_lines.at(index).time + m_offset;
}

qreal Lyrics::wordProgress(int line, int word, qreal time) const {
    if (line < 0 || line >= m_lines.size()) {
        return 0.0;
    }
    // The offset moves the lyrics, not the track: a positive offset means the words land later.
    return progressThrough(m_lines.at(line).words, word, time - m_offset);
}

void Lyrics::readPosition(const QString& busName) {
    if (busName.isEmpty()) {
        return;
    }
    auto msg = QDBusMessage::createMethodCall(
        busName, u"/org/mpris/MediaPlayer2"_s, u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    msg << u"org.mpris.MediaPlayer2.Player"_s << u"Position"_s;
    auto* watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg, 1000), this);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, busName] {
        watcher->deleteLater();
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        if (reply.isError()) {
            return;
        }
        bool ok = false;
        const qlonglong micros = reply.value().variant().toLongLong(&ok);
        if (ok) {
            emit positionRead(busName, static_cast<qreal>(micros) / 1e6);
        }
    });
}

qreal Lyrics::interludeProgress(int line, qreal time) const {
    if (line < 0 || line >= m_lines.size()) {
        return 0.0;
    }
    const auto& l = m_lines.at(line);
    if (!l.interlude || l.end <= l.time) {
        return 0.0;
    }
    return std::clamp((time - m_offset - l.time) / (l.end - l.time), 0.0, 1.0);
}

qreal Lyrics::backgroundProgress(int line, int word, qreal time) const {
    if (line < 0 || line >= m_lines.size()) {
        return 0.0;
    }
    return progressThrough(m_lines.at(line).background, word, time - m_offset);
}

void Lyrics::setTrack(
    const QString& artist, const QString& title, const QString& album, qreal duration, const QString& spotifyId) {
    const QString a = artist.trimmed();
    const QString t = title.trimmed();
    const QString id = spotifyId.trimmed();

    if (a == m_artist && t == m_title && album == m_album && id == m_spotifyId
        && qFuzzyCompare(duration + 1.0, m_duration + 1.0)) {
        return;
    }

    // NOTE(fork): more than one view hands the engine its track (the dashboard's media tab and the
    // desktop's lyrics card), each from its own reading of the player, and one may not know the
    // album, the length or the Spotify id yet. Taking each gap as a new song reloaded the lyrics over
    // and over, the list rebuilt every time and showed only the line being sung. The same artist and
    // title with nothing contradicting it is the same song: what one view knows and another doesn't
    // is filled in, and only a Spotify id turning up (which opens the word-timed source) loads again.
    //
    // A real difference is still a new track. A player changing song updates its title before its
    // Spotify id, so for a moment the new title comes with the last song's id; taking the corrected
    // id as "the same song" kept the last song's lyrics under the new title
    const bool idClash = !id.isEmpty() && !m_spotifyId.isEmpty() && id != m_spotifyId;
    const bool lengthClash = duration > 0.0 && m_duration > 0.0 && std::abs(duration - m_duration) > 2.0;
    if (!m_title.isEmpty() && !idClash && !lengthClash && a.compare(m_artist, Qt::CaseInsensitive) == 0
        && t.compare(m_title, Qt::CaseInsensitive) == 0) {
        if (m_album.isEmpty() && !album.isEmpty()) {
            m_album = album;
        }
        if (m_duration <= 0.0 && duration > 0.0) {
            m_duration = duration;
        }
        if (m_spotifyId.isEmpty() && !id.isEmpty()) {
            m_spotifyId = id;
            emit trackChanged();
            scheduleLoad();
        }
        return;
    }

    m_artist = a;
    m_title = t;
    m_album = album;
    m_duration = duration;
    m_spotifyId = id;
    emit trackChanged();

    scheduleLoad();
}

void Lyrics::clearTrack() {
    cancelInFlight();
    m_artist.clear();
    m_title.clear();
    m_album.clear();
    m_duration = 0.0;
    m_spotifyId.clear();
    emit trackChanged();

    clearCandidates();
    clearLines();
    setLoading(false);

    if (m_selected.isValid()) {
        m_selected = {};
        emit selectedCandidateChanged();
    }
}

void Lyrics::refresh() {
    scheduleLoad();
}

void Lyrics::setBackend(LyricsBackend value) {
    if (m_backend == value) {
        return;
    }
    m_backend = value;
    emit backendChanged();
}

void Lyrics::setLoading(bool value) {
    if (m_loading == value) {
        return;
    }
    m_loading = value;
    emit loadingChanged();
}

void Lyrics::setLines(QVector<LyricLine> lines, LyricsBackend source) {
    std::ranges::stable_sort(lines, [](const LyricLine& a, const LyricLine& b) {
        return a.time < b.time;
    });

    /*
     * NOTE(fork): lines sung together come as separate lines starting a moment apart (a backing
     * vocal in brackets under the lead, a duet), and only one line can be the current one: the
     * second took over a fraction of a second after the first appeared, so the first was never
     * read. Lines starting within a third of a second of each other become one line, shown
     * together, and an empty line squeezed in between them is dropped.
     */
    constexpr qreal together = 0.3;
    QVector<LyricLine> merged;
    merged.reserve(lines.size());
    for (qsizetype i = 0; i < lines.size(); ++i) {
        auto& line = lines[i];
        const bool blank = line.text.trimmed().isEmpty() && line.words.isEmpty();
        if (blank && i + 1 < lines.size() && lines[i + 1].time - line.time < together) {
            continue;
        }
        if (!merged.isEmpty() && !blank && line.time - merged.last().time < together) {
            auto& prev = merged.last();
            const bool prevBlank = prev.text.trimmed().isEmpty() && prev.words.isEmpty();
            if (prevBlank) {
                prev.text = line.text;
                prev.words = line.words;
                prev.background = line.background;
                prev.end = line.end;
                continue;
            }
            prev.background.append(line.background);
            prev.text += u'\n' + line.text;
            prev.end = std::max(prev.end, line.end);
            // Swept together when both were timed by the word; otherwise lit whole, since the
            // words of one alone would leave the other's text out
            if (!prev.words.isEmpty() && !line.words.isEmpty()) {
                prev.words.append(line.words);
            } else {
                prev.words.clear();
            }
            continue;
        }
        merged.append(std::move(line));
    }

    /*
     * NOTE(fork): pauses. Where nothing is sung for a while - before the first line, or between a
     * line's end and the next line's start - a pause entry goes in, shown as filling dots, rather
     * than the last line sitting lit through a guitar solo. A line's end is known from word
     * timings, or from the source when it gives one (Spicy's line-timed songs do); a line-timed
     * file instead marks a break with an empty line, which becomes the pause itself. A gap under
     * a few seconds is just a breath and gets none.
     */
    constexpr qreal minPause = 3.0;
    const auto pause = [](qreal from, qreal to) {
        return LyricLine{ .time = from, .text = {}, .words = {}, .background = {}, .end = to, .interlude = true };
    };
    QVector<LyricLine> paced;
    paced.reserve(merged.size() * 2);
    for (qsizetype i = 0; i < merged.size(); ++i) {
        auto& line = merged[i];
        const bool blank = line.text.trimmed().isEmpty() && line.words.isEmpty();
        const qreal next = i + 1 < merged.size() ? merged.at(i + 1).time : -1.0;

        if (blank) {
            // A break marked by an empty line; one at the very end, or a short one, is dropped
            if (next >= 0.0 && next - line.time >= minPause) {
                paced.append(pause(line.time, next));
            }
            continue;
        }

        // The intro, when the first line comes a while in
        if (paced.isEmpty() && i == 0 && line.time >= minPause) {
            paced.append(pause(0.0, line.time));
        }

        const qreal end = line.end;
        paced.append(std::move(line));
        if (end > 0.0 && next >= 0.0 && next - end >= minPause) {
            paced.append(pause(end, next));
        }
    }

    m_lines = std::move(paced);
    m_wordTimed = std::ranges::any_of(m_lines, [](const LyricLine& l) {
        return !l.words.isEmpty();
    });
    QStringList list;
    list.reserve(m_lines.size());
    for (const auto& l : std::as_const(m_lines)) {
        list.append(l.text);
    }
    m_lyrics = std::move(list);

    setBackend(source);
    emit lyricsChanged();

    const auto hasLyrics = !m_lines.isEmpty();
    if (hasLyrics != m_hasLyrics) {
        m_hasLyrics = hasLyrics;
        emit hasLyricsChanged();
    }
}

void Lyrics::clearLines() {
    if (!m_hasLyrics) {
        return;
    }

    // Doesn't actually clear lines, set a flag instead so anims can run
    m_hasLyrics = false;
    m_wordTimed = false;
    emit hasLyricsChanged();
}

void Lyrics::appendCandidates(const QList<LyricCandidate>& add) {
    if (add.isEmpty()) {
        return;
    }
    bool changed = false;
    for (const auto& c : add) {
        if (!m_candidates.contains(c)) {
            m_candidates.append(c);
            changed = true;
        }
    }
    if (changed) {
        emit lyricCandidatesChanged();
    }
}

void Lyrics::clearCandidates() {
    if (m_candidates.isEmpty()) {
        return;
    }
    m_candidates.clear();
    emit lyricCandidatesChanged();
}

void Lyrics::scheduleLoad() {
    m_loadDebounce->start();
}

int Lyrics::newRequestId() {
    return ++m_currentRequestId;
}

void Lyrics::cancelInFlight() {
    for (auto it = m_pendingReplies.begin(); it != m_pendingReplies.end(); ++it) {
        const auto& replies = it.value();
        for (const auto& ptr : replies) {
            if (auto* const reply = ptr.data()) {
                reply->abort();
                reply->deleteLater();
            }
        }
    }
    m_pendingReplies.clear();
}

void Lyrics::trackReply(int reqId, QNetworkReply* reply) {
    if (!reply) {
        return;
    }
    m_pendingReplies[reqId].append(QPointer<QNetworkReply>(reply));
}

void Lyrics::doLoad() {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        clearLines();
        clearCandidates();
        setLoading(false);
        return;
    }

    cancelInFlight();
    const int reqId = newRequestId();

    setLoading(true);
    clearLines();
    clearCandidates();

    // Forget the last selection: a reload of the same track restores the same saved candidate,
    // and setSelectedCandidate ignores a value equal to the current one, which would leave the
    // lines hidden and loading on forever.
    if (m_selected.isValid()) {
        m_selected = {};
        emit selectedCandidateChanged();
    }

    // The offset belongs to the track, not to whichever source answers, so it is restored here
    // rather than down in the fallback: a word-timed track needs the same correction the
    // line-timed one would have had.
    m_settingFromPrefs = true;
    setOffset(m_lyricsMap.value(trackKey()).toObject().value(u"offset"_s).toDouble(0.0));
    m_settingFromPrefs = false;

    m_spicyRetried = false;
    ++m_loadGeneration;

    // Always populate online candidates for the picker, regardless of preferred backend
    searchLrclibCandidates(reqId);
    searchNetEaseCandidates(reqId);

    /*
     * Word timings first, when they could exist: a Spotify stream, whose own track id the
     * word-timed source takes directly, and a key to ask it with. They are the one thing the
     * other sources cannot give - those know where each line starts and nothing finer, so a
     * view can only light the line whole - which makes the extra request worth it.
     *
     * Anything short of a syllable sync falls through to the line-timed sources unchanged: no
     * id, no key, key refused, nothing found, or a track that source only timed by line. The
     * chain below is untouched, so a track without word timings behaves exactly as it did.
     */
    if (!m_spotifyId.isEmpty() && !spicyKey().isEmpty()) {
        trySpicy(reqId);
        return;
    }

    loadFallback(reqId);
}

void Lyrics::loadFallback(int reqId) {
    if (reqId != m_currentRequestId) {
        return;
    }

    // The backend and id picked for this track last time, if one was saved
    const QJsonObject saved = m_lyricsMap.value(trackKey()).toObject();
    LyricCandidate restored;
    const QString savedBackendKey = saved.value(u"backend"_s).toString();
    const QString savedId = saved.value(u"id"_s).toString();
    if (!savedBackendKey.isEmpty() && !savedId.isEmpty()) {
        restored = LyricCandidate(backendFromKey(savedBackendKey), savedId, m_title, m_artist, m_album, m_duration);
    }

    if (restored.isValid()) {
        // Honor saved selection for this track
        m_settingFromPrefs = true;
        setSelectedCandidate(restored);
        m_settingFromPrefs = false;
        return;
    }

    // Primary attempt by preferred backend
    switch (m_preferredBackend) {
    case LyricsBackend::Local:
        tryLocal(reqId);
        break;
    case LyricsBackend::LRCLIB:
        tryLrclib(reqId);
        break;
    case LyricsBackend::NetEase:
        tryNetEase(reqId);
        break;
    case LyricsBackend::Auto:
    default:
        tryLocal(reqId);
        break;
    }
}

void Lyrics::chainNext(LyricsBackend justFailed, int reqId) {
    if (m_preferredBackend != LyricsBackend::Auto) {
        // Non-auto modes don't chain
        setLoading(false);
        return;
    }
    switch (justFailed) {
    case LyricsBackend::Local:
        tryLrclib(reqId);
        return;
    case LyricsBackend::LRCLIB:
        tryNetEase(reqId);
        return;
    case LyricsBackend::NetEase:
    default:
        setLoading(false);
        return;
    }
}

void Lyrics::tryLocal(int reqId) {
    if (reqId != m_currentRequestId) {
        return;
    }

    setBackend(LyricsBackend::Local);

    const QString dir = lyricsDir();
    if (dir.isEmpty()) {
        chainNext(LyricsBackend::Local, reqId);
        return;
    }

    const QString direct = tryReadLocalLrc(dir, m_artist, m_title);
    if (!direct.isEmpty()) {
        QFile f(direct);
        if (f.open(QIODevice::ReadOnly)) {
            const QString text = QString::fromUtf8(f.readAll());
            const auto lines = parseLrc(text);
            if (!lines.isEmpty()) {
                setLines(lines, LyricsBackend::Local);
                appendCandidates(
                    { LyricCandidate(LyricsBackend::Local, direct, m_title, m_artist, m_album, m_duration) });
                m_selected = LyricCandidate(LyricsBackend::Local, direct, m_title, m_artist, m_album, m_duration);
                emit selectedCandidateChanged();
                if (!m_settingFromPrefs) {
                    persistTrackPrefs();
                }
                setLoading(false);
                return;
            }
        }
    }

    const QString recursive = findLocalLrcRecursive(dir, m_artist, m_title);
    if (!recursive.isEmpty()) {
        QFile f(recursive);
        if (f.open(QIODevice::ReadOnly)) {
            const QString text = QString::fromUtf8(f.readAll());
            const auto lines = parseLrc(text);
            if (!lines.isEmpty()) {
                setLines(lines, LyricsBackend::Local);
                appendCandidates(
                    { LyricCandidate(LyricsBackend::Local, recursive, m_title, m_artist, m_album, m_duration) });
                m_selected = LyricCandidate(LyricsBackend::Local, recursive, m_title, m_artist, m_album, m_duration);
                emit selectedCandidateChanged();
                if (!m_settingFromPrefs) {
                    persistTrackPrefs();
                }
                setLoading(false);
                return;
            }
        }
    }

    qCDebug(lcLyrics) << "no local lrc for" << m_artist << "-" << m_title;
    chainNext(LyricsBackend::Local, reqId);
}

void Lyrics::tryLrclib(int reqId) {
    if (reqId != m_currentRequestId) {
        return;
    }

    setBackend(LyricsBackend::LRCLIB);

    const QString qArtist = cleanArtist(m_artist);
    const QString qTitle = cleanTitle(m_title, qArtist);

    QUrl url(u"https://lrclib.net"_s);
    url.setPath(u"/api/search"_s);
    QUrlQuery q;
    q.addQueryItem(u"q"_s, u"%1 %2"_s.arg(qTitle.isEmpty() ? m_title : qTitle, qArtist.isEmpty() ? m_artist : qArtist));
    url.setQuery(q);

    auto* reply = getJson(url, lrclibHeaders());
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId, qTitle, qArtist] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            qCDebug(lcLyrics) << "lrclib /search error:" << reply->errorString();
            chainNext(LyricsBackend::LRCLIB, reqId);
            return;
        }

        const QJsonArray arr = QJsonDocument::fromJson(reply->readAll()).array();
        QJsonObject bestObj;
        int bestScore = -1;
        for (const auto& v : arr) {
            const QJsonObject o = v.toObject();
            const QString syn = o.value(u"syncedLyrics"_s).toString();
            if (syn.isEmpty()) {
                continue;
            }
            const QString oTitle = cleanTitle(o.value(u"trackName"_s).toString(), qArtist);
            const QString oArtist = o.value(u"artistName"_s).toString();
            if (!titleMatches(qTitle.isEmpty() ? m_title : qTitle, oTitle)) {
                continue;
            }
            if (!containsCi(oArtist, qArtist.isEmpty() ? m_artist : qArtist)
                && !containsCi(qArtist.isEmpty() ? m_artist : qArtist, oArtist)) {
                continue;
            }
            const qreal oDur = o.value(u"duration"_s).toDouble();
            const qreal diff = (m_duration > 0 && oDur > 0) ? std::abs(m_duration - oDur) : 0.0;
            if (m_duration > 0 && oDur > 0 && diff > 8.0) {
                continue;
            }
            int score = 100 - static_cast<int>(diff * 3.0);
            if (oArtist.contains(u","_s) || oArtist.contains(u"&"_s)) {
                score += 15;
            }
            if (score > bestScore) {
                bestScore = score;
                bestObj = o;
            }
        }

        if (bestObj.isEmpty()) {
            qCDebug(lcLyrics) << "lrclib: no matching syncedLyrics for" << m_artist << "-" << m_title;
            chainNext(LyricsBackend::LRCLIB, reqId);
            return;
        }

        const QString bestSync = bestObj.value(u"syncedLyrics"_s).toString();
        const auto lines = parseLrc(bestSync);
        if (lines.isEmpty()) {
            chainNext(LyricsBackend::LRCLIB, reqId);
            return;
        }

        const QString bestId = QString::number(static_cast<qint64>(bestObj.value(u"id"_s).toDouble()));
        writeCachedLrc(LyricsBackend::LRCLIB, bestId, bestSync);
        setLines(lines, LyricsBackend::LRCLIB);
        const LyricCandidate cand(LyricsBackend::LRCLIB, bestId, bestObj.value(u"trackName"_s).toString(),
            bestObj.value(u"artistName"_s).toString(), bestObj.value(u"albumName"_s).toString(),
            bestObj.value(u"duration"_s).toDouble());
        appendCandidates({ cand });
        m_selected = cand;
        emit selectedCandidateChanged();
        if (!m_settingFromPrefs) {
            persistTrackPrefs();
        }
        setLoading(false);
    });
}

void Lyrics::tryNetEase(int reqId) {
    if (reqId != m_currentRequestId) {
        return;
    }

    setBackend(LyricsBackend::NetEase);

    // Reset cookies (LyricsBackend::NetEase rejects requests with stale cookies sometimes)
    m_nam->setCookieJar(new QNetworkCookieJar(m_nam));

    QUrl url(u"https://music.163.com/api/search/get"_s);
    QUrlQuery q;
    const QString qArtist = cleanArtist(m_artist);
    const QString qTitle = cleanTitle(m_title, qArtist);
    q.addQueryItem(u"s"_s, u"%1 %2"_s.arg(qTitle.isEmpty() ? m_title : qTitle, qArtist.isEmpty() ? m_artist : qArtist));
    q.addQueryItem(u"type"_s, u"1"_s);
    q.addQueryItem(u"limit"_s, u"5"_s);
    url.setQuery(q);

    auto* reply = getJson(url, netEaseHeaders());
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            qCDebug(lcLyrics) << "netease /search error:" << reply->errorString();
            chainNext(LyricsBackend::NetEase, reqId);
            return;
        }

        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        const QJsonArray songs = doc.object().value(u"result"_s).toObject().value(u"songs"_s).toArray();

        // Score candidates by title, artist, and duration proximity
        const QString targetArtist = cleanArtist(m_artist);
        const QString targetTitle = cleanTitle(m_title, targetArtist);
        qint64 bestId = -1;
        int bestScore = -1;
        for (const auto& v : songs) {
            const QJsonObject s = v.toObject();
            const QString sTitle = cleanTitle(s.value(u"name"_s).toString(), targetArtist);
            const QJsonArray artists = s.value(u"artists"_s).toArray();
            if (artists.isEmpty()) {
                continue;
            }
            bool artistOk = false;
            for (const auto& aVal : artists) {
                const QString sArtist = aVal.toObject().value(u"name"_s).toString();
                if (containsCi(targetArtist, sArtist) || containsCi(sArtist, targetArtist)) {
                    artistOk = true;
                    break;
                }
            }
            if (!artistOk) {
                continue;
            }
            const qreal sDur = s.value(u"duration"_s).toDouble() / 1000.0;
            const qreal durDiff = (m_duration > 0 && sDur > 0) ? std::abs(m_duration - sDur) : 0.0;
            if (m_duration > 0 && sDur > 0 && durDiff > 10.0) {
                continue;
            }
            if (!titleMatches(targetTitle, sTitle)) {
                continue;
            }
            int score = 60;
            if (m_duration > 0 && sDur > 0) {
                score += std::max(0, 20 - static_cast<int>(durDiff * 2.0));
            }
            if (score > bestScore) {
                bestScore = score;
                bestId = static_cast<qint64>(s.value(u"id"_s).toDouble());
            }
        }

        if (bestId < 0) {
            qCDebug(lcLyrics) << "netease: no artist match for" << m_artist << "-" << m_title;
            chainNext(LyricsBackend::NetEase, reqId);
            return;
        }

        fetchNetEaseLyricsById(QString::number(bestId), reqId);
    });
}

/*
 * Word timings from Spicy Lyrics, which is the one public source that carries them. It is asked
 * by Spotify's own id rather than by title and artist, so there is no matching to get wrong; the
 * key is a secret and lives in a file of its own rather than in the config.
 *
 * Nothing here is fatal. A refused key, a track it does not know, an answer timed only by line:
 * all of them hand the track to loadFallback, which is the engine exactly as it was.
 */
void Lyrics::trySpicy(int reqId) {
    if (reqId != m_currentRequestId) {
        return;
    }

    const QString key = spicyKey();
    if (key.isEmpty() || m_spotifyId.isEmpty()) {
        loadFallback(reqId);
        return;
    }

    const QUrl url(u"https://api.spicylyrics.org/v1/lyrics/"_s + m_spotifyId);
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Authorization"_ba, "Bearer " + key.toUtf8());

    auto* reply = getJson(url, headers);
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }

        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray raw = reply->readAll();

        /*
         * NOTE(fork): a miss from Spicy isn't always the last word. It has been seen to answer
         * without the syllable sync it gave the same track seconds before, and that miss stuck
         * for the whole song: the line-timed fallback stayed up while Spicy had word timings all
         * along. So after showing the fallback it is asked once more, a few seconds on, and a
         * syllable sync then replaces the fallback's lines. A refused key is not retried.
         */
        const auto retryLater = [this] {
            if (m_spicyRetried) {
                return;
            }
            m_spicyRetried = true;
            QTimer::singleShot(4000, this, [this, gen = m_loadGeneration] {
                if (gen == m_loadGeneration && m_backend != LyricsBackend::SpicyLyrics) {
                    trySpicy(m_currentRequestId);
                }
            });
        };
        if (status == 401 || status == 403) {
            // Said out loud in the settings rather than only falling back without a word
            const QString why = QJsonDocument::fromJson(raw).object().value(u"Body"_s).toObject().value(u"message"_s).toString();
            qCWarning(lcLyrics) << "spicy key refused:" << status << why;
            setSpicyStatus(u"refused"_s, why);
            loadFallback(reqId);
            return;
        }
        if (status == 0 || (reply->error() != QNetworkReply::NoError && status != 404)) {
            qCDebug(lcLyrics) << "spicy /lyrics error:" << status << reply->errorString();
            setSpicyStatus(u"unreachable"_s, reply->errorString());
            if (!m_spicyRetried) {
                loadFallback(reqId);
            }
            retryLater();
            return;
        }
        // Answered with the key accepted, whether or not it had this track
        setSpicyStatus(u"working"_s);
        const QJsonObject body = QJsonDocument::fromJson(raw).object().value(u"Body"_s).toObject();
        const auto lines = status == 200 ? parseSpicy(body) : QVector<LyricLine>();
        if (lines.isEmpty()) {
            qCInfo(lcLyrics) << "spicy: no syllable sync for" << m_artist << "-" << m_title << "(HTTP" << status
                             << "type" << body.value(u"Type"_s).toString() << (m_spicyRetried ? "on retry)" : ")");
            // The retry lands after the fallback has loaded: leave its lines alone
            if (!m_spicyRetried) {
                loadFallback(reqId);
            }
            // A line-timed answer is a real answer, not a miss
            if (body.value(u"Type"_s).toString() != u"Line"_s) {
                retryLater();
            }
            return;
        }

        // Whatever candidate the previous track had picked is still in m_selected, and an offset
        // change would save its id against this track. Nothing here came from a candidate, so
        // there is nothing to keep.
        if (m_selected.isValid()) {
            m_selected = LyricCandidate();
            emit selectedCandidateChanged();
        }

        setLines(lines, LyricsBackend::SpicyLyrics);
        setLoading(false);
    });
}

void Lyrics::searchLrclibCandidates(int reqId) {
    QUrl url(u"https://lrclib.net/api/search"_s);
    QUrlQuery q;
    const QString qArtist = cleanArtist(m_artist);
    const QString qTitle = cleanTitle(m_title, qArtist);
    q.addQueryItem(u"track_name"_s, qTitle.isEmpty() ? m_title : qTitle);
    q.addQueryItem(u"artist_name"_s, qArtist.isEmpty() ? m_artist : qArtist);
    url.setQuery(q);

    auto* reply = getJson(url, lrclibHeaders());
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            qCDebug(lcLyrics) << "lrclib /search error:" << reply->errorString();
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        const QJsonArray arr = doc.array();

        QList<LyricCandidate> add;
        add.reserve(arr.size());
        for (const auto& v : arr) {
            const QJsonObject o = v.toObject();
            if (o.value(u"syncedLyrics"_s).isNull() && o.value(u"plainLyrics"_s).isNull()) {
                continue;
            }
            add.append(
                LyricCandidate(LyricsBackend::LRCLIB, QString::number(static_cast<qint64>(o.value(u"id"_s).toDouble())),
                    o.value(u"trackName"_s).toString(), o.value(u"artistName"_s).toString(),
                    o.value(u"albumName"_s).toString(), o.value(u"duration"_s).toDouble()));
        }
        appendCandidates(add);
    });
}

void Lyrics::searchNetEaseCandidates(int reqId) {
    m_nam->setCookieJar(new QNetworkCookieJar(m_nam));

    QUrl url(u"https://music.163.com/api/search/get"_s);
    QUrlQuery q;
    const QString qArtist = cleanArtist(m_artist);
    const QString qTitle = cleanTitle(m_title, qArtist);
    q.addQueryItem(u"s"_s, u"%1 %2"_s.arg(qTitle.isEmpty() ? m_title : qTitle, qArtist.isEmpty() ? m_artist : qArtist));
    q.addQueryItem(u"type"_s, u"1"_s);
    q.addQueryItem(u"limit"_s, u"5"_s);
    url.setQuery(q);

    auto* reply = getJson(url, netEaseHeaders());
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            qCDebug(lcLyrics) << "netease candidates error:" << reply->errorString();
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        const QJsonArray songs = doc.object().value(u"result"_s).toObject().value(u"songs"_s).toArray();

        QList<LyricCandidate> add;
        add.reserve(songs.size());
        for (const auto& v : songs) {
            const QJsonObject s = v.toObject();
            QStringList artistNames;
            const QJsonArray artists = s.value(u"artists"_s).toArray();
            artistNames.reserve(artists.size());
            for (const auto& a : artists) {
                artistNames.append(a.toObject().value(u"name"_s).toString());
            }
            add.append(LyricCandidate(LyricsBackend::NetEase,
                QString::number(static_cast<qint64>(s.value(u"id"_s).toDouble())), s.value(u"name"_s).toString(),
                artistNames.join(u", "_s)));
        }
        appendCandidates(add);
    });
}

void Lyrics::fetchLrclibById(const QString& id, int reqId) {
    const QUrl url(u"https://lrclib.net/api/get/"_s + id);
    auto* reply = getJson(url, lrclibHeaders());
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId, id] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            qCWarning(lcLyrics) << "lrclib /get/{id} error:" << reply->errorString();
            setLoading(false);
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        const QString synced = doc.object().value(u"syncedLyrics"_s).toString();
        if (synced.isEmpty()) {
            qCDebug(lcLyrics) << "lrclib /get/{id}: no syncedLyrics";
            setLoading(false);
            return;
        }
        writeCachedLrc(LyricsBackend::LRCLIB, id, synced);
        setLines(parseLrc(synced), LyricsBackend::LRCLIB);
        setLoading(false);
    });
}

void Lyrics::fetchNetEaseLyricsById(const QString& id, int reqId) {
    QUrl url(u"https://music.163.com/api/song/lyric"_s);
    QUrlQuery q;
    q.addQueryItem(u"id"_s, id);
    q.addQueryItem(u"lv"_s, u"1"_s);
    q.addQueryItem(u"kv"_s, u"1"_s);
    q.addQueryItem(u"tv"_s, u"-1"_s);
    url.setQuery(q);

    auto* reply = getJson(url, netEaseHeaders());
    trackReply(reqId, reply);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, reqId, id] {
        reply->deleteLater();
        if (reqId != m_currentRequestId) {
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            qCWarning(lcLyrics) << "netease /lyric error:" << reply->errorString();
            setLoading(false);
            return;
        }
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        const QString lrc = doc.object().value(u"lrc"_s).toObject().value(u"lyric"_s).toString();
        if (lrc.isEmpty()) {
            qCDebug(lcLyrics) << "netease /lyric: empty for id" << id;
            chainNext(LyricsBackend::NetEase, reqId);
            return;
        }
        writeCachedLrc(LyricsBackend::NetEase, id, lrc);
        setLines(parseLrc(lrc), LyricsBackend::NetEase);
        setLoading(false);
    });
}

QNetworkReply* Lyrics::getJson(const QUrl& url, const QHash<QByteArray, QByteArray>& headers) {
    QNetworkRequest req(url);
    req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    req.setRawHeader("Cache-Control"_ba, "no-cache, no-store"_ba);
    req.setRawHeader("Pragma"_ba, "no-cache"_ba);
    req.setRawHeader("Connection"_ba, "close"_ba);
    req.setRawHeader("Accept"_ba, "application/json"_ba);
    for (auto it = headers.constBegin(); it != headers.constEnd(); ++it) {
        req.setRawHeader(it.key(), it.value());
    }
    return m_nam->get(req);
}

void Lyrics::onPreferredBackendConfigChanged() {
    const LyricsBackend desired = config::ConfigSingleton::instance()->services()->lyricsBackend();
    if (desired == m_preferredBackend) {
        return;
    }
    m_preferredBackend = desired;
    emit preferredBackendChanged();
    scheduleLoad();
}

void Lyrics::onLyricsDirChanged() {
    scheduleLoad();
}

/*
 * The key is watched rather than only read when a track loads, so pasting one in reaches the track
 * already playing instead of the next one.
 *
 * The directory is watched as well as the file: a file that does not exist yet cannot be watched at
 * all, and a key written by an editor (which saves to a temporary and renames over the old file)
 * takes the watch on the path down with it. Re-adding both on every signal is what keeps the watch
 * alive across that.
 */
void Lyrics::watchSpicyKey() {
    const QFileInfo info(spicyKeyPath());

    const QString dir = info.absolutePath();
    if (QFileInfo::exists(dir) && !m_keyWatcher->directories().contains(dir)) {
        m_keyWatcher->addPath(dir);
    }

    const QString file = info.absoluteFilePath();
    if (info.exists() && !m_keyWatcher->files().contains(file)) {
        m_keyWatcher->addPath(file);
    }
}

void Lyrics::onSpicyKeyChanged() {
    watchSpicyKey();

    // The config directory holds shell.json too, so most of what stirs it has nothing to do with
    // the key. Only a key that actually reads differently is worth a reload.
    const QString key = spicyKey();
    if (key == m_lastSpicyKey) {
        return;
    }
    m_lastSpicyKey = key;
    setSpicyStatus(key.isEmpty() ? u"noKey"_s : u"untried"_s);

    // Only the word-timed source reads it, and only a Spotify stream can ask that source at all,
    // so there is nothing for anything else to pick up
    if (m_spotifyId.isEmpty()) {
        return;
    }

    qCInfo(lcLyrics) << (key.isEmpty() ? "spicy key removed" : "spicy key changed") << "- reloading lyrics";
    scheduleLoad();
}

void Lyrics::loadLyricsMap() {
    m_lyricsMap = {};
    m_lyricsMapLoaded = false;

    QFile f(lyricsMapPath());
    if (!f.open(QIODevice::ReadOnly)) {
        m_lyricsMapLoaded = true;
        return;
    }
    const QByteArray bytes = f.readAll();
    f.close();

    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(bytes, &err);
    if (err.error != QJsonParseError::NoError) {
        qCWarning(lcLyrics) << "lyrics_map.json parse error:" << err.errorString();
        m_lyricsMapLoaded = true;
        return;
    }
    m_lyricsMap = doc.object();
    m_lyricsMapLoaded = true;
}

void Lyrics::persistTrackPrefs() {
    if (!m_lyricsMapLoaded || trackKey().isEmpty()) {
        return;
    }
    const QString key = trackKey();
    QJsonObject entry = m_lyricsMap.value(key).toObject();
    entry.insert(u"offset"_s, m_offset);
    if (m_selected.isValid()) {
        entry.insert(u"backend"_s, backendKey(m_selected.backend()));
        entry.insert(u"id"_s, m_selected.id());
    }
    m_lyricsMap.insert(key, entry);

    QDir().mkpath(stateDir());

    QSaveFile out(lyricsMapPath());
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qCWarning(lcLyrics) << "cannot open" << lyricsMapPath() << "for write:" << out.errorString();
        return;
    }
    const QByteArray bytes = QJsonDocument(m_lyricsMap).toJson(QJsonDocument::Compact);
    if (out.write(bytes) != bytes.size()) {
        qCWarning(lcLyrics) << "short write to" << lyricsMapPath();
        out.cancelWriting();
        return;
    }
    if (!out.commit()) {
        qCWarning(lcLyrics) << "commit failed for" << lyricsMapPath() << ":" << out.errorString();
    }
}

QString Lyrics::lyricsDir() {
    QString dir = config::ConfigSingleton::instance()->paths()->lyricsDir();
    if (dir.isEmpty()) {
        return {};
    }
    if (dir == u"~"_s) {
        dir = QDir::homePath();
    } else if (dir.startsWith(u"~/"_s)) {
        dir.replace(0, 1, QDir::homePath());
    }
    while (dir.endsWith(u'/') && dir.size() > 1) {
        dir.chop(1);
    }
    return dir;
}

QString Lyrics::lyricsMapPath() {
    return stateDir() + u"/lyrics_map.json"_s;
}

QString Lyrics::trackKey() const {
    if (m_artist.isEmpty() && m_title.isEmpty()) {
        return {};
    }
    return u"%1 - %2"_s.arg(joinArtists(m_artist), m_title);
}

QString Lyrics::backendKey(LyricsBackend value) {
    switch (value) {
    case LyricsBackend::Local:
        return u"Local"_s;
    case LyricsBackend::LRCLIB:
        return u"LRCLIB"_s;
    case LyricsBackend::NetEase:
        return u"NetEase"_s;
    case LyricsBackend::SpicyLyrics:
        return u"SpicyLyrics"_s;
    case LyricsBackend::Auto:
    default:
        return u"Auto"_s;
    }
}

LyricsBackend Lyrics::backendFromKey(const QString& key) {
    if (key.compare(u"Local"_s, Qt::CaseInsensitive) == 0) {
        return LyricsBackend::Local;
    }
    if (key.compare(u"LRCLIB"_s, Qt::CaseInsensitive) == 0) {
        return LyricsBackend::LRCLIB;
    }
    if (key.compare(u"NetEase"_s, Qt::CaseInsensitive) == 0) {
        return LyricsBackend::NetEase;
    }
    if (key.compare(u"SpicyLyrics"_s, Qt::CaseInsensitive) == 0) {
        return LyricsBackend::SpicyLyrics;
    }
    return LyricsBackend::Auto;
}

const QString& Lyrics::stateDir() {
    static const QString k_dir = [] {
        QString state = qEnvironmentVariable("XDG_STATE_HOME");
        if (state.isEmpty()) {
            state = QDir::homePath() + u"/.local/state"_s;
        }
        return state + u"/caelestia/lyrics"_s;
    }();
    return k_dir;
}

const QString& Lyrics::cacheDir() {
    static const QString k_dir = [] {
        QString cache = qEnvironmentVariable("XDG_CACHE_HOME");
        if (cache.isEmpty()) {
            cache = QDir::homePath() + u"/.cache"_s;
        }
        return cache + u"/caelestia/lyrics"_s;
    }();
    return k_dir;
}

QString Lyrics::cachePathFor(LyricsBackend backend, const QString& id) {
    if (id.isEmpty() || backend == LyricsBackend::Auto || backend == LyricsBackend::Local) {
        return {};
    }
    return u"%1/%2/%3.lrc"_s.arg(cacheDir(), backendKey(backend), sanitizeFilenamePart(id));
}

QString Lyrics::readCachedLrc(LyricsBackend backend, const QString& id) {
    const QString path = cachePathFor(backend, id);
    if (path.isEmpty()) {
        return {};
    }
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(f.readAll());
}

void Lyrics::writeCachedLrc(LyricsBackend backend, const QString& id, const QString& text) {
    if (text.isEmpty()) {
        return;
    }
    const QString path = cachePathFor(backend, id);
    if (path.isEmpty()) {
        return;
    }
    QDir().mkpath(QFileInfo(path).absolutePath());

    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        qCWarning(lcLyrics) << "cannot open" << path << "for write:" << out.errorString();
        return;
    }
    const QByteArray bytes = text.toUtf8();
    if (out.write(bytes) != bytes.size()) {
        qCWarning(lcLyrics) << "short write to" << path;
        out.cancelWriting();
        return;
    }
    if (!out.commit()) {
        qCWarning(lcLyrics) << "commit failed for" << path << ":" << out.errorString();
    }
}

QString Lyrics::tryReadLocalLrc(const QString& dir, const QString& artist, const QString& title) {
    if (artist.isEmpty() && title.isEmpty()) {
        return {};
    }
    const QString flat = u"%1/%2 - %3.lrc"_s.arg(dir, sanitizeFilenamePart(artist), sanitizeFilenamePart(title));
    return QFile::exists(flat) ? flat : QString();
}

QString Lyrics::findLocalLrcRecursive(const QString& dir, const QString& artist, const QString& title) {
    if (dir.isEmpty()) {
        return {};
    }
    if (artist.isEmpty() && title.isEmpty()) {
        return {};
    }

    QDirIterator it(dir, QStringList{ u"*.lrc"_s }, QDir::Files | QDir::NoDotAndDotDot,
        QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);

    while (it.hasNext()) {
        const QString path = it.next();
        const QString name = it.fileName();
        if ((artist.isEmpty() || containsCi(name, artist)) && (title.isEmpty() || containsCi(name, title))) {
            return path;
        }
    }
    return {};
}

/*
 * The key is a secret, so it lives in a file of its own rather than in the config, which is the
 * file people paste into issues and commit to dotfile repos. It is read on every load, so pasting
 * one in takes effect on the next track without restarting the shell.
 */
QString Lyrics::spicyKeyPath() {
    static const QString k_path = [] {
        QString config = qEnvironmentVariable("XDG_CONFIG_HOME");
        if (config.isEmpty()) {
            config = QDir::homePath() + u"/.config"_s;
        }
        return config + u"/caelestia/spicylyrics.key"_s;
    }();
    return k_path;
}

QString Lyrics::spicyStatus() const {
    if (m_spicyStatus.isEmpty()) {
        return m_lastSpicyKey.isEmpty() ? u"noKey"_s : u"untried"_s;
    }
    return m_spicyStatus;
}

QString Lyrics::spicyMessage() const {
    return m_spicyMessage;
}

void Lyrics::setSpicyStatus(const QString& status, const QString& message) {
    if (m_spicyStatus == status && m_spicyMessage == message) {
        return;
    }
    m_spicyStatus = status;
    m_spicyMessage = message;
    emit spicyStatusChanged();
}

void Lyrics::setSpicyKey(const QString& key) {
    const QString trimmed = key.trimmed();
    const QString path = spicyKeyPath();
    if (trimmed.isEmpty()) {
        QFile::remove(path);
    } else {
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            qCWarning(lcLyrics) << "couldn't write the spicy key:" << f.errorString();
            return;
        }
        f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
        f.write(trimmed.toUtf8() + '\n');
    }
    // The watcher picks this up too, but not always straight away
    onSpicyKeyChanged();
}

QString Lyrics::spicyKey() {
    QFile f(spicyKeyPath());
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(f.readAll()).trimmed();
}

/*
 * Only a syllable sync is taken here. "Line" and "Static" answers are the same kind of thing
 * LRCLIB and NetEase give, and those are what the engine already knows how to fall back to, so
 * the fallback is left to do it rather than this picking up a second line-timed source.
 *
 * NOTE(fork): background vocals are kept with the line they are sung over, as its `background`
 * words, rather than skipped: the views sweep them under the lead in smaller type.
 */
QVector<LyricLine> Lyrics::parseSpicy(const QJsonObject& body) {
    const QString type = body.value(u"Type"_s).toString();

    /*
     * NOTE(fork): a song Spicy Lyrics has only timed line by line is lit a line at a time, not swept.
     * Their lines run until the next one starts, so the time a line is actually sung isn't known:
     * sharing it out over the words had the sweep crawl through a phrase sung in a second and a half
     * and then held, landing seconds behind the voice. Their Spotify extension sweeps these songs
     * from syllable timings on a private route that needs a Spotify login; the public API has
     * only the lines. Static (untimed) lyrics are left to the usual source.
     */
    if (type == u"Line"_s) {
        QVector<LyricLine> result;
        const QJsonArray content = body.value(u"Content"_s).toArray();
        for (const auto& value : content) {
            const QJsonObject part = value.toObject();
            const QString text = part.value(u"Text"_s).toString().simplified();
            if (text.isEmpty()) {
                continue;
            }
            result.append(LyricLine{
                .time = part.value(u"StartTime"_s).toDouble(),
                .text = text,
                .words = {},
                .background = {},
                .end = part.value(u"EndTime"_s).toDouble(),
                .interlude = false,
            });
        }
        return result;
    }

    if (type != u"Syllable"_s) {
        return {};
    }

    QVector<LyricLine> result;
    const QJsonArray content = body.value(u"Content"_s).toArray();
    result.reserve(content.size());

    // One run of syllables as words, and the text they spell
    const auto readSyllables = [](const QJsonArray& syllables, QString& text) {
        QList<LyricWord> words;
        for (const auto& sv : syllables) {
            const QJsonObject s = sv.toObject();
            const QString piece = s.value(u"Text"_s).toString();
            if (piece.trimmed().isEmpty()) {
                continue;
            }
            /*
             * IsPartOfWord describes the gap *after* a piece, not before it: it is set on the
             * one that runs into the next. "e"(true) + "ven"(false) is "even". Read the other
             * way round, every space in the line lands one syllable late.
             */
            const bool joinNext = s.value(u"IsPartOfWord"_s).toBool();
            words.append(LyricWord{
                .start = s.value(u"StartTime"_s).toDouble(),
                .end = s.value(u"EndTime"_s).toDouble(),
                .text = piece,
                .joinNext = joinNext,
            });
            text += piece;
            if (!joinNext) {
                text += u' ';
            }
        }
        return words;
    };

    for (const auto& value : content) {
        const QJsonObject entry = value.toObject();
        const QJsonObject part = entry.value(u"Lead"_s).toObject();
        QString text;
        const QList<LyricWord> words = readSyllables(part.value(u"Syllables"_s).toArray(), text);
        if (words.isEmpty()) {
            continue;
        }

        QList<LyricWord> background;
        const QJsonArray backing = entry.value(u"Background"_s).toArray();
        for (const auto& bv : backing) {
            QString unused;
            QList<LyricWord> more = readSyllables(bv.toObject().value(u"Syllables"_s).toArray(), unused);
            // Separate parts of the backing are separate words
            if (!background.isEmpty() && !more.isEmpty()) {
                background.last().joinNext = false;
            }
            background.append(more);
        }

        qreal end = words.last().end;
        for (const auto& w : std::as_const(background)) {
            end = std::max(end, w.end);
        }

        result.append(LyricLine{
            .time = part.value(u"StartTime"_s).toDouble(words.first().start),
            .text = text.trimmed(),
            .words = words,
            .background = background,
            .end = end,
            .interlude = false,
        });
    }

    return result;
}

QVector<LyricLine> Lyrics::parseLrc(const QString& text) {
    QVector<LyricLine> result;
    if (text.isEmpty()) {
        return result;
    }

    static const QRegularExpression k_timeRegex(u"\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]"_s);
    static const QStringList k_creditKeywords = {
        u"作词"_s,
        u"作曲"_s,
        u"编曲"_s,
        u"制作"_s,
        u"收录"_s,
        u"演奏"_s,
        u"词："_s,
        u"曲："_s,
        u"Lyricist"_s,
        u"Composer"_s,
        u"Arranger"_s,
        u"Producer"_s,
        u"Mixing"_s,
        u"Mastering"_s,
    };

    const QStringList lines = text.split(u'\n');
    for (const QString& line : lines) {
        QList<QRegularExpressionMatch> matches;
        auto it = k_timeRegex.globalMatch(line);
        while (it.hasNext()) {
            matches.append(it.next());
        }
        if (matches.isEmpty()) {
            continue;
        }

        QString lyric = line;
        lyric.replace(k_timeRegex, QString());
        lyric = lyric.trimmed();

        const qreal firstTime = matches.first().captured(1).toInt() * 60.0 + matches.first().captured(2).toDouble();

        if (firstTime < 20.0) {
            bool isCredit = false;
            for (const QString& k : k_creditKeywords) {
                if (lyric.contains(k, Qt::CaseInsensitive)) {
                    isCredit = true;
                    break;
                }
            }
            if (isCredit && (lyric.contains(u':') || lyric.contains(QChar(0xFF1A)) || lyric.size() < 25)) {
                continue;
            }
        }

        for (const auto& m : matches) {
            const qreal t = m.captured(1).toInt() * 60.0 + m.captured(2).toDouble();
            result.append(LyricLine{ .time = t, .text = lyric, .words = {}, .background = {}, .end = 0.0, .interlude = false });
        }
    }

    std::ranges::sort(result, [](const LyricLine& a, const LyricLine& b) {
        return a.time < b.time;
    });

    return result;
}

} // namespace caelestia::shell::services
