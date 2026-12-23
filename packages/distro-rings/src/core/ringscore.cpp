// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "ringscore.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QProcess>
#include <QSet>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{

QString readFile(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(file.readAll());
}

QHash<QString, QString> readKeys(const QString &path)
{
    QHash<QString, QString> keys;
    const QStringList lines = readFile(path).split(u'\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const qsizetype equals = line.indexOf(u'=');
        if (equals > 0) {
            keys.insert(line.left(equals), line.mid(equals + 1));
        }
    }
    return keys;
}

// The user's language as the helper writes it: it, fr, de, es, nl or "".
QString language()
{
    const QStringList languages = QLocale::system().uiLanguages();
    for (const QString &name : languages) {
        const QString code = name.left(2).toLower();
        if (code == u"it"_s || code == u"fr"_s || code == u"de"_s || code == u"es"_s || code == u"nl"_s) {
            return code;
        }
        if (code == u"en"_s) {
            return {};
        }
    }
    return {};
}

} // namespace

RingsCore::RingsCore(QObject *parent)
    : QObject(parent)
{
    // Several files change at once: read them when the helper is done.
    m_settle.setSingleShot(true);
    m_settle.setInterval(150);
    connect(&m_settle, &QTimer::timeout, this, &RingsCore::reload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_settle, qOverload<>(&QTimer::start));
    reload();
}

RingsCore::~RingsCore() = default;

QString RingsCore::helperPath()
{
    return u"/usr/libexec/@DISTRO_ID@/rings"_s;
}

QString RingsCore::runDir()
{
    // RINGS_RUN_DIR: the folder of the test sessions' sample data (read
    // only data: the helper's answers are never taken from anywhere else).
    const QString test = qEnvironmentVariable("RINGS_RUN_DIR");
    return test.isEmpty() ? u"/run/@DISTRO_ID@/rings"_s : test;
}

bool RingsCore::helperAvailable() const
{
    return QFileInfo(helperPath()).isExecutable() && !QStandardPaths::findExecutable(u"pkexec"_s).isEmpty();
}

bool RingsCore::goingBackIsNews(const QDateTime &wentBack, const QDateTime &now, const QVariantList &rings)
{
    constexpr qint64 daySeconds = 24 * 60 * 60;
    if (!wentBack.isValid() || wentBack.secsTo(now) > daySeconds) {
        return false;
    }
    for (const QVariant &entry : rings) {
        const QVariantMap ring = entry.toMap();
        if (ring.value(u"kind"_s).toString() == u"update"_s && ring.value(u"time"_s).toDateTime() > wentBack) {
            return false;
        }
    }
    return true;
}

void RingsCore::watch()
{
    const QStringList dirs = m_watcher.directories();
    if (!dirs.contains(runDir()) && QFileInfo(runDir()).isDir()) {
        m_watcher.addPath(runDir());
    }
    // Until the helper has written anything, its parent.
    const QString parent = QFileInfo(runDir()).absolutePath();
    if (!QFileInfo(runDir()).isDir() && !dirs.contains(parent) && QFileInfo(parent).isDir()) {
        m_watcher.addPath(parent);
    }
}

void RingsCore::reload()
{
    watch();
    const auto status = readKeys(runDir() + u"/status"_s);
    m_supported = status.value(u"supported"_s) == u"1"_s;
    m_reason = m_supported ? QString() : status.value(u"reason"_s);
    m_automatic = status.value(u"automatic"_s, u"on"_s) != u"off"_s;
    m_limit = status.value(u"limit"_s, u"10"_s).toInt();
    m_freeShare = status.value(u"free"_s, u"10"_s).toInt();
    m_available = status.value(u"available"_s).toLongLong();
    m_size = status.value(u"size"_s).toLongLong();
    m_attention = status.value(u"attention"_s, u"none"_s);
    m_pending = status.value(u"pending"_s);
    m_offer = status.value(u"offer"_s);
    const qint64 offerTime = status.value(u"offer_time"_s).toLongLong();
    m_offerTime = offerTime > 0 ? QDateTime::fromSecsSinceEpoch(offerTime) : QDateTime();
    m_pendingSource = status.value(u"pending_source"_s);
    const qint64 pendingTime = status.value(u"pending_time"_s).toLongLong();
    m_pendingTime = pendingTime > 0 ? QDateTime::fromSecsSinceEpoch(pendingTime) : QDateTime();
    m_stale = status.value(u"stale"_s);
    m_staleReason = status.value(u"stale_reason"_s);
    m_resultKind = status.value(u"result_kind"_s);
    m_resultReason = status.value(u"result_reason"_s);
    m_resultSource = status.value(u"result_source"_s);
    m_booted = status.value(u"booted"_s);
    m_protected = status.value(u"protected"_s);
    m_resultRing = status.value(u"result_ring"_s);
    m_resultWayBack = status.value(u"result_wayback"_s);
    const qint64 resultTime = status.value(u"result_time"_s).toLongLong();
    m_resultTime = resultTime > 0 ? QDateTime::fromSecsSinceEpoch(resultTime) : QDateTime();

    m_rings.clear();
    const QStringList lines = readFile(runDir() + u"/list"_s).split(u'\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList fields = line.split(u'\t');
        if (fields.size() < 7) {
            continue;
        }
        m_rings.append(QVariantMap{
            {u"name"_s, fields[0]},
            {u"time"_s, QDateTime::fromSecsSinceEpoch(fields[1].toLongLong())},
            {u"kind"_s, fields[2]},
            {u"protected"_s, fields[3] == u"1"_s},
            {u"bootable"_s, fields[4] == u"1"_s},
            {u"from"_s, fields[5]},
            {u"note"_s, fields.mid(6).join(u' ')},
        });
    }
    Q_EMIT changed();
}

QVariantMap RingsCore::ring(const QString &name) const
{
    for (const QVariant &value : m_rings) {
        const QVariantMap map = value.toMap();
        if (map.value(u"name"_s).toString() == name) {
            return map;
        }
    }
    return {};
}

QVariantMap RingsCore::changes(const QString &name) const
{
    QVariantMap result;
    if (name.contains(u'/') || name.isEmpty()) {
        return result;
    }
    const QString lang = language();
    int updates = 0;
    int added = 0;
    int removed = 0;
    QStringList updated;
    QStringList settings;
    // Per desktop id: the name in the default language and in the user's.
    QHash<QString, QHash<QString, QString>> appsAdded;
    QHash<QString, QHash<QString, QString>> appsRemoved;
    QStringList addedOrder;
    QStringList removedOrder;
    bool untilNow = false;

    const QStringList lines = readFile(runDir() + u"/changes/"_s + name).split(u'\n', Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const QStringList f = line.split(u'\t');
        const QString &kind = f.first();
        if (kind == u"against"_s && f.size() > 1) {
            untilNow = f[1] == u"now"_s;
        } else if (kind == u"updated"_s && f.size() >= 4) {
            ++updates;
            updated.append(f[1] + u' ' + f[2] + u" → "_s + f[3]);
        } else if (kind == u"added"_s) {
            ++added;
        } else if (kind == u"removed"_s) {
            ++removed;
        } else if ((kind.endsWith(u"-added"_s) || kind.endsWith(u"-removed"_s)) && (kind.startsWith(u"app-"_s) || kind.startsWith(u"flatpak-"_s))
                   && f.size() >= 4) {
            const bool isAdded = kind.endsWith(u"-added"_s);
            auto &apps = isAdded ? appsAdded : appsRemoved;
            auto &order = isAdded ? addedOrder : removedOrder;
            if (!apps.contains(f[1])) {
                order.append(f[1]);
            }
            apps[f[1]].insert(f[2], f.mid(3).join(u'\t'));
        } else if (kind.startsWith(u"setting-"_s) && f.size() >= 2) {
            settings.append(f[1]);
        }
    }

    const auto names = [&lang](const QHash<QString, QHash<QString, QString>> &apps, const QStringList &order) {
        QStringList list;
        QSet<QString> seen;
        for (const QString &id : order) {
            const auto &byLanguage = apps.value(id);
            QString shown = byLanguage.value(lang);
            if (shown.isEmpty()) {
                shown = byLanguage.value(QString());
            }
            if (!shown.isEmpty() && !seen.contains(shown)) {
                seen.insert(shown);
                list.append(shown);
            }
        }
        list.sort(Qt::CaseInsensitive);
        return list;
    };

    result.insert(u"updates"_s, updates);
    result.insert(u"updated"_s, updated);
    result.insert(u"packagesAdded"_s, added);
    result.insert(u"packagesRemoved"_s, removed);
    result.insert(u"appsAdded"_s, names(appsAdded, addedOrder));
    result.insert(u"appsRemoved"_s, names(appsRemoved, removedOrder));
    result.insert(u"settings"_s, settings);
    result.insert(u"untilNow"_s, untilNow);
    result.insert(u"known"_s, !lines.isEmpty());
    return result;
}

QVariantMap RingsCore::changesSince(const QString &name) const
{
    QStringList added;
    QStringList removed;
    QSet<QString> settings;
    int updates = 0;
    int packagesAdded = 0;
    int packagesRemoved = 0;
    bool from = false;
    for (const QVariant &value : m_rings) {
        const QString ringName = value.toMap().value(u"name"_s).toString();
        from = from || ringName == name;
        if (!from) {
            continue;
        }
        const QVariantMap step = changes(ringName);
        updates += step.value(u"updates"_s).toInt();
        packagesAdded += step.value(u"packagesAdded"_s).toInt();
        packagesRemoved += step.value(u"packagesRemoved"_s).toInt();
        for (const QString &app : step.value(u"appsAdded"_s).toStringList()) {
            if (removed.contains(app)) {
                removed.removeAll(app);
            } else if (!added.contains(app)) {
                added.append(app);
            }
        }
        for (const QString &app : step.value(u"appsRemoved"_s).toStringList()) {
            if (added.contains(app)) {
                added.removeAll(app);
            } else if (!removed.contains(app)) {
                removed.append(app);
            }
        }
        for (const QString &path : step.value(u"settings"_s).toStringList()) {
            settings.insert(path);
        }
    }
    QStringList settingsList(settings.begin(), settings.end());
    settingsList.sort();
    added.sort(Qt::CaseInsensitive);
    removed.sort(Qt::CaseInsensitive);
    return {
        {u"updates"_s, updates},
        {u"packagesAdded"_s, packagesAdded},
        {u"packagesRemoved"_s, packagesRemoved},
        {u"appsAdded"_s, added},
        {u"appsRemoved"_s, removed},
        {u"settings"_s, settingsList},
    };
}

QString RingsCore::runHelper(const QStringList &arguments, bool *ok, int *exitCode)
{
    QProcess process;
    process.start(u"pkexec"_s, QStringList{helperPath()} + arguments);
    const bool finished = process.waitForFinished(5 * 60 * 1000);
    const int code = finished && process.exitStatus() == QProcess::NormalExit ? process.exitCode() : -1;
    if (exitCode) {
        *exitCode = code;
    }
    if (ok) {
        *ok = code == 0;
    }
    return QString::fromUtf8(process.readAllStandardOutput()).trimmed();
}

void RingsCore::run(const QString &action, const QStringList &arguments)
{
    if (m_busy || !helperAvailable()) {
        Q_EMIT finished(action, false, -1, QString());
        return;
    }
    m_busy = true;
    Q_EMIT busyChanged();
    m_process = new QProcess(this);
    connect(m_process, &QProcess::finished, this, [this, action](int exitCode, QProcess::ExitStatus status) {
        const int code = status == QProcess::NormalExit ? exitCode : -1;
        const QString output = QString::fromUtf8(m_process->readAllStandardOutput()).trimmed();
        m_process->deleteLater();
        m_process = nullptr;
        m_busy = false;
        Q_EMIT busyChanged();
        reload();
        Q_EMIT finished(action, code == 0, code, output);
    });
    connect(m_process, &QProcess::errorOccurred, this, [this, action](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) {
            return;
        }
        m_process->deleteLater();
        m_process = nullptr;
        m_busy = false;
        Q_EMIT busyChanged();
        Q_EMIT finished(action, false, -1, QString());
    });
    m_process->start(u"pkexec"_s, QStringList{helperPath(), action} + arguments);
}

void RingsCore::refresh()
{
    run(u"index"_s, {});
}

void RingsCore::newRing(const QString &note)
{
    run(u"take"_s, {u"manual"_s, note.simplified().left(200)});
}

void RingsCore::deleteRing(const QString &name)
{
    run(u"delete"_s, {name});
}

void RingsCore::goBack(const QString &name)
{
    run(u"schedule"_s, {name, name == m_offer ? u"driver-failure"_s : u"app"_s});
}

void RingsCore::cancelGoBack()
{
    run(u"cancel"_s, {});
}

void RingsCore::restartNow()
{
    QDBusConnection::sessionBus().asyncCall(
        QDBusMessage::createMethodCall(u"org.kde.Shutdown"_s, u"/Shutdown"_s, u"org.kde.Shutdown"_s, u"logoutAndReboot"_s));
}

void RingsCore::setAutomatic(bool on)
{
    run(u"set"_s, {u"automatic"_s, on ? u"on"_s : u"off"_s});
}

void RingsCore::setLimit(int limit)
{
    run(u"set"_s, {u"limit"_s, QString::number(qBound(1, limit, 100))});
}

void RingsCore::setFreeShare(int percent)
{
    run(u"set"_s, {u"free"_s, QString::number(qBound(1, percent, 50))});
}
