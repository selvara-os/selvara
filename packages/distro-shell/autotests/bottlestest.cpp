/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "bottles.h"

#include <QtTest>

using namespace Bottles;

class BottlesTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void percentOfTheWholeInstallation()
    {
        // Three operations (a runtime, an extension, the app): 1 of 3 done and
        // half of the second.
        QCOMPARE(overallPercent(0, 3, 0), 0);
        QCOMPARE(overallPercent(1, 3, 50), 50);
        QCOMPARE(overallPercent(2, 3, 100), 100);
        // Out of range values never leave 0 to 100; no operation counts as one.
        QCOMPARE(overallPercent(9, 3, 250), 100);
        QCOMPARE(overallPercent(-1, 3, -5), 0);
        QCOMPARE(overallPercent(0, 0, 40), 40);
    }

    void percentOfBytes()
    {
        QCOMPARE(Bottles::percentOfBytes(0, 1000), 0);
        QCOMPARE(Bottles::percentOfBytes(250, 1000), 25);
        QCOMPARE(Bottles::percentOfBytes(1000, 1000), 100);
        QCOMPARE(Bottles::percentOfBytes(2000, 1000), 100);
        // The sizes are not known: no percentage from bytes.
        QCOMPARE(Bottles::percentOfBytes(10, 0), -1);
    }

    void everyFailureSaysWhatToDo()
    {
        for (const Failure failure : {Failure::Network, Failure::NoSpace, Failure::NotAllowed, Failure::NotFound, Failure::Other}) {
            const QString text = failureMessage(failure);
            QVERIFY(!text.isEmpty());
            QVERIFY(text.contains(u"Bottles"));
            QVERIFY(!text.contains(u"flatpak", Qt::CaseInsensitive));
        }
        // A cancelled installation is not an error.
        QVERIFY(failureMessage(Failure::Cancelled).isEmpty());
        QVERIFY(failureMessage(Failure::None).isEmpty());
    }

    // With no connection Flatpak may report the remote or the ref as not found;
    // the person must read that there is no connection, not "not on Flathub".
    void outageIsNotAMissingRef()
    {
        using Bottles::refineFailure;
        QCOMPARE(refineFailure(Failure::NotFound, QStringLiteral("While fetching https://dl.flathub.org/repo/summary: [6] Could not resolve hostname")), Failure::Network);
        QCOMPARE(refineFailure(Failure::NotFound, QStringLiteral("Unable to load summary from remote flathub: Temporary failure in name resolution")), Failure::Network);
        QCOMPARE(refineFailure(Failure::Other, QStringLiteral("Failed to connect to dl.flathub.org port 443: Connection refused")), Failure::Network);
        // A real missing ref stays one.
        QCOMPARE(refineFailure(Failure::NotFound, QStringLiteral("No remote refs found for 'com.usebottles.bottles'")), Failure::NotFound);
        QCOMPARE(refineFailure(Failure::NotFound, QString()), Failure::NotFound);
        // Other kinds are never changed by the message.
        QCOMPARE(refineFailure(Failure::NoSpace, QStringLiteral("Could not resolve hostname")), Failure::NoSpace);
        QCOMPARE(refineFailure(Failure::Other, QStringLiteral("No space left on device")), Failure::NoSpace);
        QCOMPARE(refineFailure(Failure::Other, QStringLiteral("Not authorized")), Failure::NotAllowed);
        QCOMPARE(refineFailure(Failure::Other, QStringLiteral("something else")), Failure::Other);
        // What is read for each: no connection versus not found.
        QVERIFY(failureMessage(Failure::Network).contains(u"no internet connection"));
        QVERIFY(!failureMessage(Failure::Network).contains(u"Flathub"));
        QVERIFY(failureMessage(Failure::NotFound).contains(u"Flathub"));
    }

    void theProgramOpensInBottles()
    {
        const Command flatpak = openCommand(true, QStringLiteral("/tmp/setup.exe"));
        QCOMPARE(flatpak.program, QStringLiteral("flatpak"));
        QCOMPARE(flatpak.arguments, (QStringList{QStringLiteral("run"), QStringLiteral("com.usebottles.bottles"), QStringLiteral("-e"), QStringLiteral("/tmp/setup.exe")}));
        const Command system = openCommand(false, QStringLiteral("/tmp/a b.msi"));
        QCOMPARE(system.program, QStringLiteral("bottles"));
        QCOMPARE(system.arguments, (QStringList{QStringLiteral("-e"), QStringLiteral("/tmp/a b.msi")}));
    }
};

QTEST_GUILESS_MAIN(BottlesTest)
#include "bottlestest.moc"
