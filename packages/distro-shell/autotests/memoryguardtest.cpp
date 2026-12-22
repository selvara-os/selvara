/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "memoryguard.h"

#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTest>

using namespace Qt::StringLiterals;

#include <unistd.h>

// Which processes the shell lists and may close (Block 2 items 3, 4).
class MemoryGuardTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void managerCgroupIsTheUserManager()
    {
        QCOMPARE(MemoryGuard::managerCgroup(u"0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-firefox-12.scope"_s),
                 u"/user.slice/user-1000.slice/user@1000.service"_s);
        QCOMPARE(MemoryGuard::managerCgroup(u"0::/user.slice/user-1000.slice/session-3.scope"_s), QString());
        QCOMPARE(MemoryGuard::managerCgroup(QString()), QString());
    }

    void appUnitIsDirectlyUnderAppSlice()
    {
        QCOMPARE(MemoryGuard::appUnit(u"0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-org.kde.dolphin@1.service"_s),
                 u"app-org.kde.dolphin@1.service"_s);
        QCOMPARE(MemoryGuard::appUnit(u"0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-x.scope/sub"_s), u"app-x.scope"_s);
        QCOMPARE(MemoryGuard::appUnit(u"0::/user.slice/user-1000.slice/user@1000.service/session.slice/selvara-shell.service"_s), QString());
    }

    void sessionUnitsAreProtected_data()
    {
        QTest::addColumn<QString>("unit");
        QTest::addColumn<bool>("isProtected");
        QTest::newRow("shell") << u"app-selvara\\x2dshell@1.service"_s << true;
        QTest::newRow("kwin") << u"app-org.kde.kwin_wayland-2.scope"_s << true;
        QTest::newRow("plasmashell") << u"app-org.kde.plasmashell@autostart.service"_s << true;
        QTest::newRow("portal") << u"app-xdg-desktop-portal-3.scope"_s << true;
        QTest::newRow("portal service") << u"xdg-desktop-portal-gtk.service"_s << true;
        QTest::newRow("agent") << u"ssh-agent.service"_s << true;
        QTest::newRow("systemd-run job") << u"stress-hog.service"_s << false;
        QTest::newRow("pipewire") << u"app-pipewire@autostart.service"_s << true;
        QTest::newRow("firefox") << u"app-firefox-4.scope"_s << false;
        QTest::newRow("flatpak librewolf") << u"app-flatpak-io.gitlab.librewolf\\x2dcommunity-5.scope"_s << false;
        QTest::newRow("settings") << u"app-selvara\\x2dsettings@6e757bbcdbb8432e885fc361c680f239.service"_s << false;
    }
    void sessionUnitsAreProtected()
    {
        QFETCH(QString, unit);
        QFETCH(bool, isProtected);
        QCOMPARE(MemoryGuard::isProtectedUnit(unit), isProtected);
    }

    void unitNameMapsToTheDesktopId_data()
    {
        QTest::addColumn<QString>("unit");
        QTest::addColumn<QString>("id");
        QTest::newRow("service") << u"app-org.kde.dolphin@1.service"_s << u"org.kde.dolphin"_s;
        QTest::newRow("scope") << u"app-firefox-4.scope"_s << u"firefox"_s;
        QTest::newRow("flatpak") << u"app-flatpak-io.gitlab.librewolf\\x2dcommunity-5.scope"_s << u"io.gitlab.librewolf-community"_s;
        QTest::newRow("chromium app") << u"app-chatgpt@8f2c.service"_s << u"chatgpt"_s;
        QTest::newRow("hex id") << u"app-selvara\\x2dsettings@6e757bbcdbb8432e885fc361c680f239.service"_s << u"selvara-settings"_s;
    }
    void unitNameMapsToTheDesktopId()
    {
        QFETCH(QString, unit);
        QFETCH(QString, id);
        QCOMPARE(MemoryGuard::desktopId(unit), id);
    }

    // A fixture tree of a unit: anonymous and shared memory from memory.stat
    // plus swap; page cache and mapped files are not counted (a closed
    // application gives back only what is its own).
    void unitBytesAreAnonShmemAndSwap()
    {
        QTemporaryDir tree;
        QVERIFY(tree.isValid());
        auto write = [&tree](const QString &name, const QByteArray &text) {
            QFile file(tree.filePath(name));
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(text);
        };
        write(u"memory.stat"_s, "anon 1000\nfile 99999\nkernel 5\nshmem 200\nfile_mapped 7\n");
        write(u"memory.swap.current"_s, "300\n");
        QCOMPARE(MemoryGuard::unitBytes(tree.path()), qint64(1500));
        // No memory.stat (a unit that is gone): nothing.
        QTemporaryDir empty;
        QCOMPARE(MemoryGuard::unitBytes(empty.path()), qint64(0));
    }

    void samplesAreReadFromPressureAndMeminfo()
    {
        const QByteArray pressure = "some avg10=42.50 avg60=10.00 avg300=1.00 total=123\nfull avg10=12.25 avg60=5.00 avg300=0.50 total=45\n";
        const QByteArray meminfo = "MemTotal:       16000000 kB\nMemFree: 100 kB\nMemAvailable:    960000 kB\nSwapTotal:      12000000 kB\nSwapFree:        1800000 kB\n";
        const MemorySample sample = MemoryGuard::parseSample(5000, pressure, meminfo);
        QCOMPARE(sample.timeMs, qint64(5000));
        QCOMPARE(sample.someAvg10, 42.5);
        QCOMPARE(sample.fullAvg10, 12.25);
        QCOMPARE(sample.available, 0.06);
        QCOMPARE(sample.swapUsed, 0.85);
        // Without swap, and with no pressure file: nothing used, nothing stalled.
        const MemorySample bare = MemoryGuard::parseSample(0, QByteArray(), "MemTotal: 4000000 kB\nMemAvailable: 2000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n");
        QCOMPARE(bare.swapUsed, 0.0);
        QCOMPARE(bare.someAvg10, 0.0);
        QCOMPARE(bare.available, 0.5);
    }

    // The trigger logic end to end with fake samples: the figures the guard
    // reads are the ones the policy acts on.
    void fakeSamplesDriveThePolicy()
    {
        MemoryPolicy policy;
        const QByteArray meminfo = "MemTotal: 4000000 kB\nMemAvailable: 200000 kB\nSwapTotal: 4000000 kB\nSwapFree: 400000 kB\n";
        MemoryPolicy::Action last = MemoryPolicy::Action::None;
        for (int second = 0; second <= 6; ++second) {
            last = policy.update(MemoryGuard::parseSample(second * 1000, "some avg10=1.00 x\nfull avg10=0.00 x\n", meminfo));
            if (last != MemoryPolicy::Action::None) {
                break;
            }
        }
        QCOMPARE(last, MemoryPolicy::Action::Warn); // 5% available, 90% swap: asks after 5 s
    }

    void ownProcessIsNeverOffered()
    {
        MemoryGuard guard;
        const QVariantMap own = guard.footprint(int(getpid()));
        QVERIFY(!own.value(u"canQuit"_s).toBool());
        QVERIFY(!guard.footprint(1).value(u"canQuit"_s).toBool());
        QVERIFY(!guard.footprint(0).value(u"canQuit"_s).toBool());
    }

    void aProcessOfThisSessionHasASize()
    {
        MemoryGuard guard;
        // The parent process (the test runner) is ours and not a session part.
        const QVariantMap parent = guard.footprint(int(getppid()));
        QVERIFY(!parent.value(u"key"_s).toString().isEmpty());
    }
};

QTEST_GUILESS_MAIN(MemoryGuardTest)
#include "memoryguardtest.moc"
