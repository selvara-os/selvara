/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "agentwatcher.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSocketNotifier>

#include <algorithm>
#include <limits>
#include <sys/inotify.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
// Of a log already long when first seen, only the end is read.
constexpr qint64 tailBytes = 8 * 1024 * 1024;
// A longer line (a picture inside a message) is skipped.
constexpr qsizetype longestLine = 8 * 1024 * 1024;
constexpr int mostWatches = 4096;
constexpr qint64 freshEndMs = 60 * 1000;

bool sameSessions(const QList<AgentSession> &a, const QList<AgentSession> &b)
{
    return a.size() == b.size() && std::equal(a.begin(), a.end(), b.begin(), [](const AgentSession &x, const AgentSession &y) {
               return x.key == y.key && x.folder == y.folder && x.startedAt == y.startedAt && x.pids == y.pids;
           });
}

// A folder as the process list names it, without links on the way.
QString resolved(const QString &folder)
{
    const QString real = QFileInfo(folder).canonicalFilePath();
    return real.isEmpty() ? folder : real;
}

bool related(const QString &a, const QString &b)
{
    return !a.isEmpty() && !b.isEmpty() && (a == b || a.startsWith(b + u'/') || b.startsWith(a + u'/'));
}
}

AgentWatcher::AgentWatcher(Options options, QObject *parent)
    : QObject(parent)
    , m_options(std::move(options))
    , m_settle(this)
    , m_liveness(this)
{
    m_settle.setSingleShot(true);
    m_settle.setInterval(200);
    connect(&m_settle, &QTimer::timeout, this, &AgentWatcher::flush);
    m_liveness.setInterval(m_options.livenessIntervalMs);
    connect(&m_liveness, &QTimer::timeout, this, &AgentWatcher::checkProcesses);
}

AgentWatcher::~AgentWatcher()
{
    stop();
}

int AgentWatcher::watchCount() const
{
    return m_watches.size();
}

bool AgentWatcher::polling() const
{
    return m_liveness.isActive();
}

QStringList AgentWatcher::presentProviders() const
{
    return m_present;
}

void AgentWatcher::start()
{
    stop();
    m_providers = agentProviders(m_options.places);
    for (int i = 0; i < m_providers.size(); ++i) {
        const AgentProvider &provider = m_providers.at(i);
        if (!agentPresent(provider, m_options.places)) {
            continue;
        }
        m_present << provider.id;
        if (m_inotify < 0) {
            m_inotify = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
            if (m_inotify < 0) {
                break;
            }
            m_notifier = new QSocketNotifier(m_inotify, QSocketNotifier::Read, this);
            connect(m_notifier, &QSocketNotifier::activated, this, &AgentWatcher::readEvents);
        }
        for (const QString &root : provider.roots) {
            if (QFileInfo(root).isDir()) {
                watchTree(i, root, provider.depth, true);
            }
        }
        if (provider.source == AgentSource::OpenCodeDatabase) {
            readDatabase(i, true);
        }
    }
    Q_EMIT providersChanged(m_present);
    checkProcesses();
}

void AgentWatcher::stop()
{
    m_settle.stop();
    m_liveness.stop();
    delete m_notifier;
    m_notifier = nullptr;
    if (m_inotify >= 0) {
        ::close(m_inotify);
        m_inotify = -1;
    }
    m_watches.clear();
    m_logs.clear();
    m_dirty.clear();
    m_dirtyDatabases.clear();
    m_present.clear();
    publish();
}

// existing: the folder was there at the start; what it holds is history. A
// folder made later is new work.
void AgentWatcher::watchTree(int provider, const QString &folder, int depth, bool existing)
{
    if (m_inotify < 0 || m_watches.size() >= mostWatches) {
        return;
    }
    const AgentProvider &of = m_providers.at(provider);
    const uint32_t mask = depth > 0 ? IN_CREATE | IN_MOVED_TO | IN_ONLYDIR
        : IN_CREATE | IN_MOVED_TO | IN_MODIFY | IN_DELETE | IN_ONLYDIR;
    const int watch = inotify_add_watch(m_inotify, QFile::encodeName(folder).constData(), mask);
    if (watch < 0) {
        return;
    }
    m_watches.insert(watch, {provider, folder, depth});
    if (depth > 0) {
        // The newest first, should there be more folders than are watched.
        const QStringList children = QDir(folder).entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Time);
        for (const QString &child : children) {
            watchTree(provider, folder + u'/' + child, depth - 1, existing);
        }
        return;
    }
    if (of.source != AgentSource::JsonLines) {
        return;
    }
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const QFileInfoList files = QDir(folder).entryInfoList(QDir::Files);
    for (const QFileInfo &file : files) {
        if (of.isLog(file.fileName()) && now - file.lastModified().toMSecsSinceEpoch() <= m_options.recentMs) {
            m_logs[file.filePath()].provider = provider;
            if (existing) {
                readLog(file.filePath(), true);
            } else {
                m_dirty.insert(file.filePath());
            }
        }
    }
}

void AgentWatcher::readEvents()
{
    alignas(inotify_event) char buffer[16 * 1024];
    while (true) {
        const ssize_t length = ::read(m_inotify, buffer, sizeof(buffer));
        if (length <= 0) {
            break;
        }
        for (ssize_t at = 0; at < length;) {
            const auto *event = reinterpret_cast<const inotify_event *>(buffer + at);
            at += sizeof(inotify_event) + event->len;
            if (event->mask & IN_Q_OVERFLOW) {
                for (auto it = m_logs.keyBegin(); it != m_logs.keyEnd(); ++it) {
                    m_dirty.insert(*it);
                }
                continue;
            }
            if (event->mask & IN_IGNORED) {
                m_watches.remove(event->wd);
                continue;
            }
            const auto found = m_watches.constFind(event->wd);
            if (found == m_watches.constEnd() || event->len == 0) {
                continue;
            }
            const Watch watch = *found;
            const AgentProvider &provider = m_providers.at(watch.provider);
            const QString name = QFile::decodeName(event->name);
            const QString path = watch.folder + u'/' + name;
            if (event->mask & IN_ISDIR) {
                if (watch.depth > 0 && (event->mask & (IN_CREATE | IN_MOVED_TO))) {
                    watchTree(watch.provider, path, watch.depth - 1, false);
                }
                continue;
            }
            if (watch.depth > 0 || !provider.isLog(name)) {
                continue;
            }
            if (provider.source == AgentSource::OpenCodeDatabase) {
                m_dirtyDatabases.insert(watch.provider);
            } else {
                if (!m_logs.contains(path)) {
                    m_logs[path].provider = watch.provider;
                }
                m_dirty.insert(path);
            }
        }
    }
    // Not restarted by later events: a log written without pause is still
    // read five times a second.
    if ((!m_dirty.isEmpty() || !m_dirtyDatabases.isEmpty()) && !m_settle.isActive()) {
        m_settle.start();
    }
}

void AgentWatcher::flush()
{
    if (m_inotify >= 0) {
        readEvents();
    }
    m_settle.stop();
    const QSet<QString> dirty = std::exchange(m_dirty, {});
    for (const QString &path : dirty) {
        readLog(path, false);
    }
    const QSet<int> databases = std::exchange(m_dirtyDatabases, {});
    for (int provider : databases) {
        readDatabase(provider, false);
    }
    // A turn that just opened gets its processes before it shows.
    for (auto it = m_logs.cbegin(); it != m_logs.cend(); ++it) {
        const bool shown = std::any_of(m_published.cbegin(), m_published.cend(), [&it](const AgentSession &session) {
            return session.key == it.key() && session.startedAt == it->turn.startedAt;
        });
        if (it->turn.open && !it->turn.ignored && !shown) {
            checkProcesses();
            return;
        }
    }
    publish();
}

void AgentWatcher::readLog(const QString &path, bool initial)
{
    const auto found = m_logs.find(path);
    if (found == m_logs.end()) {
        return;
    }
    Log &log = *found;
    const AgentProvider &provider = m_providers.at(log.provider);
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        m_logs.erase(found);
        return;
    }
    const qint64 size = file.size();
    if (size < log.offset) {
        // Written anew.
        const int index = log.provider;
        log = Log{};
        log.provider = index;
    }
    const qint64 modified = QFileInfo(path).lastModified().toMSecsSinceEpoch();
    const bool first = log.offset == 0;
    if (first && size > tailBytes) {
        // The head names the session in some formats.
        if (provider.id == u"codex"_s || provider.id == u"copilot"_s) {
            provider.parser(file.readLine(longestLine), log.turn, modified);
        }
        log.offset = size - tailBytes;
        log.skipping = true;
    }
    file.seek(log.offset);
    while (!file.atEnd()) {
        const QByteArray chunk = file.read(256 * 1024);
        if (chunk.isEmpty()) {
            break;
        }
        log.offset += chunk.size();
        qsizetype from = 0;
        while (true) {
            const qsizetype end = chunk.indexOf('\n', from);
            if (end < 0) {
                break;
            }
            if (!log.skipping) {
                log.rest.append(chunk.constData() + from, end - from);
                provider.parser(log.rest, log.turn, modified);
            }
            log.rest.clear();
            log.skipping = false;
            from = end + 1;
        }
        if (!log.skipping) {
            log.rest.append(chunk.constData() + from, chunk.size() - from);
            if (log.rest.size() > longestLine) {
                log.rest.clear();
                log.skipping = true;
            }
        }
    }
    if (log.turn.sessionId.isEmpty()) {
        log.turn.sessionId = provider.sessionFromPath(path);
    }
    settle(log, initial);
}

void AgentWatcher::readDatabase(int index, bool initial)
{
    const AgentProvider &provider = m_providers.at(index);
    QList<AgentTurn> turns;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (!readOpenCodeDatabase(provider.roots.first() + u"/opencode.db"_s, turns, now)) {
        return;
    }
    for (const AgentTurn &turn : std::as_const(turns)) {
        const QString key = provider.id + u':' + turn.sessionId;
        const bool known = m_logs.contains(key);
        if (!known && (!turn.open || now - turn.lastActivity > m_options.recentMs)) {
            // Over before it was seen.
            Log &log = m_logs[key];
            log.provider = index;
            log.turn = turn;
            log.turn.open = false;
            log.seenClosed = turn.closed;
            continue;
        }
        Log &log = m_logs[key];
        log.provider = index;
        // A turn given up here stays so until the database moves again.
        if (known && !log.turn.open && turn.open && turn.startedAt == log.turn.startedAt && turn.lastActivity <= log.turn.lastActivity) {
            continue;
        }
        log.turn = turn;
        settle(log, initial);
    }
}

// Says that a turn ended, once, for one that was seen to run or that opened
// and closed since the last read.
void AgentWatcher::settle(Log &log, bool initial)
{
    const bool ended = log.turn.closed != log.seenClosed && !log.turn.open;
    // An old end read for the first time is history.
    if (!initial && ended && log.turn.outcome == AgentTurn::Finished && !log.turn.ignored
        && QDateTime::currentMSecsSinceEpoch() - log.turn.endedAt < freshEndMs) {
        Q_EMIT turnFinished(describe(QString(), log));
    }
    log.seenClosed = log.turn.closed;
}

AgentSession AgentWatcher::describe(const QString &key, const Log &log) const
{
    const AgentProvider &provider = m_providers.at(log.provider);
    AgentSession session;
    session.key = key;
    session.provider = provider.id;
    session.name = provider.name;
    session.folder = QDir::cleanPath(log.turn.cwd) == QDir::cleanPath(m_options.places.home) ? u"~"_s : QFileInfo(log.turn.cwd).fileName();
    session.startedAt = log.turn.startedAt;
    session.endedAt = log.turn.endedAt;
    session.pids = log.pids;
    return session;
}

void AgentWatcher::publish()
{
    QList<AgentSession> sessions;
    for (auto it = m_logs.cbegin(); it != m_logs.cend(); ++it) {
        if (it->turn.open && !it->turn.ignored) {
            sessions.append(describe(it.key(), *it));
        }
    }
    std::sort(sessions.begin(), sessions.end(), [](const AgentSession &a, const AgentSession &b) {
        return a.startedAt != b.startedAt ? a.startedAt < b.startedAt : a.key < b.key;
    });
    if (sessions.isEmpty()) {
        m_liveness.stop();
    } else if (!m_liveness.isActive()) {
        m_liveness.start();
    }
    if (!sameSessions(sessions, m_published)) {
        m_published = sessions;
        Q_EMIT sessionsChanged(sessions);
    }
}

// This user's processes of an agent: its command run directly, or a script
// of that name run by an interpreter.
QList<AgentWatcher::Process> AgentWatcher::processesOf(const AgentProvider &provider) const
{
    QList<Process> found;
    const uint uid = getuid();
    const QStringList entries = QDir(m_options.processDirectory).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &entry : entries) {
        bool number = false;
        const int pid = entry.toInt(&number);
        if (!number) {
            continue;
        }
        const QString folder = m_options.processDirectory + u'/' + entry;
        if (QFileInfo(folder).ownerId() != uid) {
            continue;
        }
        QFile line(folder + u"/cmdline"_s);
        if (!line.open(QIODevice::ReadOnly)) {
            continue;
        }
        // Only the names of the first two words are looked at.
        const QList<QByteArray> words = line.read(4096).split('\0');
        bool matches = false;
        for (int i = 0; i < std::min<int>(2, words.size()) && !matches; ++i) {
            const QString word = QFile::decodeName(words.at(i));
            matches = provider.commands.contains(QFileInfo(word).fileName())
                || (i == 1 && word.contains(u"/claude-code/"_s) && provider.id == u"claude"_s)
                || (i == 1 && word.endsWith(u".js"_s) && word.contains(u'/' + provider.id + u'/'));
        }
        if (!matches) {
            continue;
        }
        const QList<int> parents = parentsOf(pid);
        found.append({pid, parents.value(1), QFileInfo(folder + u"/cwd"_s).symLinkTarget()});
    }
    return found;
}

QList<int> AgentWatcher::parentsOf(int pid) const
{
    QList<int> chain;
    while (pid > 1 && chain.size() < 12 && !chain.contains(pid)) {
        chain.append(pid);
        QFile file(m_options.processDirectory + u'/' + QString::number(pid) + u"/stat"_s);
        if (!file.open(QIODevice::ReadOnly)) {
            break;
        }
        const QByteArray stat = file.read(1024);
        // "pid (name) state parent ...": the name may hold spaces.
        const QList<QByteArray> fields = stat.mid(stat.lastIndexOf(')') + 2).split(' ');
        pid = fields.value(1).toInt();
    }
    return chain;
}

void AgentWatcher::checkProcesses()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    QHash<int, QList<Process>> processes;
    for (Log &log : m_logs) {
        if (!log.turn.open || log.turn.ignored) {
            continue;
        }
        if (!processes.contains(log.provider)) {
            processes.insert(log.provider, processesOf(m_providers.at(log.provider)));
        }
        const QList<Process> &running = processes[log.provider];
        // The process in the session's folder, else in the nearest one, and
        // of two alike the newer. One started in the home folder says
        // nothing of a session elsewhere.
        const QString folder = resolved(log.turn.cwd);
        const QString home = resolved(m_options.places.home);
        const Process *own = nullptr;
        qsizetype best = -1;
        for (const Process &process : running) {
            const bool exact = process.cwd == folder;
            if (!related(process.cwd, folder) || (!exact && process.cwd == home)) {
                continue;
            }
            const qsizetype score = exact ? std::numeric_limits<qsizetype>::max() : std::min(process.cwd.size(), folder.size());
            if (score > best || (score == best && process.pid > own->pid)) {
                own = &process;
                best = score;
            }
        }
        const qint64 quiet = now - log.turn.lastActivity;
        const bool dead = running.isEmpty() || (!own && quiet > (log.turn.tools.isEmpty() ? m_options.quietMs : m_options.quietToolMs));
        if (dead) {
            log.pids.clear();
            log.turn.close(log.turn.lastActivity, AgentTurn::Dropped);
        } else {
            log.pids = own ? parentsOf(own->pid) : QList<int>();
        }
    }
    // OpenCode: a turn waiting between two steps settles with time.
    for (int i = 0; i < m_providers.size(); ++i) {
        if (m_providers.at(i).source == AgentSource::OpenCodeDatabase && processes.contains(i)) {
            readDatabase(i, false);
        }
    }
    publish();
}
