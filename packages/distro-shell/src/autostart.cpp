/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "autostart.h"

#include <KConfigGroup>
#include <KDesktopFile>

#include <QDir>
#include <QFile>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace Autostart
{
namespace
{
QString entryFile(const QString &directory, const QString &desktopId)
{
    return directory + u'/' + (desktopId.endsWith(u".desktop"_s) ? desktopId : desktopId + u".desktop"_s);
}
}

QString directory()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/autostart"_s;
}

bool isEnabled(const QString &directory, const QString &desktopId)
{
    const QString path = entryFile(directory, desktopId);
    return QFile::exists(path) && !KDesktopFile(path).desktopGroup().readEntry("Hidden", false);
}

bool setEnabled(const QString &directory, const QString &desktopId, const QString &entryPath, bool enabled)
{
    const QString path = entryFile(directory, desktopId);
    if (!enabled) {
        return !QFile::exists(path) || QFile::remove(path);
    }
    if (QFile::exists(path)) {
        KDesktopFile file(path);
        if (!file.desktopGroup().readEntry("Hidden", false)) {
            return true;
        }
        file.desktopGroup().deleteEntry("Hidden");
        return file.sync(), true;
    }
    if (entryPath.isEmpty() || !QDir().mkpath(directory)) {
        return false;
    }
    // A copy of the system's entry keeps the permissions it had there,
    // read-only when it came from a read-only folder.
    if (!QFile::copy(entryPath, path)) {
        return false;
    }
    QFile::setPermissions(path, QFile::permissions(path) | QFileDevice::WriteOwner);
    return true;
}
}
