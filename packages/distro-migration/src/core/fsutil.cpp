// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "fsutil.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStorageInfo>

#include <algorithm>
#include <cerrno>
#include <set>

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>

namespace Migration
{

bool isSnapshotFolder(const QString &name)
{
    static const QStringList names = {QStringLiteral(".snapshots"), QStringLiteral("@snapshots"), QStringLiteral("snapshots"), QStringLiteral("timeshift"),
                                      QStringLiteral("timeshift-btrfs"), QStringLiteral(".timeshift"), QStringLiteral("@timeshift")};
    return names.contains(name, Qt::CaseInsensitive);
}

static bool isExcluded(const QString &path, const QStringList &excluded)
{
    for (const QString &e : excluded) {
        if (path == e) {
            return true;
        }
        if (path.startsWith(e + u' ')) {
            const QStringView rest = QStringView(path).mid(e.size() + 1);
            if (!rest.isEmpty() && std::all_of(rest.begin(), rest.end(), [](QChar ch) { return ch.isDigit(); })) {
                return true;
            }
        }
    }
    return false;
}

namespace
{
struct Walk {
    dev_t dev;
    QStringList excluded;
    std::set<std::pair<dev_t, ino_t>> links;
    const std::atomic_bool *cancel;
    TreeSize size;
};
}

// Entries of one folder; names only, so that every decision is made with
// lstat and never through a link.
static void walk(const QString &dir, Walk *w)
{
    DIR *d = opendir(QFile::encodeName(dir).constData());
    if (!d) {
        return;
    }
    const int fd = dirfd(d);
    while (const dirent *entry = readdir(d)) {
        if (w->cancel && w->cancel->load()) {
            break;
        }
        const char *name = entry->d_name;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'))) {
            continue;
        }
        struct stat st;
        if (fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) != 0) {
            continue;
        }
        const QString path = dir + u'/' + QFile::decodeName(name);
        if (S_ISDIR(st.st_mode)) {
            if (st.st_dev != w->dev || isSnapshotFolder(QFile::decodeName(name)) || isExcluded(path, w->excluded)) {
                continue;
            }
            walk(path, w);
        } else if (S_ISREG(st.st_mode)) {
            if (st.st_dev != w->dev || isExcluded(path, w->excluded)) {
                continue;
            }
            if (st.st_nlink > 1 && !w->links.insert({st.st_dev, st.st_ino}).second) {
                continue;
            }
            w->size.bytes += qint64(st.st_size);
            ++w->size.files;
        }
    }
    closedir(d);
}

QList<DirEntry> listFolder(const QString &path, const std::atomic_bool *cancel, const QStringList &excluded)
{
    QList<DirEntry> result;
    DIR *d = opendir(QFile::encodeName(path).constData());
    if (!d) {
        return result;
    }
    const int fd = dirfd(d);
    struct stat self;
    if (fstat(fd, &self) != 0) {
        closedir(d);
        return result;
    }
    while (const dirent *entry = readdir(d)) {
        if (cancel && cancel->load()) {
            break;
        }
        const char *name = entry->d_name;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'))) {
            continue;
        }
        struct stat st;
        if (fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) != 0 || st.st_dev != self.st_dev) {
            continue;
        }
        const QString fileName = QFile::decodeName(name);
        if (isExcluded(path + u'/' + fileName, excluded)) {
            continue;
        }
        if (S_ISDIR(st.st_mode)) {
            if (!isSnapshotFolder(fileName)) {
                result.append({fileName, true, 0});
            }
        } else if (S_ISREG(st.st_mode)) {
            result.append({fileName, false, qint64(st.st_size)});
        }
    }
    closedir(d);
    return result;
}

QStringList findByName(const QString &path, const QString &needle, int limit, const std::atomic_bool *cancel, const QStringList &excluded)
{
    QStringList found;
    QStringList pending{path};
    while (!pending.isEmpty() && found.size() < limit && !(cancel && cancel->load())) {
        const QString dir = pending.takeFirst();
        const QList<DirEntry> entries = listFolder(dir, cancel, excluded);
        for (const DirEntry &entry : entries) {
            const QString full = dir + u'/' + entry.name;
            if (entry.name.contains(needle, Qt::CaseInsensitive) && found.size() < limit) {
                found.append(full);
            }
            if (entry.isDir) {
                pending.append(full);
            }
        }
    }
    return found;
}

TreeSize treeSize(const QString &path, const std::atomic_bool *cancel, const QStringList &excluded)
{
    Walk w;
    w.cancel = cancel;
    const QString root = QFileInfo(path).canonicalFilePath();
    struct stat st;
    if (root.isEmpty() || stat(QFile::encodeName(root).constData(), &st) != 0 || !S_ISDIR(st.st_mode)) {
        return {};
    }
    w.dev = st.st_dev;
    for (const QString &e : excluded) {
        const QFileInfo info(e);
        // The folder may not exist yet: resolve its parent.
        const QString parent = QFileInfo(info.absolutePath()).canonicalFilePath();
        w.excluded.append(parent.isEmpty() ? QDir::cleanPath(e) : parent + u'/' + info.fileName());
    }
    walk(root, &w);
    return w.size;
}

bool copyFile(const QString &source, const QString &dest, CopyResult *result, const std::function<void(qint64)> &progress, const std::atomic_bool *cancel)
{
    if (QFileInfo::exists(dest)) {
        return true;
    }
    QFile in(source);
    if (!in.open(QIODevice::ReadOnly)) {
        result->failed.append(source);
        return false;
    }
    QFile out(dest);
    if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
        result->failed.append(source);
        return false;
    }
    QByteArray buffer(1 << 20, Qt::Uninitialized);
    bool ok = true;
    while (!in.atEnd()) {
        if (cancel && cancel->load()) {
            ok = false;
            result->cancelled = true;
            break;
        }
        const qint64 read = in.read(buffer.data(), buffer.size());
        if (read < 0) {
            ok = false;
            result->failed.append(source);
            break;
        }
        if (read > 0 && out.write(buffer.constData(), read) != read) {
            ok = false;
            if (out.error() == QFileDevice::ResourceError || errno == ENOSPC) {
                result->noSpace = true;
            } else {
                result->failed.append(source);
            }
            break;
        }
        result->bytes += read;
        if (progress) {
            progress(read);
        }
    }
    if (ok) {
        // Close checks the final write; the times and the mode follow the
        // original so that "modified yesterday" stays true.
        out.setFileTime(QFileInfo(source).fileTime(QFileDevice::FileModificationTime), QFileDevice::FileModificationTime);
        out.setPermissions(in.permissions() | QFileDevice::ReadOwner | QFileDevice::WriteOwner);
        if (!out.flush()) {
            ok = false;
            result->noSpace = true;
        }
    }
    out.close();
    if (!ok) {
        QFile::remove(dest);
        return false;
    }
    ++result->files;
    return true;
}

static void copyInto(const QString &source, const QString &dest, dev_t dev, const QString &skip, const QStringList &leftOut, CopyResult *result,
                     const std::function<void(qint64)> &progress, const std::atomic_bool *cancel)
{
    // A folder that cannot be opened must not look like an empty one: it is
    // recorded as not copied.
    DIR *probe = opendir(QFile::encodeName(source).constData());
    if (!probe) {
        result->failed.append(source);
        return;
    }
    closedir(probe);
    if (!QDir().mkpath(dest)) {
        result->failed.append(source);
        return;
    }
    const QFileInfoList entries = QDir(source).entryInfoList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot);
    for (const QFileInfo &entry : entries) {
        if ((cancel && cancel->load()) || result->noSpace) {
            result->cancelled = result->cancelled || (cancel && cancel->load());
            return;
        }
        const QString target = dest + u'/' + entry.fileName();
        if (leftOut.contains(entry.filePath())) {
            continue;
        }
        if (entry.isSymLink()) {
            ++result->skipped;
        } else if (entry.isDir()) {
            struct stat st;
            if (stat(QFile::encodeName(entry.filePath()).constData(), &st) != 0 || st.st_dev != dev || isSnapshotFolder(entry.fileName())
                || entry.canonicalFilePath() == skip) {
                ++result->skipped;
                continue;
            }
            copyInto(entry.filePath(), target, dev, skip, leftOut, result, progress, cancel);
        } else if (entry.isFile()) {
            copyFile(entry.filePath(), target, result, progress, cancel);
        } else {
            ++result->skipped;
        }
    }
}

CopyResult copyTree(const QString &source, const QString &dest, const std::function<void(qint64)> &progress, const std::atomic_bool *cancel, const QStringList &leftOut)
{
    CopyResult result;
    if (!QFileInfo(source).isDir()) {
        result.failed.append(source);
        return result;
    }
    struct stat st;
    if (stat(QFile::encodeName(source).constData(), &st) != 0) {
        result.failed.append(source);
        return result;
    }
    // A destination inside the source is never copied into itself.
    if (!QDir().mkpath(dest)) {
        result.failed.append(source);
        return result;
    }
    copyInto(source, dest, st.st_dev, QFileInfo(dest).canonicalFilePath(), leftOut, &result, progress, cancel);
    return result;
}

QString uniqueChild(const QString &dir, const QString &name)
{
    QString candidate = dir + u'/' + name;
    for (int n = 2; QFileInfo::exists(candidate); ++n) {
        candidate = dir + u'/' + name + u' ' + QString::number(n);
    }
    return candidate;
}

qint64 freeSpace(const QString &path)
{
    QString existing = path;
    while (!existing.isEmpty() && !QFileInfo::exists(existing)) {
        existing = QFileInfo(existing).path();
        if (existing == u"." || existing == u"/") {
            break;
        }
    }
    QStorageInfo info(existing.isEmpty() ? QStringLiteral("/") : existing);
    info.refresh();
    return info.isValid() ? info.bytesAvailable() : -1;
}

}
