// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "core/inspector.h"

#include <QStringList>

namespace Migration
{

struct DiskScan {
    QList<OpenDisk> disks;
    // The disks this scan opened, to be closed again (UDisks object paths).
    QStringList openedByUs;
    // Disks that are encrypted and locked.
    int locked = 0;
    // Disks that could not be opened, with the reason in plain words.
    QStringList failures;
    // The disk service is not there.
    bool unavailable = false;
};

// Finds the other disks of this computer that hold a file system this
// system can read and opens each one for reading only (UDisks2). Never
// touches the disk this system runs from. Blocks while the person
// is asked for a password: call from a worker thread.
DiskScan openDisks();

// Closes the disks this scan opened.
void closeDisks(const QStringList &objectPaths);

}
