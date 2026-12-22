// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "fsutil.h"
#include "pickmodel.h"

#include <QMap>

#include <atomic>
#include <functional>

namespace Migration
{

// What copying the chosen files and folders did, per folder of the other
// system (by key: "documents", "pictures", ...).
struct FolderImport {
    // The new folder that holds what came from each folder, by key.
    QMap<QString, QString> targets;
    // The keys in the order they were copied.
    QStringList order;
    QMap<QString, CopyResult> done;
    // Chosen things that were not copied because the copy stopped (disk
    // full or cancelled): their paths.
    QStringList notReached;
};

// Copies every job of JOBS into one new folder called NAME inside the
// folder DESTINATIONS gives for its key. Nothing is skipped without being
// recorded: a file or folder that cannot be read ends up in CopyResult::failed,
// and what was not reached after a full disk or a cancel in notReached.
// PROGRESS is told how many bytes were just written.
FolderImport copyJobs(const QList<PickModel::Job> &jobs, const QMap<QString, QString> &destinations, const QString &name, const std::function<void(qint64)> &progress,
                      const std::atomic_bool *cancel);

}
