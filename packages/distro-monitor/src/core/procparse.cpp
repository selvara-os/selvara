// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "procparse.h"

namespace Monitor
{
std::optional<ProcStat> parseStat(const QByteArray &text)
{
    // "pid (comm) state ppid ...": comm may hold spaces and parentheses, so
    // the last ")" ends it.
    const qsizetype open = text.indexOf('(');
    const qsizetype close = text.lastIndexOf(')');
    if (open < 1 || close < open) {
        return std::nullopt;
    }
    const QList<QByteArray> f = text.mid(close + 1).simplified().split(' ');
    // f[0] is field 3 of proc_pid_stat(5).
    if (f.size() < 20) {
        return std::nullopt;
    }
    ProcStat s;
    s.pid = text.left(open).trimmed().toInt();
    s.comm = QString::fromUtf8(text.mid(open + 1, close - open - 1));
    s.state = f[0].isEmpty() ? '?' : f[0].at(0);
    s.ppid = f[1].toInt();
    s.userTicks = f[11].toULongLong();
    s.systemTicks = f[12].toULongLong();
    s.nice = f[16].toInt();
    s.threads = f[17].toInt();
    s.startTicks = f[19].toULongLong();
    return s.pid > 0 ? std::optional<ProcStat>(s) : std::nullopt;
}

std::optional<quint64> parseKeyedValue(const QByteArray &text, const QByteArray &key)
{
    for (const QByteArray &line : text.split('\n')) {
        if (line.startsWith(key) && line.size() > key.size() && line.at(key.size()) == ' ') {
            bool ok = false;
            const quint64 value = line.mid(key.size()).trimmed().toULongLong(&ok);
            if (ok) {
                return value;
            }
        }
    }
    return std::nullopt;
}

std::optional<ProcIo> parseIo(const QByteArray &text)
{
    const auto read = parseKeyedValue(text, "read_bytes:");
    const auto write = parseKeyedValue(text, "write_bytes:");
    if (!read || !write) {
        return std::nullopt;
    }
    return ProcIo{*read, *write};
}

QList<CpuTimes> parseCpuTimes(const QByteArray &procStat)
{
    QList<CpuTimes> times;
    for (const QByteArray &line : procStat.split('\n')) {
        if (!line.startsWith("cpu")) {
            break;
        }
        const QList<QByteArray> f = line.simplified().split(' ');
        CpuTimes t;
        // user nice system idle iowait irq softirq steal; guest time is
        // already counted in user.
        for (int i = 1; i < f.size() && i <= 8; ++i) {
            const quint64 value = f[i].toULongLong();
            t.total += value;
            if (i != 4 && i != 5) {
                t.busy += value;
            }
        }
        times.append(t);
    }
    return times;
}

double busyPercent(const CpuTimes &before, const CpuTimes &after)
{
    if (after.total <= before.total || after.busy < before.busy) {
        return 0.0;
    }
    return qBound(0.0, 100.0 * double(after.busy - before.busy) / double(after.total - before.total), 100.0);
}

MemInfo parseMemInfo(const QByteArray &text)
{
    auto bytes = [&text](const char *key) -> quint64 {
        for (const QByteArray &line : text.split('\n')) {
            if (line.startsWith(key)) {
                const QList<QByteArray> f = line.simplified().split(' ');
                return f.size() > 1 ? f[1].toULongLong() * 1024 : 0;
            }
        }
        return 0;
    };
    MemInfo m;
    m.total = bytes("MemTotal:");
    m.free = bytes("MemFree:");
    m.available = bytes("MemAvailable:");
    m.cached = bytes("Cached:") + bytes("Buffers:") + bytes("SReclaimable:");
    m.swapTotal = bytes("SwapTotal:");
    m.swapFree = bytes("SwapFree:");
    return m;
}

QList<DiskCounters> parseDiskStats(const QByteArray &text)
{
    QList<DiskCounters> disks;
    for (const QByteArray &line : text.split('\n')) {
        const QList<QByteArray> f = line.simplified().split(' ');
        if (f.size() < 14) {
            continue;
        }
        // Sectors in /proc/diskstats are always 512 bytes.
        disks.append({QString::fromUtf8(f[2]), f[5].toULongLong() * 512, f[9].toULongLong() * 512, f[12].toULongLong()});
    }
    return disks;
}

QList<NetCounters> parseNetDev(const QByteArray &text)
{
    QList<NetCounters> interfaces;
    for (const QByteArray &line : text.split('\n')) {
        const qsizetype colon = line.indexOf(':');
        if (colon < 0) {
            continue;
        }
        const QList<QByteArray> f = line.mid(colon + 1).simplified().split(' ');
        if (f.size() < 16) {
            continue;
        }
        interfaces.append({QString::fromUtf8(line.left(colon).trimmed()), f[0].toULongLong(), f[8].toULongLong()});
    }
    return interfaces;
}

quint64 parseOwnMemory(const QByteArray &status)
{
    quint64 kib = 0;
    for (const char *key : {"RssAnon:", "VmSwap:"}) {
        const qsizetype at = status.indexOf(key);
        if (at >= 0) {
            const qsizetype end = status.indexOf('\n', at);
            const qsizetype from = at + qsizetype(qstrlen(key));
            kib += status.mid(from, end - from).simplified().split(' ').value(0).toULongLong();
        }
    }
    return kib * 1024;
}

QString parseCgroup(const QByteArray &text)
{
    for (const QByteArray &line : text.split('\n')) {
        if (line.startsWith("0::")) {
            return QString::fromUtf8(line.mid(3).trimmed());
        }
    }
    return {};
}

QStringList parseCmdline(const QByteArray &text)
{
    QStringList arguments;
    for (const QByteArray &part : text.split('\0')) {
        if (!part.isEmpty()) {
            arguments.append(QString::fromUtf8(part));
        }
    }
    return arguments;
}
}
