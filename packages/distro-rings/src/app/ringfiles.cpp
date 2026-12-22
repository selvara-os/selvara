// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "ringfiles.h"

#include "ringscore.h"

#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QStandardPaths>
#include <QThread>

using namespace Qt::StringLiterals;

namespace
{

struct CopyResult {
    int files = 0;
    int skipped = 0;
    bool failed = false;
};

// One file or link; never follows a link.
void copyEntry(const QFileInfo &source, const QString &target, CopyResult &result)
{
    if (source.isSymLink()) {
        if (QFile::link(source.symLinkTarget(), target)) {
            ++result.files;
        } else {
            ++result.skipped;
        }
        return;
    }
    if (!source.isFile() || !source.isReadable()) {
        ++result.skipped;
        return;
    }
    if (!QFile::copy(source.filePath(), target)) {
        if (QFileInfo::exists(target)) {
            result.failed = true;
        }
        ++result.skipped;
        return;
    }
    QFile copy(target);
    // The ring's files are read-only; the copy is the user's to change.
    copy.setPermissions(copy.permissions() | QFileDevice::WriteOwner);
    if (copy.open(QIODevice::ReadWrite)) {
        copy.setFileTime(source.lastModified(), QFileDevice::FileModificationTime);
    }
    ++result.files;
}

CopyResult copyTree(const QString &source, const QString &target)
{
    CopyResult result;
    const QFileInfo info(source);
    if (!info.isDir() || info.isSymLink()) {
        copyEntry(info, target, result);
        return result;
    }
    if (!QDir().mkpath(target)) {
        result.failed = true;
        return result;
    }
    QDirIterator it(source, QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        const QFileInfo entry = it.fileInfo();
        const QString path = target + u'/' + QDir(source).relativeFilePath(entry.filePath());
        if (entry.isDir() && !entry.isSymLink()) {
            if (!QDir().mkpath(path)) {
                result.failed = true;
            }
            continue;
        }
        copyEntry(entry, path, result);
    }
    return result;
}

} // namespace

RingFiles::RingFiles(QObject *parent)
    : QObject(parent)
{
}

RingFiles::~RingFiles()
{
    close();
}

bool RingFiles::open(const QString &name)
{
    close();
    bool ok = false;
    const QString path = RingsCore::runHelper({u"open"_s, name}, &ok);
    if (!ok || !QFileInfo(path).isDir()) {
        return false;
    }
    m_name = name;
    m_root = path;
    Q_EMIT rootChanged();
    return true;
}

void RingFiles::close()
{
    if (m_name.isEmpty()) {
        return;
    }
    bool ok = false;
    RingsCore::runHelper({u"close"_s, m_name}, &ok);
    m_name.clear();
    m_root.clear();
    Q_EMIT rootChanged();
}

bool RingFiles::readable(const QString &path) const
{
    const QFileInfo info(path);
    return info.isReadable() && (!info.isDir() || info.isExecutable());
}

QString RingFiles::defaultDestination(const QString &folderName) const
{
    return QDir(QStandardPaths::writableLocation(QStandardPaths::HomeLocation)).filePath(folderName);
}

QString RingFiles::toLocalFile(const QUrl &url) const
{
    return url.toLocalFile();
}

QString RingFiles::conflict(const QString &source, const QString &destination) const
{
    const QString target = QDir(destination).filePath(QFileInfo(source).fileName());
    return QFileInfo::exists(target) || QFileInfo(target).isSymLink() ? target : QString();
}

void RingFiles::copy(const QString &source, const QString &destination, const QString &mode, const QString &suffix)
{
    if (m_copying || m_root.isEmpty() || !QFileInfo(source).absoluteFilePath().startsWith(m_root + u'/')) {
        return;
    }
    if (!QDir().mkpath(destination)) {
        Q_EMIT copied(0, 0, QString(), u"write"_s);
        return;
    }
    const QFileInfo info(source);
    QString target = QDir(destination).filePath(info.fileName());
    const bool exists = QFileInfo::exists(target) || QFileInfo(target).isSymLink();
    if (exists && mode == u"new"_s) {
        Q_EMIT copied(0, 0, target, u"exists"_s);
        return;
    }
    if (exists && mode == u"keep-both"_s) {
        const QString base = info.isDir() ? info.fileName() : info.completeBaseName();
        const QString extension = info.isDir() || info.suffix().isEmpty() ? QString() : u'.' + info.suffix();
        target = QDir(destination).filePath(base + u" ("_s + suffix + u')' + extension);
        for (int n = 2; QFileInfo::exists(target) || QFileInfo(target).isSymLink(); ++n) {
            target = QDir(destination).filePath(base + u" ("_s + suffix + u' ' + QString::number(n) + u')' + extension);
        }
    }
    if (exists && mode == u"replace"_s) {
        // The way back: the item replaced is in the Trash.
        if (!QFile::moveToTrash(target)) {
            Q_EMIT copied(0, 0, target, u"trash"_s);
            return;
        }
    }

    m_copying = true;
    Q_EMIT copyingChanged();
    QPointer<RingFiles> self(this);
    QThread *thread = QThread::create([self, source, target] {
        const CopyResult result = copyTree(source, target);
        QMetaObject::invokeMethod(
            self,
            [self, result, target] {
                if (!self) {
                    return;
                }
                self->m_copying = false;
                Q_EMIT self->copyingChanged();
                Q_EMIT self->copied(result.files, result.skipped, target, result.failed ? u"write"_s : QString());
            },
            Qt::QueuedConnection);
    });
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    thread->start();
}

void RingFiles::showFolder(const QString &path) const
{
    const QFileInfo info(path);
    QDesktopServices::openUrl(QUrl::fromLocalFile(info.isDir() ? path : info.absolutePath()));
}
