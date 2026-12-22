/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "unresponsivewindows.h"

#include <QSignalSpy>
#include <QTest>

using namespace Qt::StringLiterals;

// What the KWin script reports: windows that do not answer, by process.
class UnresponsiveTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void nothingIsMarkedAtFirst()
    {
        UnresponsiveWindows windows;
        QVERIFY(!windows.isUnresponsive(1234));
    }

    void aWindowMarksItsProcessUntilItAnswers()
    {
        UnresponsiveWindows windows;
        QSignalSpy changed(&windows, &UnresponsiveWindows::changed);
        windows.set(u"{a}"_s, 1234, true);
        QVERIFY(windows.isUnresponsive(1234));
        QVERIFY(!windows.isUnresponsive(99));
        QCOMPARE(changed.count(), 1);
        // The same report again changes nothing.
        windows.set(u"{a}"_s, 1234, true);
        QCOMPARE(changed.count(), 1);
        windows.set(u"{a}"_s, 1234, false);
        QVERIFY(!windows.isUnresponsive(1234));
        QCOMPARE(changed.count(), 2);
    }

    void twoWindowsOfOneProcess()
    {
        UnresponsiveWindows windows;
        windows.set(u"{a}"_s, 7, true);
        windows.set(u"{b}"_s, 7, true);
        windows.set(u"{a}"_s, 7, false);
        QVERIFY(windows.isUnresponsive(7)); // {b} still does not answer
        windows.set(u"{b}"_s, 7, false);
        QVERIFY(!windows.isUnresponsive(7));
    }

    void aClosedWindowThatNeverWasMarkedIsIgnored()
    {
        UnresponsiveWindows windows;
        QSignalSpy changed(&windows, &UnresponsiveWindows::changed);
        windows.set(u"{x}"_s, 5, false);
        windows.set(u"{y}"_s, 0, true); // no process number: not usable
        QCOMPARE(changed.count(), 0);
    }
};

QTEST_GUILESS_MAIN(UnresponsiveTest)
#include "unresponsivetest.moc"
