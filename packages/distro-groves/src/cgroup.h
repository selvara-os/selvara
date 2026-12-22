/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QList>
#include <QSet>
#include <QString>

#include <optional>
#include <sys/types.h>

// Reading the cgroup v2 tree of an app unit (cgroups(7), the kernel's
// Documentation/admin-guide/cgroup-v2.rst). Nothing here writes to it.
namespace CGroup
{
// /sys/fs/cgroup plus the unit's ControlGroup property.
QString directory(const QString &controlGroup);

// The directory and every directory below it.
QStringList tree(const QString &directory);

// Every process of the tree (cgroup.procs of each directory).
QList<pid_t> processes(const QString &directory);

// The kernel's id of each directory of the tree: the inode number of the
// directory on cgroup2, which is what sock_diag reports as
// INET_DIAG_CGROUP_ID.
QSet<quint64> ids(const QString &directory);

// "frozen 1" in cgroup.events.
bool isFrozen(const QString &directory);

// A "key value" line of a flat-keyed file (cpu.stat, memory.stat).
std::optional<quint64> keyedValue(const QString &file, QByteArrayView key);

// A file holding one number (memory.current, memory.swap.current).
std::optional<quint64> value(const QString &file);

// The cgroup of a process, from /proc/<pid>/cgroup ("0::<path>"), or empty.
QString ofProcess(pid_t pid);

// The bytes a process caused to be written to storage (write_bytes of
// /proc/<pid>/io, proc(5)); the sum over processes.
quint64 writtenBytes(const QList<pid_t> &pids);
}
