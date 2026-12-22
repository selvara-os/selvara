/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDir>
#include <QFileInfo>
#include <QStorageInfo>
#include <QString>

// Which mounted volumes are a computer's system and not something the person
// put in (Nightly 3, Block 1 item 19): the desktop shows only disks and USB
// drives, never "root". A volume is a system volume when
//  - it is on the same device as the running system (its Btrfs top level, a
//    second mount of the system's own disk), or
//  - it holds an operating system: a root file system has /etc/os-release
//    and /usr/bin (another Linux on this computer; those are reached from
//    the boot menu, not from the desktop).
namespace SystemVolume
{
inline bool holdsOperatingSystem(const QString &mountPath)
{
    const QDir root(mountPath);
    return root.exists(QStringLiteral("etc/os-release")) && root.exists(QStringLiteral("usr/bin"));
}

inline bool isOnDevice(const QString &mountPath, const QString &device)
{
    if (device.isEmpty()) {
        return false;
    }
    const QStorageInfo info(mountPath);
    return info.isValid() && info.device() == device.toUtf8();
}

// `ownDevice` is the device of "/" (QStorageInfo::root().device()).
inline bool isSystem(const QString &mountPath, const QString &ownDevice)
{
    return isOnDevice(mountPath, ownDevice) || holdsOperatingSystem(mountPath);
}
}
