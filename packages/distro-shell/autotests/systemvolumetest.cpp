/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "systemvolume.h"

#include <QTemporaryDir>
#include <QtTest>

class SystemVolumeTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void anOperatingSystemIsASystem()
    {
        QTemporaryDir root;
        QVERIFY(root.isValid());
        QVERIFY(QDir(root.path()).mkpath(QStringLiteral("etc")));
        QVERIFY(QDir(root.path()).mkpath(QStringLiteral("usr/bin")));
        QFile release(root.filePath(QStringLiteral("etc/os-release")));
        QVERIFY(release.open(QIODevice::WriteOnly));
        release.write("NAME=Test\n");
        release.close();
        QVERIFY(SystemVolume::holdsOperatingSystem(root.path()));
        QVERIFY(SystemVolume::isSystem(root.path(), QString()));
    }

    void aDiskWithFilesIsNot()
    {
        QTemporaryDir disk;
        QVERIFY(disk.isValid());
        QVERIFY(QDir(disk.path()).mkpath(QStringLiteral("Photos")));
        QVERIFY(QDir(disk.path()).mkpath(QStringLiteral("etc")));
        // An etc folder alone, or an os-release without /usr/bin, is not a system.
        QFile release(disk.filePath(QStringLiteral("etc/os-release")));
        QVERIFY(release.open(QIODevice::WriteOnly));
        release.close();
        QVERIFY(!SystemVolume::holdsOperatingSystem(disk.path()));
        QVERIFY(!SystemVolume::isSystem(disk.path(), QString()));
        QVERIFY(!SystemVolume::holdsOperatingSystem(QStringLiteral("/nonexistent/disk")));
    }

    void theSameDeviceAsTheRunningSystemIsASystem()
    {
        const QString own = QString::fromUtf8(QStorageInfo::root().device());
        QVERIFY(!own.isEmpty());
        // The root itself, and another mount point of its device (a Btrfs
        // top level shows up as one) are the running system.
        QVERIFY(SystemVolume::isOnDevice(QStringLiteral("/"), own));
        QVERIFY(SystemVolume::isSystem(QStringLiteral("/"), own));
        // A different file system is not.
        QVERIFY(!SystemVolume::isOnDevice(QStringLiteral("/proc"), own));
        QVERIFY(!SystemVolume::isOnDevice(QStringLiteral("/"), QString()));
    }
};

QTEST_APPLESS_MAIN(SystemVolumeTest)
#include "systemvolumetest.moc"
