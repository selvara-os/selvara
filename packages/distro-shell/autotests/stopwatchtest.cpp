/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "stopwatch.h"

#include <QSignalSpy>
#include <QTest>

// The stopwatch of the Island and of the taskbar's live activity, on a clock
// of the test's own: it counts while it runs, keeps its time when paused,
// starts again from it, and goes back to zero on reset.
class StopwatchTest : public QObject
{
    Q_OBJECT

private:
    qint64 m_now = 5000000;
    Stopwatch *make()
    {
        return new Stopwatch(this, [this] { return m_now; });
    }

private Q_SLOTS:
    void clockText()
    {
        QCOMPARE(Stopwatch::clockText(0), QStringLiteral("00:00"));
        QCOMPARE(Stopwatch::clockText(65), QStringLiteral("01:05"));
        QCOMPARE(Stopwatch::clockText(3600 + 59), QStringLiteral("60:59"));
        QCOMPARE(Stopwatch::clockText(-4), QStringLiteral("00:00"));
    }

    void startsAndCounts()
    {
        Stopwatch *watch = make();
        QVERIFY(!watch->running());
        QVERIFY(!watch->hasTime());
        watch->start();
        QVERIFY(watch->running());
        QVERIFY(watch->hasTime());
        m_now += 2500;
        watch->refresh();
        QCOMPARE(watch->seconds(), 2);
        QCOMPARE(watch->text(), QStringLiteral("00:02"));
        delete watch;
    }

    void pauseKeepsTimeAndResumes()
    {
        Stopwatch *watch = make();
        watch->start();
        m_now += 61000;
        watch->pause();
        QVERIFY(!watch->running());
        QVERIFY(watch->hasTime());
        QCOMPARE(watch->seconds(), 61);
        // Time passes while paused: nothing is counted.
        m_now += 60000;
        watch->toggle();
        QVERIFY(watch->running());
        m_now += 1000;
        watch->refresh();
        QCOMPARE(watch->text(), QStringLiteral("01:02"));
        delete watch;
    }

    void resetGoesToZero()
    {
        Stopwatch *watch = make();
        QSignalSpy state(watch, &Stopwatch::stateChanged);
        watch->start();
        m_now += 3000;
        watch->pause();
        watch->reset();
        QVERIFY(!watch->running());
        QVERIFY(!watch->hasTime());
        QCOMPARE(watch->seconds(), 0);
        QVERIFY(state.count() >= 3);
        delete watch;
    }

    void signalsOnlyForWholeSeconds()
    {
        Stopwatch *watch = make();
        QSignalSpy seconds(watch, &Stopwatch::secondsChanged);
        watch->start();
        const int before = seconds.count();
        m_now += 400;
        watch->refresh();
        QCOMPARE(seconds.count(), before);
        m_now += 600;
        watch->refresh();
        QCOMPARE(seconds.count(), before + 1);
        QCOMPARE(watch->seconds(), 1);
        delete watch;
    }

    void pauseWhenIdleIsNoOp()
    {
        Stopwatch *watch = make();
        QSignalSpy state(watch, &Stopwatch::stateChanged);
        watch->pause();
        QCOMPARE(state.count(), 0);
        QVERIFY(!watch->hasTime());
        delete watch;
    }
};

QTEST_GUILESS_MAIN(StopwatchTest)
#include "stopwatchtest.moc"
