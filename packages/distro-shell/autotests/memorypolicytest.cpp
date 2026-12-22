/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "memorypolicy.h"

#include <QTest>

// When the shell asks the user about memory (Canopy Beta 1): it only warns,
// and nothing is ever closed by the policy.
class MemoryPolicyTest : public QObject
{
    Q_OBJECT

private:
    static MemorySample at(qint64 seconds, double full, double available = 0.5, double swap = 0.1, double some = 0)
    {
        MemorySample sample;
        sample.timeMs = seconds * 1000;
        sample.fullAvg10 = full;
        sample.someAvg10 = some;
        sample.available = available;
        sample.swapUsed = swap;
        return sample;
    }
    // One sample a second from FROM to TO (inclusive) at the same values; the
    // first action other than None, or None.
    static MemoryPolicy::Action run(MemoryPolicy &policy, qint64 from, qint64 to, double full, double available = 0.5, double swap = 0.1, double some = 0)
    {
        for (qint64 second = from; second <= to; ++second) {
            const auto action = policy.update(at(second, full, available, swap, some));
            if (action != MemoryPolicy::Action::None) {
                return action;
            }
        }
        return MemoryPolicy::Action::None;
    }

private Q_SLOTS:
    void calmDesktopNeverSpeaks()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 600, 3), MemoryPolicy::Action::None);
        QVERIFY(!policy.warned());
        QVERIFY(policy.idle(at(601, 3)));
    }

    void bigSwapInUseAloneNeverWarns()
    {
        // The incident of Canopy Beta 1: 16 GB machine, about 7 GB in swap, memory
        // still available. Nothing to ask.
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 3600, 2, 0.30, 0.92, 3), MemoryPolicy::Action::None);
        QVERIFY(!policy.warned());
    }

    void shortBurstDoesNotWarn()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 3, 60), MemoryPolicy::Action::None);
        QCOMPARE(run(policy, 4, 60, 2), MemoryPolicy::Action::None);
        QVERIFY(!policy.warned());
    }

    void fullStallWarnsAfterFiveSeconds()
    {
        MemoryPolicy policy;
        QCOMPARE(policy.update(at(0, 30)), MemoryPolicy::Action::None);
        QCOMPARE(policy.update(at(4, 30)), MemoryPolicy::Action::None);
        QCOMPARE(policy.update(at(5, 30)), MemoryPolicy::Action::Warn);
        QVERIFY(policy.warned());
        // And not again while it lasts, at the same pressure.
        QCOMPARE(run(policy, 6, 200, 30), MemoryPolicy::Action::None);
    }

    void someStallWarnsAfterTenSeconds()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 9, 5, 0.5, 0.1, 45), MemoryPolicy::Action::None);
        QCOMPARE(policy.update(at(10, 5, 0.5, 0.1, 45)), MemoryPolicy::Action::Warn);
        // Below 40% it does not.
        MemoryPolicy below;
        QCOMPARE(run(below, 0, 120, 5, 0.5, 0.1, 35), MemoryPolicy::Action::None);
    }

    void littleMemoryAndFullSwapWarns()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 4, 2, 0.06, 0.85), MemoryPolicy::Action::None);
        QCOMPARE(policy.update(at(5, 2, 0.06, 0.85)), MemoryPolicy::Action::Warn);
        // Little memory but a swap that is far from full: no.
        MemoryPolicy roomy;
        QCOMPARE(run(roomy, 0, 120, 2, 0.04, 0.60), MemoryPolicy::Action::None);
        // A full swap but memory to spare: no.
        MemoryPolicy spare;
        QCOMPARE(run(spare, 0, 120, 2, 0.20, 0.95), MemoryPolicy::Action::None);
    }

    void neverClosesAnything()
    {
        // There is no "close" answer any more: however bad and however long, only Warn exists.
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 10, 90, 0.01, 0.99, 95), MemoryPolicy::Action::Warn);
        QCOMPARE(run(policy, 6, 94, 90, 0.01, 0.99, 95), MemoryPolicy::Action::None);
        QCOMPARE(run(policy, 95, 100, 90, 0.01, 0.99, 95), MemoryPolicy::Action::Warn); // asks again, never closes
    }

    void asksAgainOnlyAfterFiveMinutes()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 10, 30), MemoryPolicy::Action::Warn); // at 5
        // Calm for long enough: the state resets, but the wait does not.
        QCOMPARE(run(policy, 6, 40, 2, 0.5), MemoryPolicy::Action::None);
        QVERIFY(!policy.warned());
        QCOMPARE(run(policy, 41, 300, 40), MemoryPolicy::Action::None);
        QCOMPARE(run(policy, 301, 320, 40), MemoryPolicy::Action::Warn);
    }

    void worseAsksSooner()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 10, 30), MemoryPolicy::Action::Warn); // at 5
        // Same pressure: no.
        QCOMPARE(run(policy, 6, 200, 30), MemoryPolicy::Action::None);
        // Worse (full 55%): after 90 s from the first.
        MemoryPolicy second;
        QCOMPARE(run(second, 0, 10, 30), MemoryPolicy::Action::Warn);
        QCOMPARE(run(second, 6, 94, 55), MemoryPolicy::Action::None);
        QCOMPARE(run(second, 95, 100, 55), MemoryPolicy::Action::Warn);
    }

    void fallingPressureEndsTheWarning()
    {
        MemoryPolicy policy;
        QCOMPARE(run(policy, 0, 5, 40), MemoryPolicy::Action::Warn);
        QCOMPARE(run(policy, 6, 200, 4, 0.4), MemoryPolicy::Action::None);
        QVERIFY(!policy.warned());
    }
};

QTEST_GUILESS_MAIN(MemoryPolicyTest)
#include "memorypolicytest.moc"
