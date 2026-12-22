/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "cgroup.h"

#include <QDir>
#include <QFile>

#include <sys/stat.h>

using namespace Qt::Literals::StringLiterals;

namespace
{
QByteArray readSmall(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    // Files of /proc and /sys report a size of 0 or 4096: read to the end.
    return file.readAll();
}
}

QString CGroup::directory(const QString &controlGroup)
{
    if (controlGroup.isEmpty() || !controlGroup.startsWith(u'/') || controlGroup.contains(u"/../"_s) || controlGroup.endsWith(u"/.."_s)) {
        return {};
    }
    return u"/sys/fs/cgroup"_s + controlGroup;
}

QStringList CGroup::tree(const QString &directory)
{
    QStringList result;
    if (directory.isEmpty()) {
        return result;
    }
    QStringList pending{directory};
    // Apps do not nest deeply; the budget only guards against a loop.
    while (!pending.isEmpty() && result.size() < 4096) {
        const QString dir = pending.takeFirst();
        if (!QFileInfo(dir).isDir()) {
            continue;
        }
        result.append(dir);
        const QStringList children = QDir(dir).entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks);
        for (const QString &child : children) {
            pending.append(dir + u'/' + child);
        }
    }
    return result;
}

QList<pid_t> CGroup::processes(const QString &directory)
{
    QList<pid_t> result;
    for (const QString &dir : tree(directory)) {
        const QByteArray data = readSmall(dir + u"/cgroup.procs"_s);
        for (const QByteArray &line : data.split('\n')) {
            bool ok = false;
            const int pid = line.trimmed().toInt(&ok);
            if (ok && pid > 0) {
                result.append(pid_t(pid));
            }
        }
    }
    return result;
}

QSet<quint64> CGroup::ids(const QString &directory)
{
    QSet<quint64> result;
    for (const QString &dir : tree(directory)) {
        struct stat st {
        };
        if (::stat(QFile::encodeName(dir).constData(), &st) == 0) {
            result.insert(quint64(st.st_ino));
        }
    }
    return result;
}

bool CGroup::isFrozen(const QString &directory)
{
    return keyedValue(directory + u"/cgroup.events"_s, "frozen").value_or(0) == 1;
}

std::optional<quint64> CGroup::keyedValue(const QString &file, QByteArrayView key)
{
    const QByteArray data = readSmall(file);
    for (const QByteArray &line : data.split('\n')) {
        const qsizetype space = line.indexOf(' ');
        if (space <= 0 || QByteArrayView(line).first(space) != key) {
            continue;
        }
        bool ok = false;
        const quint64 v = line.mid(space + 1).trimmed().toULongLong(&ok);
        if (ok) {
            return v;
        }
    }
    return std::nullopt;
}

std::optional<quint64> CGroup::value(const QString &file)
{
    const QByteArray data = readSmall(file).trimmed();
    bool ok = false;
    const quint64 v = data.toULongLong(&ok);
    if (!ok) {
        return std::nullopt;
    }
    return v;
}

QString CGroup::ofProcess(pid_t pid)
{
    const QByteArray data = readSmall(u"/proc/%1/cgroup"_s.arg(pid));
    for (const QByteArray &line : data.split('\n')) {
        if (line.startsWith("0::")) {
            return QString::fromUtf8(line.mid(3).trimmed());
        }
    }
    return {};
}

quint64 CGroup::writtenBytes(const QList<pid_t> &pids)
{
    quint64 total = 0;
    for (const pid_t pid : pids) {
        total += keyedValue(u"/proc/%1/io"_s.arg(pid), "write_bytes:").value_or(0);
    }
    return total;
}
