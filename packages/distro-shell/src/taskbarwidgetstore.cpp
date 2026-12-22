/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "taskbarwidgetstore.h"

#include "islandsources.h"
#include "taskbarwidgets.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QStorageInfo>

#include <memory>

using namespace Qt::StringLiterals;

namespace
{
QVariantMap driveOf(const QStorageInfo &volume)
{
    const qint64 total = volume.bytesTotal();
    const qint64 available = volume.bytesAvailable();
    return {{u"name"_s, volume.displayName()},
            {u"path"_s, volume.rootPath()},
            {u"size"_s, total},
            {u"available"_s, available},
            {u"percent"_s, int(100 * (total - available) / total)}};
}

// The drive of the person's files first, then the other drives of this
// computer, each once.
QVariantList readDrives(const QString &home)
{
    QVariantList list;
    QSet<QByteArray> devices;
    const auto add = [&](const QStorageInfo &volume) {
        if (volume.isValid() && volume.isReady() && volume.bytesTotal() > 0 && !devices.contains(volume.device())) {
            devices.insert(volume.device());
            list.append(driveOf(volume));
        }
    };
    add(QStorageInfo(home));
    const auto volumes = QStorageInfo::mountedVolumes();
    for (const QStorageInfo &volume : volumes) {
        const QString path = volume.rootPath();
        if (volume.device().startsWith("/dev/") && !volume.isReadOnly() && !path.startsWith(u"/boot"_s)) {
            add(volume);
        }
    }
    return list;
}
}

TaskbarWidgetStore::Options TaskbarWidgetStore::sessionOptions()
{
    return {KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s),
            QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/calendar"_s,
            QDir::homePath()};
}

TaskbarWidgetStore::TaskbarWidgetStore(Options options, QObject *parent)
    : QObject(parent)
    , m_options(std::move(options))
    , m_watcher(KConfigWatcher::create(m_options.config))
{
    connect(m_watcher.data(), &KConfigWatcher::configChanged, this, [this](const KConfigGroup &group) {
        if (group.name() == u"Taskbar"_s || group.name() == u"TopBar"_s || group.name() == u"TaskbarTray"_s) {
            reload();
        }
    });
    m_networkTimer.setInterval(m_options.networkIntervalMs);
    connect(&m_networkTimer, &QTimer::timeout, this, &TaskbarWidgetStore::readNetwork);
    m_timer.setInterval(m_options.intervalMs);
    connect(&m_timer, &QTimer::timeout, this, &TaskbarWidgetStore::refresh);
    reload();
}

TaskbarWidgetStore::~TaskbarWidgetStore()
{
    for (const QPointer<QThread> &reader : std::as_const(m_readers)) {
        if (reader) {
            reader->wait();
        }
    }
}

QStringList TaskbarWidgetStore::ids() const
{
    return m_ids;
}

QStringList TaskbarWidgetStore::trayPinned() const
{
    return m_pinned;
}

QVariantList TaskbarWidgetStore::disks() const
{
    return m_disks;
}

QVariantMap TaskbarWidgetStore::appointment() const
{
    return m_appointment;
}

QString TaskbarWidgetStore::calendarDirectory() const
{
    return m_options.calendarDirectory;
}

void TaskbarWidgetStore::ensureCalendarDirectory() const
{
    QDir().mkpath(m_options.calendarDirectory);
}

void TaskbarWidgetStore::reload()
{
    const QStringList ids = TaskbarWidgetList::read(m_options.config);
    const QStringList pinned = m_options.config->group(u"TaskbarTray"_s).readEntry("Pinned", QStringList());
    if (ids != m_ids) {
        m_ids = ids;
        Q_EMIT idsChanged();
    }
    if (pinned != m_pinned) {
        m_pinned = pinned;
        Q_EMIT trayPinnedChanged();
    }
}

void TaskbarWidgetStore::setShown(const QString &id, bool shown)
{
    TaskbarWidgetList::setShown(m_options.config, id, shown);
    reload();
}

void TaskbarWidgetStore::setTrayPinned(const QString &key, bool pinned)
{
    if (key.isEmpty() || m_pinned.contains(key) == pinned) {
        return;
    }
    QStringList keys = m_pinned;
    if (pinned) {
        keys.append(key);
    } else {
        keys.removeAll(key);
    }
    KConfigGroup group = m_options.config->group(u"TaskbarTray"_s);
    group.writeEntry("Pinned", keys, KConfig::Notify);
    group.sync();
    reload();
}

bool TaskbarWidgetStore::watching(const QString &what) const
{
    return !m_viewers.value(what).isEmpty();
}

void TaskbarWidgetStore::watch(QObject *viewer, const QString &what, bool on)
{
    if (!viewer || (what != u"disk"_s && what != u"appointment"_s && what != u"network"_s && what != u"uptime"_s)) {
        return;
    }
    QSet<QObject *> &viewers = m_viewers[what];
    if (on && !viewers.contains(viewer)) {
        const bool first = viewers.isEmpty();
        viewers.insert(viewer);
        // One connection for each viewer and figure, undone on its own.
        m_gone.insert({viewer, what}, connect(viewer, &QObject::destroyed, this, [this, what](QObject *gone) {
            m_viewers[what].remove(gone);
            m_gone.remove({gone, what});
            follow();
        }));
        follow();
        if (first) {
            if (what == u"network"_s) {
                readNetwork();
            } else if (what == u"uptime"_s) {
                readUptime();
            } else {
                read(what);
            }
        }
    } else if (!on && viewers.remove(viewer)) {
        disconnect(m_gone.take({viewer, what}));
        follow();
    }
}

// The timers run only while something shows what they read.
void TaskbarWidgetStore::follow()
{
    const bool slow = watching(u"disk"_s) || watching(u"appointment"_s) || watching(u"uptime"_s);
    if (slow != m_timer.isActive()) {
        slow ? m_timer.start() : m_timer.stop();
    }
    const bool network = watching(u"network"_s);
    if (network != m_networkTimer.isActive()) {
        network ? m_networkTimer.start() : m_networkTimer.stop();
        if (!network) {
            // The next speed starts from new readings.
            m_counters.clear();
            if (!m_network.isEmpty()) {
                m_network.clear();
                Q_EMIT networkChanged();
            }
        }
    }
}

void TaskbarWidgetStore::refresh()
{
    for (const QString &what : {u"disk"_s, u"appointment"_s}) {
        if (watching(what)) {
            read(what);
        }
    }
    if (watching(u"uptime"_s)) {
        readUptime();
    }
}

// The kernel's own counters, in memory: no card or connection is asked.
void TaskbarWidgetStore::readNetwork()
{
    QFile file(m_options.networkFile);
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    QHash<QString, QPair<quint64, quint64>> now;
    const QList<QByteArray> lines = file.readAll().split('\n');
    for (const QByteArray &line : lines) {
        const qsizetype colon = line.indexOf(':');
        if (colon < 0) {
            continue;
        }
        const QString card = QString::fromUtf8(line.left(colon).trimmed());
        const QList<QByteArray> fields = line.mid(colon + 1).simplified().split(' ');
        // Only the computer's own cards: a bridge or a tunnel would count
        // the same data twice.
        if (fields.size() >= 9 && QFileInfo::exists(m_options.networkCards + u'/' + card + u"/device"_s)) {
            now.insert(card, {fields.at(0).toULongLong(), fields.at(8).toULongLong()});
        }
    }
    const qint64 elapsed = m_networkClock.isValid() ? m_networkClock.restart() : (m_networkClock.start(), 0);
    if (!m_counters.isEmpty() && elapsed > 0) {
        quint64 down = 0;
        quint64 up = 0;
        for (auto it = now.cbegin(); it != now.cend(); ++it) {
            const auto before = m_counters.constFind(it.key());
            if (before != m_counters.constEnd() && it->first >= before->first && it->second >= before->second) {
                down += it->first - before->first;
                up += it->second - before->second;
            }
        }
        const QVariantMap speed{{u"down"_s, double(down) * 1000 / elapsed}, {u"up"_s, double(up) * 1000 / elapsed}};
        if (speed != m_network) {
            m_network = speed;
            Q_EMIT networkChanged();
        }
    }
    m_counters = now;
}

void TaskbarWidgetStore::readUptime()
{
    QFile file(m_options.uptimeFile);
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    const qint64 seconds = qint64(file.readAll().split(' ').value(0).toDouble());
    if (seconds != m_uptime) {
        m_uptime = seconds;
        Q_EMIT uptimeChanged();
    }
}

QStringList TaskbarWidgetStore::allIds() const
{
    return TaskbarWidgetList::allIds();
}

QVariantMap TaskbarWidgetStore::network() const
{
    return m_network;
}

qint64 TaskbarWidgetStore::uptime() const
{
    return m_uptime;
}

// Off the main thread: a drive that does not answer must not stop the bar.
void TaskbarWidgetStore::read(const QString &what)
{
    if (m_readers.value(what)) {
        return;
    }
    const bool disk = what == u"disk"_s;
    auto drives = std::make_shared<QVariantList>();
    auto next = std::make_shared<QVariantMap>();
    QThread *reader = QThread::create([disk, drives, next, home = m_options.homeDirectory, calendar = m_options.calendarDirectory] {
        if (disk) {
            *drives = readDrives(home);
        } else {
            *next = CalendarEvents::nextAfter(calendar, QDateTime::currentDateTime());
        }
    });
    reader->setParent(this);
    m_readers.insert(what, reader);
    connect(reader, &QThread::finished, this, [this, disk, drives, next, reader, what] {
        m_readers.remove(what);
        reader->deleteLater();
        if (disk) {
            if (*drives != m_disks) {
                m_disks = *drives;
                Q_EMIT disksChanged();
            }
        } else if (*next != m_appointment) {
            m_appointment = *next;
            Q_EMIT appointmentChanged();
        }
    });
    reader->start(QThread::LowPriority);
}
