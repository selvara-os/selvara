/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "islandtimer.h"

#include <QSignalSpy>
#include <QTest>

using namespace Qt::StringLiterals;

// The timer of the Island and of the taskbar's live activity on a clock of
// the test's own: it counts by the clock, holds while paused and takes
// more time.
class IslandTimerTest : public QObject
{
    Q_OBJECT

private:
    qint64 m_now = 1000000;
    int m_ended = 0;
    IslandTimer *make()
    {
        return new IslandTimer(this, [this] { return m_now; }, [this](const QString &, const QString &) { ++m_ended; });
    }

private Q_SLOTS:
    void init()
    {
        m_now = 1000000;
        m_ended = 0;
    }

    void countsByTheClock()
    {
        IslandTimer *timer = make();
        timer->start(120);
        QVERIFY(timer->running());
        QCOMPARE(timer->remaining(), 120);
        m_now += 30500;
        timer->update();
        QCOMPARE(timer->remaining(), 90);
        m_now += 90000;
        timer->update();
        QVERIFY(!timer->running());
        QCOMPARE(m_ended, 1);
    }

    void pauseHoldsTheTimeLeft()
    {
        IslandTimer *timer = make();
        QSignalSpy paused(timer, &IslandTimer::pausedChanged);
        timer->start(60);
        m_now += 10000;
        timer->update();
        timer->pause();
        QVERIFY(timer->paused());
        QVERIFY(timer->running());
        QCOMPARE(paused.count(), 1);
        // An hour later it still has fifty seconds and has not ended.
        m_now += 3600000;
        timer->update();
        QCOMPARE(timer->remaining(), 50);
        QCOMPARE(m_ended, 0);
        timer->resume();
        QVERIFY(!timer->paused());
        m_now += 20000;
        timer->update();
        QCOMPARE(timer->remaining(), 30);
        m_now += 30000;
        timer->update();
        QVERIFY(!timer->running());
        QCOMPARE(m_ended, 1);
    }

    void addTime()
    {
        IslandTimer *timer = make();
        timer->start(60);
        timer->addTime(60);
        QCOMPARE(timer->total(), 120);
        m_now += 61000;
        timer->update();
        QVERIFY(timer->running());
        QCOMPARE(timer->remaining(), 59);
        timer->pause();
        timer->addTime(60);
        QCOMPARE(timer->remaining(), 119);
        timer->stop();
        QVERIFY(!timer->running());
        QVERIFY(!timer->paused());
        // Nothing to add to a stopped timer.
        timer->addTime(60);
        QVERIFY(!timer->running());
    }

    void announceLeavesTheTimerAlone()
    {
        QStringList sent;
        IslandTimer timer(this, [this] { return m_now; }, [&sent](const QString &title, const QString &body) {
            sent << title << body;
        });
        timer.start(60);
        timer.announce(u"Focus complete"_s, u"Time for a break of 5 minutes."_s);
        QCOMPARE(sent, (QStringList{u"Focus complete"_s, u"Time for a break of 5 minutes."_s}));
        QVERIFY(timer.running());
        QCOMPARE(timer.remaining(), 60);
        QCOMPARE(m_ended, 0);
    }
};

QTEST_GUILESS_MAIN(IslandTimerTest)

#include "islandtimertest.moc"
