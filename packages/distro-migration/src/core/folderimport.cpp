// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "folderimport.h"

#include <QDir>
#include <QFileInfo>

namespace Migration
{

FolderImport copyJobs(const QList<PickModel::Job> &jobs, const QMap<QString, QString> &destinations, const QString &name, const std::function<void(qint64)> &progress,
                      const std::atomic_bool *cancel)
{
    FolderImport result;
    bool stopped = false;
    for (const PickModel::Job &job : jobs) {
        if (stopped || (cancel && cancel->load())) {
            stopped = true;
            result.notReached.append(job.source);
            continue;
        }
        const QString &key = job.key;
        if (!result.targets.contains(key)) {
            result.targets.insert(key, uniqueChild(destinations.value(key), name));
            result.order << key;
        }
        const QString target = result.targets.value(key) + job.source.mid(job.rootPath.size());
        CopyResult &total = result.done[key];
        if (job.isDir) {
            const CopyResult copied = copyTree(job.source, target, progress, cancel, job.leftOut);
            total.bytes += copied.bytes;
            total.files += copied.files;
            total.skipped += copied.skipped;
            total.failed += copied.failed;
            total.noSpace = total.noSpace || copied.noSpace;
            total.cancelled = total.cancelled || copied.cancelled;
        } else {
            if (!QDir().mkpath(QFileInfo(target).path())) {
                total.failed.append(job.source);
            } else {
                copyFile(job.source, target, &total, progress, cancel);
            }
        }
        if (total.noSpace || total.cancelled) {
            stopped = true;
        }
    }
    return result;
}

}
