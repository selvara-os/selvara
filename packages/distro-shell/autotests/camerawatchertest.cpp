/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "camerawatcher.h"

#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

#include <unistd.h>

// The camera indicator's watcher (F54): opening and closing a device file
// is seen through inotify, the process holding it is found by a scan on a
// worker thread, and nothing is scanned while no device is touched. A
// temporary folder stands in for /dev, the real /proc is scanned, and this
// test process is the one that holds the "camera".
class CameraWatcherTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase()
    {
        QVERIFY(m_devices.isValid());
        QFile device(m_devices.filePath(QStringLiteral("video0")));
        QVERIFY(device.open(QIODevice::WriteOnly));
    }

    void openAndClose()
    {
        CameraWatcher watcher(nullptr, m_devices.path());
        QVERIFY(watcher.watching());
        QTRY_COMPARE(watcher.scans(), 1);
        QTest::qWait(100);
        QVERIFY(!watcher.holder().inUse);

        QSignalSpy changed(&watcher, &CameraWatcher::changed);
        QFile device(m_devices.filePath(QStringLiteral("video0")));
        QVERIFY(device.open(QIODevice::ReadOnly));
        QTRY_COMPARE_WITH_TIMEOUT(changed.count(), 1, 3000);
        const CameraWatcher::Holder held = watcher.holder();
        QVERIFY(held.inUse);
        QCOMPARE(held.pid, uint(::getpid()));
        QCOMPARE(held.program, QFileInfo(QCoreApplication::applicationFilePath()).fileName());

        device.close();
        QTRY_COMPARE_WITH_TIMEOUT(changed.count(), 2, 3000);
        QVERIFY(!watcher.holder().inUse);
        QCOMPARE(watcher.holder().pid, 0u);
    }

    // Idle means idle: no scan runs while no device is opened or closed.
    void noPollingWhileIdle()
    {
        CameraWatcher watcher(nullptr, m_devices.path());
        QTRY_COMPARE(watcher.scans(), 1);
        QTest::qWait(3500);
        QCOMPARE(watcher.scans(), 1);
    }

    // A camera plugged in after the start is watched as well.
    void deviceAddedLater()
    {
        CameraWatcher watcher(nullptr, m_devices.path());
        QTRY_COMPARE(watcher.scans(), 1);
        QSignalSpy changed(&watcher, &CameraWatcher::changed);
        QFile added(m_devices.filePath(QStringLiteral("video1")));
        QVERIFY(added.open(QIODevice::WriteOnly));
        added.close();
        QTest::qWait(400);
        QVERIFY(added.open(QIODevice::ReadOnly));
        QTRY_VERIFY_WITH_TIMEOUT(watcher.holder().inUse, 3000);
        added.close();
        QTRY_VERIFY_WITH_TIMEOUT(!watcher.holder().inUse, 3000);
        QFile::remove(added.fileName());
    }

    // Other files of the device folder do not start a scan.
    void otherDevicesIgnored()
    {
        CameraWatcher watcher(nullptr, m_devices.path());
        QTRY_COMPARE(watcher.scans(), 1);
        QFile other(m_devices.filePath(QStringLiteral("ttyS9")));
        QVERIFY(other.open(QIODevice::WriteOnly));
        other.close();
        QVERIFY(other.open(QIODevice::ReadOnly));
        other.close();
        QTest::qWait(600);
        QCOMPARE(watcher.scans(), 1);
        QFile::remove(other.fileName());
    }

    void mediaServer()
    {
        QVERIFY(CameraWatcher::isMediaServer(QStringLiteral("pipewire")));
        QVERIFY(CameraWatcher::isMediaServer(QStringLiteral("/usr/bin/wireplumber")));
        QVERIFY(!CameraWatcher::isMediaServer(QStringLiteral("firefox-esr")));
    }

    // A watcher destroyed while its scan runs waits for it.
    void destroyedWhileScanning()
    {
        for (int i = 0; i < 20; ++i) {
            CameraWatcher watcher(nullptr, m_devices.path());
        }
        QTest::qWait(50);
    }

private:
    QTemporaryDir m_devices;
};

QTEST_GUILESS_MAIN(CameraWatcherTest)
#include "camerawatchertest.moc"
