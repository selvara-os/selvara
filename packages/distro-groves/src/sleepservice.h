/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include "mediawatch.h"
#include "rules.h"

#include <QDBusContext>
#include <QDBusMessage>
#include <QElapsedTimer>
#include <QHash>
#include <QMap>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>

#include <functional>

using StringMap = QMap<QString, QString>;

// Puts the apps of inactive Groves to sleep with the cgroup v2 freezer
// (systemd's FreezeUnit on the app's unit) and wakes them. An app is kept
// awake while it plays audio, is in a call or shares the screen, moves data
// over the network or writes a download to disk, or the user marked it
// "keep running"; it is looked at again until none of that is true, then
// it goes to sleep. Every unit it puts to sleep is written to a file in the
// runtime directory first, so a crash never leaves an app asleep
// (--wake-recorded, the unit's ExecStopPost).
class SleepService : public QObject, protected QDBusContext
{
    Q_OBJECT

public:
    // checkOnly: decide and report, never freeze (--check).
    explicit SleepService(bool checkOnly, QObject *parent = nullptr);

    // What would happen to each unit now, as JSON lines (--check).
    void check(const QStringList &units, const std::function<void(const QByteArray &)> &done);

    // Wakes every unit in the record file, waiting for systemd; returns
    // the number of units that could not be woken.
    static int wakeRecorded();

    // Wakes everything this process put to sleep, waiting for systemd.
    void wakeAllNow();

public Q_SLOTS:
    // unit -> "asleep", "awake:<reason>", "refused:<why>" or "failed:<error>".
    Q_SCRIPTABLE StringMap Sleep(const QStringList &units);
    // unit -> "awake" or "failed:<error>".
    Q_SCRIPTABLE StringMap Wake(const QStringList &units);
    Q_SCRIPTABLE StringMap WakeAll();
    // Every unit this service holds: "asleep" or "awake:<reason>" (kept
    // awake and looked at again).
    Q_SCRIPTABLE StringMap Status();

Q_SIGNALS:
    Q_SCRIPTABLE void Changed(const QString &unit, const QString &state);
    void idle();

private:
    struct Unit {
        QString name;
        QString appId;
        QString cgroupDir;
        quint64 written = 0; // write_bytes at the last look
        QElapsedTimer writtenAt;
        Rules::Reason reason = Rules::Reason::None;
        QString oomPreference; // before it went to sleep
    };

    // Looks at a unit (instant facts now, disk writes over a window) and
    // calls back with the reason it must stay awake, or None.
    void evaluate(const QString &unit, const std::function<void(Rules::Reason, Activity, quint64 rate)> &done);
    Activity instantActivity(const Unit &unit) const;
    bool resolve(const QString &name, Unit *unit, QString *error) const;
    void freeze(const QString &unit, const std::function<void(const QString &result)> &done);
    void thaw(const QString &unit, const std::function<void(const QString &result)> &done);
    void recheck();
    void writeRecord() const;
    void touch();
    static QString recordFile();
    QStringList keepRunning() const;

    bool m_checkOnly;
    MediaWatch m_media;
    QHash<QString, Unit> m_asleep;
    QHash<QString, Unit> m_awake; // kept awake, looked at again
    QSet<QString> m_busy; // being decided or frozen
    QHash<QString, quint64> m_wakes; // Wake calls per unit, to drop decisions they overtook
    QList<std::function<void()>> m_waitingForMedia;
    QTimer m_recheck;
    QTimer m_idle;
};
