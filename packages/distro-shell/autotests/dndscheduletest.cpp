/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "dndschedule.h"

#include <QTest>
#include <QTimeZone>

// The hours of scheduled Do Not Disturb: which window holds a moment and
// when the next one starts or ends.
class DndScheduleTest : public QObject
{
    Q_OBJECT

    static QDateTime dt(int day, int hour, int minute)
    {
        // 2026-11-16 is a Monday.
        return QDateTime(QDate(2026, 11, day), QTime(hour, minute), QTimeZone::UTC);
    }
    const QList<int> all = {1, 2, 3, 4, 5, 6, 7};

private Q_SLOTS:
    void insideAcrossMidnight()
    {
        // Late evening: the window ends the next morning.
        QCOMPARE(DndSchedule::activeEnd(dt(16, 23, 0), QTime(22, 0), QTime(7, 0), all), dt(17, 7, 0));
        // After midnight: the window that started the day before.
        QCOMPARE(DndSchedule::activeEnd(dt(17, 3, 0), QTime(22, 0), QTime(7, 0), all), dt(17, 7, 0));
    }
    void outside()
    {
        QVERIFY(!DndSchedule::activeEnd(dt(16, 12, 0), QTime(22, 0), QTime(7, 0), all).isValid());
        // The end is outside, the start is inside.
        QVERIFY(!DndSchedule::activeEnd(dt(17, 7, 0), QTime(22, 0), QTime(7, 0), all).isValid());
        QVERIFY(DndSchedule::activeEnd(dt(16, 22, 0), QTime(22, 0), QTime(7, 0), all).isValid());
    }
    void sameDay()
    {
        QCOMPARE(DndSchedule::activeEnd(dt(16, 10, 0), QTime(9, 0), QTime(12, 30), all), dt(16, 12, 30));
        QVERIFY(!DndSchedule::activeEnd(dt(16, 13, 0), QTime(9, 0), QTime(12, 30), all).isValid());
    }
    void days()
    {
        // Only Monday: a window that started on Monday night still holds
        // Tuesday 03:00, and Tuesday night is not one.
        const QList<int> monday = {1};
        QCOMPARE(DndSchedule::activeEnd(dt(17, 3, 0), QTime(22, 0), QTime(7, 0), monday), dt(17, 7, 0));
        QVERIFY(!DndSchedule::activeEnd(dt(17, 23, 0), QTime(22, 0), QTime(7, 0), monday).isValid());
        QVERIFY(!DndSchedule::activeEnd(dt(16, 12, 0), QTime(22, 0), QTime(7, 0), {}).isValid());
    }
    void next()
    {
        QCOMPARE(DndSchedule::nextChange(dt(16, 12, 0), QTime(22, 0), QTime(7, 0), all), dt(16, 22, 0));
        QCOMPARE(DndSchedule::nextChange(dt(16, 23, 0), QTime(22, 0), QTime(7, 0), all), dt(17, 7, 0));
        QVERIFY(!DndSchedule::nextChange(dt(16, 23, 0), QTime(22, 0), QTime(7, 0), {}).isValid());
        QVERIFY(!DndSchedule::nextChange(dt(16, 23, 0), QTime(8, 0), QTime(8, 0), all).isValid());
    }
};

QTEST_GUILESS_MAIN(DndScheduleTest)
#include "dndscheduletest.moc"
