// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "procparse.h"
#include "snapshot.h"

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QSharedPointer>

class QTimer;

namespace Monitor
{
using SnapshotPtr = QSharedPointer<const Snapshot>;

// Reads /proc and /sys. It lives on its own thread and only works while it
// is active.
class Sampler : public QObject
{
    Q_OBJECT
public:
    explicit Sampler(const QString &procRoot = QStringLiteral("/proc"), const QString &sysRoot = QStringLiteral("/sys"));

    // One reading; rates compare with the previous one.
    Snapshot read(qint64 elapsedMs);

public Q_SLOTS:
    void setActive(bool active);
    void setInterval(int ms);
    // Also keeps the system's core threads current (the Details page).
    void setDetailed(bool detailed);

Q_SIGNALS:
    void sampled(const Monitor::SnapshotPtr &snapshot);

private:
    void tick();
    void readProcesses(Snapshot &s, qint64 elapsedMs, quint64 cpuDelta);
    void readDisks(Snapshot &s, qint64 elapsedMs);
    void readInterfaces(Snapshot &s, qint64 elapsedMs);
    void readGpus(Snapshot &s);

    struct Known {
        quint64 startTicks = 0;
        quint64 ticks = 0;
        qint64 read = -1;
        qint64 written = -1;
        QStringList arguments;
        QString cgroup;
        uint uid = 0;
        int age = 0;
        QByteArray statm;
        quint64 memory = 0;
        int memoryAge = 0;
        // A core thread keeps its last reading while nobody looks at it.
        std::optional<ProcStat> core;
    };

    QString m_proc;
    QString m_sys;
    QTimer *m_timer = nullptr;
    int m_interval = 2000;
    bool m_detailed = false;
    QElapsedTimer m_clock;
    QHash<int, Known> m_known;
    QList<CpuTimes> m_cpu;
    QHash<QString, DiskCounters> m_disks;
    QHash<QString, NetCounters> m_net;
    QString m_cpuModel;
};
}

Q_DECLARE_METATYPE(Monitor::SnapshotPtr)
