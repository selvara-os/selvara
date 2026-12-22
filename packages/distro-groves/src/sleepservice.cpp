/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "sleepservice.h"

#include "cgroup.h"
#include "sockets.h"
#include "systemd.h"
#include "unitname.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDBusConnection>
#include <QDBusPendingCallWatcher>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QSaveFile>
#include <QStandardPaths>

#include <memory>
#include <utility>
#include <sys/xattr.h>

using namespace Qt::Literals::StringLiterals;

Q_LOGGING_CATEGORY(lcSleep, "groves.sleep", QtInfoMsg)

namespace
{
// The hint systemd-oomd reads on a cgroup owned by the user it watches
// (systemd.resource-control(5), ManagedOOMPreference=; oomd-util.c of 257):
// a sleeping app is chosen after the others when memory pressure must be
// relieved. systemd sets the same attribute when the unit property is set;
// it is also written here because systemd applies it only when it sets up
// the cgroup.
constexpr char oomAvoidAttribute[] = "user.oomd_avoid";

// With nothing asleep and nothing being watched, the service leaves; D-Bus
// starts it again on the next call.
constexpr int idleMs = 60000;

void setAvoid(const QString &cgroupDir, bool avoid)
{
    const QByteArray path = QFile::encodeName(cgroupDir);
    if (avoid) {
        if (::setxattr(path.constData(), oomAvoidAttribute, "1", 1, 0) != 0) {
            qCWarning(lcSleep) << "cannot mark" << cgroupDir << "for systemd-oomd:" << strerror(errno);
        }
    } else {
        ::removexattr(path.constData(), oomAvoidAttribute);
    }
}
}

SleepService::SleepService(bool checkOnly, QObject *parent)
    : QObject(parent)
    , m_checkOnly(checkOnly)
{
    connect(&m_media, &MediaWatch::readyChanged, this, [this] {
        const auto waiting = std::exchange(m_waitingForMedia, {});
        for (const auto &run : waiting) {
            run();
        }
    });
    // A stream that stops is the moment an app kept awake for it can sleep.
    connect(&m_media, &MediaWatch::changed, this, [this] {
        if (!m_awake.isEmpty()) {
            QTimer::singleShot(100, this, &SleepService::recheck);
        }
    });
    m_recheck.setInterval(Rules::recheckMs);
    connect(&m_recheck, &QTimer::timeout, this, &SleepService::recheck);
    m_idle.setSingleShot(true);
    m_idle.setInterval(idleMs);
    connect(&m_idle, &QTimer::timeout, this, [this] {
        if (m_asleep.isEmpty() && m_awake.isEmpty() && m_busy.isEmpty()) {
            Q_EMIT idle();
        } else {
            m_idle.start();
        }
    });
    if (!m_checkOnly) {
        m_idle.start();
    }
}

QString SleepService::recordFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + u"/" DISTRO_ID "-groves/asleep"_s;
}

void SleepService::writeRecord() const
{
    QStringList units = m_asleep.keys();
    for (const QString &busy : m_busy) {
        if (!units.contains(busy)) {
            units.append(busy);
        }
    }
    units.sort();
    const QString file = recordFile();
    QDir().mkpath(QFileInfo(file).path());
    QSaveFile out(file);
    if (out.open(QIODevice::WriteOnly)) {
        out.write(units.join(u'\n').toUtf8() + (units.isEmpty() ? "" : "\n"));
        out.commit();
    }
}

int SleepService::wakeRecorded()
{
    QFile in(recordFile());
    if (!in.open(QIODevice::ReadOnly)) {
        return 0;
    }
    int failed = 0;
    const QList<QByteArray> lines = in.readAll().split('\n');
    in.close();
    for (const QByteArray &line : lines) {
        const QString unit = QString::fromUtf8(line.trimmed());
        if (!UnitName::isApp(unit)) {
            continue;
        }
        QString error;
        const QString cgroup = Systemd::controlGroup(unit, &error);
        if (cgroup.isEmpty()) {
            continue; // gone
        }
        if (!Systemd::thawNow(unit, &error) && CGroup::isFrozen(CGroup::directory(cgroup))) {
            qCWarning(lcSleep) << "cannot wake" << unit << error;
            ++failed;
            continue;
        }
        setAvoid(CGroup::directory(cgroup), false);
        Systemd::setOomPreference(unit, u"none"_s).waitForFinished();
        qCInfo(lcSleep) << "woke" << unit << "left asleep by an earlier run";
    }
    if (failed == 0) {
        QFile::remove(in.fileName());
    }
    return failed;
}

void SleepService::wakeAllNow()
{
    for (const Unit &u : std::as_const(m_asleep)) {
        QString error;
        if (!Systemd::thawNow(u.name, &error)) {
            qCWarning(lcSleep) << "cannot wake" << u.name << error;
            continue;
        }
        setAvoid(u.cgroupDir, false);
        Systemd::setOomPreference(u.name, u.oomPreference).waitForFinished();
    }
    m_asleep.clear();
    m_awake.clear();
    m_busy.clear();
    writeRecord();
}

void SleepService::touch()
{
    if (!m_checkOnly) {
        m_idle.start();
    }
}

QStringList SleepService::keepRunning() const
{
    KSharedConfig::Ptr config = KSharedConfig::openConfig(QStringLiteral(DISTRO_ID "-grovesrc"), KConfig::SimpleConfig);
    config->reparseConfiguration();
    return config->group(u"Sleep"_s).readEntry("KeepRunning", QStringList());
}

bool SleepService::resolve(const QString &name, Unit *unit, QString *error) const
{
    if (!UnitName::isApp(name)) {
        *error = u"not-an-app"_s;
        return false;
    }
    const QString cgroup = Systemd::controlGroup(name, error);
    if (cgroup.isEmpty()) {
        return false;
    }
    // Only units under the user's app.slice: never the desktop
    // (session.slice) or anything of the system.
    if (!cgroup.contains(u"/app.slice/"_s)) {
        *error = u"not-an-app"_s;
        return false;
    }
    unit->name = name;
    unit->appId = UnitName::appId(name);
    unit->cgroupDir = CGroup::directory(cgroup);
    return !unit->cgroupDir.isEmpty();
}

Activity SleepService::instantActivity(const Unit &unit) const
{
    Activity a;
    a.keepRunning = keepRunning().contains(unit.appId);

    const QList<pid_t> processes = CGroup::processes(unit.cgroupDir);
    const QSet<pid_t> pids(processes.cbegin(), processes.cend());
    const bool flatpak = UnitName::isFlatpak(unit.name);
    for (const MediaWatch::Stream &s : m_media.running()) {
        bool mine = flatpak && !s.flatpakAppId.isEmpty() && s.flatpakAppId == unit.appId;
        for (const pid_t pid : s.pids) {
            mine = mine || pids.contains(pid);
        }
        if (!mine) {
            continue;
        }
        if (s.kind == MediaWatch::Kind::Capture) {
            a.capturing = true;
        } else {
            a.playingAudio = true;
        }
    }

    const auto connections = Sockets::established();
    if (!connections) {
        // Not knowing is not a reason to stop a download.
        qCWarning(lcSleep) << "cannot read the TCP connections; keeping" << unit.name << "awake";
        a.network = true;
    } else {
        a.network = Sockets::recentTraffic(*connections, CGroup::ids(unit.cgroupDir), Rules::networkWindowMs);
    }
    return a;
}

void SleepService::evaluate(const QString &name, const std::function<void(Rules::Reason, Activity, quint64)> &done)
{
    Unit unit = m_awake.contains(name) ? m_awake.value(name) : Unit{};
    if (unit.name.isEmpty()) {
        QString error;
        if (!resolve(name, &unit, &error)) {
            done(Rules::Reason::None, {}, 0);
            return;
        }
    }
    const Activity now = instantActivity(unit);
    if (Rules::reason(now) != Rules::Reason::None) {
        done(Rules::reason(now), now, 0);
        return;
    }
    // Disk writes need an interval. A unit looked at before has its last
    // reading; otherwise the first reading is taken now.
    const QList<pid_t> pids = CGroup::processes(unit.cgroupDir);
    quint64 before = unit.written;
    qint64 since = unit.writtenAt.isValid() ? unit.writtenAt.elapsed() : -1;
    auto finish = [=, this](quint64 start, qint64 elapsedMs) {
        Activity a = now;
        const quint64 after = CGroup::writtenBytes(CGroup::processes(unit.cgroupDir));
        const quint64 bytes = after > start ? after - start : 0;
        a.disk = Rules::isDownloadRate(bytes, elapsedMs);
        if (m_awake.contains(name)) {
            m_awake[name].written = after;
            m_awake[name].writtenAt.start();
        }
        done(Rules::reason(a), a, elapsedMs > 0 ? bytes * 1000 / quint64(elapsedMs) : 0);
    };
    if (since >= qint64(Rules::diskWindowMs)) {
        finish(before, since);
        return;
    }
    before = CGroup::writtenBytes(pids);
    auto clock = std::make_shared<QElapsedTimer>();
    clock->start();
    QTimer::singleShot(Rules::diskWindowMs, this, [finish, before, clock] {
        finish(before, clock->elapsed());
    });
}

void SleepService::freeze(const QString &unitName, const std::function<void(const QString &)> &done)
{
    Unit unit;
    QString error;
    if (!resolve(unitName, &unit, &error)) {
        done(u"refused:"_s + error);
        return;
    }
    unit.oomPreference = Systemd::oomPreference(unitName);
    // Recorded before the freeze: a crash from here on still wakes it.
    m_busy.insert(unitName);
    writeRecord();
    const quint64 generation = m_wakes.value(unitName);
    auto *watcher = new QDBusPendingCallWatcher(Systemd::freeze(unitName), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, unit, done, generation] {
        watcher->deleteLater();
        m_busy.remove(unit.name);
        if (watcher->isError()) {
            writeRecord();
            done(u"failed:"_s + watcher->error().name());
            return;
        }
        m_asleep.insert(unit.name, unit);
        m_awake.remove(unit.name);
        writeRecord();
        setAvoid(unit.cgroupDir, true);
        Systemd::setOomPreference(unit.name, u"avoid"_s);
        qCInfo(lcSleep) << "asleep:" << unit.name;
        Q_EMIT Changed(unit.name, u"asleep"_s);
        if (m_wakes.value(unit.name) != generation) {
            // Woken while the freeze was on its way: wake it again now.
            thaw(unit.name, [done](const QString &result) {
                done(result);
            });
            return;
        }
        done(u"asleep"_s);
    });
}

void SleepService::thaw(const QString &unitName, const std::function<void(const QString &)> &done)
{
    const Unit unit = m_asleep.value(unitName);
    auto *watcher = new QDBusPendingCallWatcher(Systemd::thaw(unitName), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, unit, done] {
        watcher->deleteLater();
        const bool gone = watcher->isError() && watcher->error().name() == u"org.freedesktop.systemd1.NoSuchUnit"_s;
        if (watcher->isError() && !gone) {
            done(u"failed:"_s + watcher->error().name());
            return;
        }
        m_asleep.remove(unit.name);
        writeRecord();
        if (!gone) {
            setAvoid(unit.cgroupDir, false);
            Systemd::setOomPreference(unit.name, unit.oomPreference.isEmpty() ? u"none"_s : unit.oomPreference);
        }
        qCInfo(lcSleep) << "awake:" << unit.name;
        Q_EMIT Changed(unit.name, u"awake"_s);
        done(u"awake"_s);
    });
}

StringMap SleepService::Sleep(const QStringList &units)
{
    touch();
    setDelayedReply(true);
    const QDBusMessage request = message();

    struct Pending {
        StringMap results;
        int open = 0;
        QDBusMessage request;
        void finish(const QString &unit, const QString &result)
        {
            if (!unit.isEmpty()) {
                results.insert(unit, result);
            }
            if (--open == 0) {
                QDBusConnection::sessionBus().send(request.createReply(QVariant::fromValue(results)));
            }
        }
    };
    auto pending = std::make_shared<Pending>();
    pending->request = request;
    pending->open = int(units.size()) + 1;

    auto run = [this, units, pending] {
        for (const QString &name : units) {
            if (m_asleep.contains(name)) {
                pending->finish(name, u"asleep"_s);
                continue;
            }
            Unit unit;
            QString error;
            if (!resolve(name, &unit, &error)) {
                pending->finish(name, u"refused:"_s + error);
                continue;
            }
            if (m_busy.contains(name)) {
                pending->finish(name, u"failed:busy"_s);
                continue;
            }
            m_busy.insert(name);
            const quint64 generation = m_wakes.value(name);
            evaluate(name, [this, name, unit, pending, generation](Rules::Reason reason, Activity, quint64) {
                m_busy.remove(name);
                if (m_wakes.value(name) != generation) {
                    // Woken while it was being looked at.
                    pending->finish(name, u"awake"_s);
                    return;
                }
                if (reason != Rules::Reason::None) {
                    Unit kept = m_awake.value(name, unit);
                    kept.reason = reason;
                    if (!kept.writtenAt.isValid()) {
                        kept.written = CGroup::writtenBytes(CGroup::processes(kept.cgroupDir));
                        kept.writtenAt.start();
                    }
                    m_awake.insert(name, kept);
                    m_recheck.start();
                    const QString state = u"awake:"_s + Rules::name(reason);
                    qCInfo(lcSleep) << name << state;
                    Q_EMIT Changed(name, state);
                    pending->finish(name, state);
                    return;
                }
                freeze(name, [pending, name](const QString &result) {
                    pending->finish(name, result);
                });
            });
        }
        pending->finish(QString(), QString());
    };
    if (m_media.ready()) {
        run();
    } else {
        m_waitingForMedia.append(run);
    }
    return {};
}

StringMap SleepService::Wake(const QStringList &units)
{
    touch();
    setDelayedReply(true);
    const QDBusMessage request = message();
    auto results = std::make_shared<StringMap>();
    auto open = std::make_shared<int>(int(units.size()) + 1);
    auto finish = [request, results, open](const QString &unit, const QString &result) {
        if (!unit.isEmpty()) {
            results->insert(unit, result);
        }
        if (--*open == 0) {
            QDBusConnection::sessionBus().send(request.createReply(QVariant::fromValue(*results)));
        }
    };
    for (const QString &name : units) {
        ++m_wakes[name];
        if (m_awake.remove(name)) {
            Q_EMIT Changed(name, u"awake"_s);
        }
        if (!m_asleep.contains(name)) {
            finish(name, u"awake"_s);
            continue;
        }
        thaw(name, [finish, name](const QString &result) {
            finish(name, result);
        });
    }
    if (m_awake.isEmpty()) {
        m_recheck.stop();
    }
    finish(QString(), QString());
    return {};
}

StringMap SleepService::WakeAll()
{
    QStringList units = m_asleep.keys();
    units += m_awake.keys();
    return Wake(units);
}

StringMap SleepService::Status()
{
    touch();
    StringMap result;
    for (const Unit &u : std::as_const(m_asleep)) {
        result.insert(u.name, u"asleep"_s);
    }
    for (const Unit &u : std::as_const(m_awake)) {
        result.insert(u.name, u"awake:"_s + Rules::name(u.reason));
    }
    return result;
}

void SleepService::recheck()
{
    const QStringList units = m_awake.keys();
    for (const QString &name : units) {
        if (m_busy.contains(name)) {
            continue;
        }
        Unit probe;
        QString error;
        if (!resolve(name, &probe, &error)) {
            // The app has ended.
            m_awake.remove(name);
            continue;
        }
        m_busy.insert(name);
        const quint64 generation = m_wakes.value(name);
        evaluate(name, [this, name, generation](Rules::Reason reason, Activity, quint64) {
            m_busy.remove(name);
            if (!m_awake.contains(name) || m_wakes.value(name) != generation) {
                return; // woken meanwhile
            }
            if (reason != Rules::Reason::None) {
                if (m_awake[name].reason != reason) {
                    m_awake[name].reason = reason;
                    Q_EMIT Changed(name, u"awake:"_s + Rules::name(reason));
                }
                return;
            }
            freeze(name, [name](const QString &result) {
                qCInfo(lcSleep) << name << "looked at again:" << result;
            });
        });
    }
    if (m_awake.isEmpty()) {
        m_recheck.stop();
    }
}

void SleepService::check(const QStringList &units, const std::function<void(const QByteArray &)> &done)
{
    auto output = std::make_shared<QByteArray>();
    auto open = std::make_shared<int>(int(units.size()));
    auto run = [=, this] {
        if (units.isEmpty()) {
            done({});
            return;
        }
        for (const QString &name : units) {
            Unit unit;
            QString error;
            if (!resolve(name, &unit, &error)) {
                QJsonObject o{{u"unit"_s, name}, {u"decision"_s, QString(u"refused:"_s + error)}};
                output->append(QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n');
                if (--*open == 0) {
                    done(*output);
                }
                continue;
            }
            evaluate(name, [=, this](Rules::Reason reason, Activity a, quint64 rate) {
                QJsonObject o{
                    {u"unit"_s, name},
                    {u"appId"_s, unit.appId},
                    {u"decision"_s, reason == Rules::Reason::None ? u"asleep"_s : QString(u"awake:"_s + Rules::name(reason))},
                    {u"keepRunning"_s, a.keepRunning},
                    {u"call"_s, a.capturing},
                    {u"audio"_s, a.playingAudio},
                    {u"network"_s, a.network},
                    {u"diskBytesPerSecond"_s, qint64(rate)},
                    {u"pipewire"_s, m_media.connected()},
                };
                output->append(QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n');
                if (--*open == 0) {
                    done(*output);
                }
            });
        }
    };
    if (m_media.ready()) {
        run();
    } else {
        m_waitingForMedia.append(run);
    }
}

#include "moc_sleepservice.cpp"
