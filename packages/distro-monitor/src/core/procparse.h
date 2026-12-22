// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

#include <optional>

// Parsers of the text files under /proc and /sys. They only read the bytes
// they are given, so they are tested without a running system.
namespace Monitor
{
struct ProcStat {
    int pid = 0;
    QString comm;
    char state = '?';
    int ppid = 0;
    quint64 userTicks = 0;
    quint64 systemTicks = 0;
    int nice = 0;
    int threads = 0;
    quint64 startTicks = 0;
};
std::optional<ProcStat> parseStat(const QByteArray &text);

struct ProcIo {
    quint64 readBytes = 0;
    quint64 writeBytes = 0;
};
std::optional<ProcIo> parseIo(const QByteArray &text);

struct CpuTimes {
    quint64 busy = 0;
    quint64 total = 0;
};
// The "cpu" line first, then one entry per logical processor.
QList<CpuTimes> parseCpuTimes(const QByteArray &procStat);
// Share of time spent working between two readings, 0 to 100.
double busyPercent(const CpuTimes &before, const CpuTimes &after);

struct MemInfo {
    quint64 total = 0;
    quint64 available = 0;
    quint64 free = 0;
    quint64 cached = 0;
    quint64 swapTotal = 0;
    quint64 swapFree = 0;
};
// Values in bytes.
MemInfo parseMemInfo(const QByteArray &text);

struct DiskCounters {
    QString name;
    quint64 readBytes = 0;
    quint64 writeBytes = 0;
    quint64 busyMs = 0;
};
QList<DiskCounters> parseDiskStats(const QByteArray &text);

struct NetCounters {
    QString name;
    quint64 received = 0;
    quint64 sent = 0;
};
QList<NetCounters> parseNetDev(const QByteArray &text);

// The memory of /proc/<pid>/status that belongs to the process alone: what
// is resident and its own, and what was moved out to swap. In bytes; 0 for
// a thread of the system's core.
quint64 parseOwnMemory(const QByteArray &status);

// The unified control group path of /proc/<pid>/cgroup.
QString parseCgroup(const QByteArray &text);
// The arguments of /proc/<pid>/cmdline.
QStringList parseCmdline(const QByteArray &text);
// The value after "key " in a file of "key value" lines (cpu.stat).
std::optional<quint64> parseKeyedValue(const QByteArray &text, const QByteArray &key);
}
