// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QString>
#include <QStringList>

#include <atomic>
#include <functional>

namespace Migration
{

struct TreeSize {
    qint64 bytes = 0;
    int files = 0;
};

// The logical size of a folder and everything in it.
// Links are never followed. The scan stays on the disk and the btrfs
// subvolume of PATH (other mounts, subvolumes and snapshot folders are not
// entered), counts a file with several hard links once, and leaves out
// EXCLUDED: a folder, or a folder with " 2", " 3" ... added to its name (where a
// copy is going to be written, which may lie under PATH).
TreeSize treeSize(const QString &path, const std::atomic_bool *cancel = nullptr, const QStringList &excluded = {});

// True for the folders that hold snapshots or backups of a whole disk.
bool isSnapshotFolder(const QString &name);

struct DirEntry {
    QString name;
    bool isDir = false;
    // For a file: its logical size.
    qint64 bytes = 0;
};

// What a folder holds that a copy would enter: files and folders, no links
// (never followed), nothing from another disk or subvolume, no snapshot
// folders, none of EXCLUDED. A folder that cannot be read gives nothing.
QList<DirEntry> listFolder(const QString &path, const std::atomic_bool *cancel = nullptr, const QStringList &excluded = {});

// Folders and files whose names contain NEEDLE (any case) below PATH,
// following the same rules as listFolder. Stops after LIMIT matches.
// Each match is a full path.
QStringList findByName(const QString &path, const QString &needle, int limit, const std::atomic_bool *cancel = nullptr, const QStringList &excluded = {});

struct CopyResult {
    qint64 bytes = 0;
    int files = 0;
    // Links, sockets and the like, which are left behind.
    int skipped = 0;
    // Files that could not be read or written.
    QStringList failed;
    bool noSpace = false;
    bool cancelled = false;
};

// Copies the content of SOURCE into DEST (created if needed), never
// writing to SOURCE. Existing files in DEST are kept: a copy never
// replaces anything. PROGRESS is told how many bytes were just written.
// The walk follows the same rules as treeSize for what it enters.
// LEFT_OUT are paths below SOURCE that are not copied.
CopyResult copyTree(const QString &source, const QString &dest, const std::function<void(qint64)> &progress, const std::atomic_bool *cancel = nullptr,
                    const QStringList &leftOut = {});

// Copies one file with the same rules; false when it could not be done.
bool copyFile(const QString &source, const QString &dest, CopyResult *result, const std::function<void(qint64)> &progress = {}, const std::atomic_bool *cancel = nullptr);

// DIR/NAME, or DIR/NAME 2, DIR/NAME 3 ... when the first is taken.
QString uniqueChild(const QString &dir, const QString &name);

// Bytes free on the disk that holds PATH (or its nearest existing parent).
qint64 freeSpace(const QString &path);

}
