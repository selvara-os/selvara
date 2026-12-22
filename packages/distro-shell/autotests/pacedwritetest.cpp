/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "pacedwrite.h"

#include <QtTest>

class PacedWriteTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void theFirstValueGoesAtOnce()
    {
        QList<int> written;
        PacedWrite paced(40, [&](int value) { written << value; });
        paced.set(30);
        QCOMPARE(written, QList<int>{30});
        QCOMPARE(paced.wanted().value_or(-1), 30);
    }

    void aBurstEndsWithItsLastValue()
    {
        QList<int> written;
        int settled = 0;
        PacedWrite paced(40, [&](int value) { written << value; });
        paced.settled = [&] { ++settled; };
        for (int value = 1; value <= 100; ++value) {
            paced.set(value);
        }
        QCOMPARE(paced.wanted().value_or(-1), 100);
        QTRY_COMPARE(settled, 1);
        QCOMPARE(written, (QList<int>{1, 100}));
        QVERIFY(!paced.wanted());
    }

    void cancelDropsWhatWaits()
    {
        QList<int> written;
        PacedWrite paced(20, [&](int value) { written << value; });
        paced.set(10);
        paced.set(20);
        paced.cancel();
        QTest::qWait(80);
        QCOMPARE(written, QList<int>{10});
        QVERIFY(!paced.wanted());
    }
};

QTEST_GUILESS_MAIN(PacedWriteTest)
#include "pacedwritetest.moc"
