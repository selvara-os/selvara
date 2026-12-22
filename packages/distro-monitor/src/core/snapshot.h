// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QHash>
#include <QList>
#include <QString>
#include <QStringList>

// One reading of the computer, made on the sampling thread and handed to the
// interface as a value. A negative number means "cannot be read".
namespace Monitor
{
struct Process {
    int pid = 0;
    int ppid = 0;
    uint uid = 0;
    quint64 startTicks = 0;
    QString comm;
    QStringList arguments;
    QString cgroup;
    char state = '?';
    int nice = 0;
    int threads = 0;
    bool coreThread = false; // a thread of the system's core, no command line
    double cpu = 0;          // share of the whole processor, 0 to 100
    quint64 cpuTicks = 0;
    quint64 memory = 0;      // bytes of memory used by this process alone
    double disk = -1;        // bytes per second
    qint64 readBytes = -1;   // since it started
    qint64 writeBytes = -1;

    // The file name of the program, or the short name the system keeps.
    QString program() const
    {
        if (arguments.isEmpty()) {
            return comm;
        }
        QString first = arguments.first();
        // Programs that rewrite their command line into one string.
        const qsizetype space = first.indexOf(u' ');
        if (space > 0) {
            first.truncate(space);
        }
        if (first.endsWith(u':')) {
            first.chop(1);
        }
        first = first.mid(first.lastIndexOf(u'/') + 1);
        // An interpreter or a renamed process: the kept name says more.
        return first.isEmpty() || first == u"exe" ? comm : first;
    }
};

struct Disk {
    QString name;
    QString model;
    quint64 size = 0;
    bool removable = false;
    double readRate = 0;
    double writeRate = 0;
    double active = 0; // 0 to 100
};

struct Interface {
    QString name;
    bool wireless = false;
    bool up = false;
    double receiveRate = 0;
    double sendRate = 0;
    quint64 received = 0;
    quint64 sent = 0;
    int linkMbit = -1;
    QStringList addresses;
};

struct Gpu {
    QString card;
    QString vendor; // PCI vendor id, "0x1002"
    double busy = -1;
    double memoryUsed = -1;
    double memoryTotal = -1;
    double temperature = -1;
};

struct Snapshot {
    QList<Process> processes;
    double cpu = 0;
    QList<double> cores;
    QString cpuModel;
    double cpuMhz = -1;
    double uptime = 0;
    QString load;
    quint64 memoryTotal = 0;
    quint64 memoryAvailable = 0;
    quint64 memoryCached = 0;
    quint64 swapTotal = 0;
    quint64 swapUsed = 0;
    QList<Disk> disks;
    QList<Interface> interfaces;
    QList<Gpu> gpus;
    QHash<QString, quint64> appCpuUsec; // by the control group of an application
    double sampleMs = 0; // what this reading cost
};
}
