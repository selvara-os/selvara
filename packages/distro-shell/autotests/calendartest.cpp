/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "islandsources.h"

#include <QTest>

using namespace Qt::StringLiterals;

// The Activity Island's reading of local iCalendar files (ADR-0228).
class CalendarTest : public QObject
{
    Q_OBJECT

private:
    static QString event(const QString &lines)
    {
        return u"BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\n"_s + lines + u"\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"_s;
    }
    static QStringList titles(const QString &text, const QDate &day)
    {
        QStringList list;
        for (const auto &found : CalendarEvents::parse(text, day)) {
            list.append(found.title);
        }
        return list;
    }

private Q_SLOTS:
    void singleEvent()
    {
        const QString text = event(u"DTSTART:20261113T090000\r\nDTEND:20261113T100000\r\nSUMMARY:Dentist"_s);
        QCOMPARE(titles(text, QDate(2026, 11, 13)), QStringList{u"Dentist"_s});
        QVERIFY(titles(text, QDate(2026, 11, 14)).isEmpty());
    }

    void allDaySpan()
    {
        // The end date of an all-day event is the day after its last day.
        const QString text = event(u"DTSTART;VALUE=DATE:20261112\r\nDTEND;VALUE=DATE:20261114\r\nSUMMARY:Trip"_s);
        QCOMPARE(titles(text, QDate(2026, 11, 13)), QStringList{u"Trip"_s});
        QVERIFY(titles(text, QDate(2026, 11, 14)).isEmpty());
        QVERIFY(CalendarEvents::parse(text, QDate(2026, 11, 12)).first().allDay);
    }

    void foldedSummary()
    {
        const QString text = event(u"DTSTART:20261113T090000\r\nSUMMARY:Long\r\n  meeting\\, with notes"_s);
        QCOMPARE(titles(text, QDate(2026, 11, 13)), QStringList{u"Long meeting, with notes"_s});
    }

    void escapedSummaryPunctuation()
    {
        const QString text = event(u"DTSTART:20261113T090000\r\nSUMMARY:Review\\; budget\\, tax\\nnotes"_s);
        QCOMPARE(titles(text, QDate(2026, 11, 13)), QStringList{u"Review; budget, tax notes"_s});
    }

    void daily()
    {
        const QString text = event(u"DTSTART:20261101T080000\r\nRRULE:FREQ=DAILY;INTERVAL=2;COUNT=5\r\nSUMMARY:Run"_s);
        QCOMPARE(titles(text, QDate(2026, 11, 9)).size(), 1); // 1, 3, 5, 7, 9
        QVERIFY(titles(text, QDate(2026, 11, 10)).isEmpty());
        QVERIFY(titles(text, QDate(2026, 11, 11)).isEmpty()); // after COUNT
        QVERIFY(titles(text, QDate(2026, 10, 31)).isEmpty());
    }

    void weeklyByDayUntilExdate()
    {
        // 2 November 2026 is a Monday.
        const QString text = event(u"DTSTART:20261102T183000\r\nRRULE:FREQ=WEEKLY;BYDAY=MO,TH;UNTIL=20261126T235959Z\r\n"
                                   u"EXDATE:20261116T183000\r\nSUMMARY:Gym"_s);
        QCOMPARE(titles(text, QDate(2026, 11, 5)).size(), 1); // Thursday
        QCOMPARE(titles(text, QDate(2026, 11, 9)).size(), 1); // Monday
        QVERIFY(titles(text, QDate(2026, 11, 10)).isEmpty()); // Tuesday
        QVERIFY(titles(text, QDate(2026, 11, 16)).isEmpty()); // excluded
        QCOMPARE(titles(text, QDate(2026, 11, 26)).size(), 1); // last
        QVERIFY(titles(text, QDate(2026, 11, 30)).isEmpty()); // after UNTIL
    }

    void monthlyAndYearly()
    {
        const QString monthly = event(u"DTSTART;VALUE=DATE:20260131\r\nRRULE:FREQ=MONTHLY\r\nSUMMARY:Rent"_s);
        QCOMPARE(titles(monthly, QDate(2026, 3, 31)).size(), 1);
        QVERIFY(titles(monthly, QDate(2026, 2, 28)).isEmpty()); // no 31 February
        const QString yearly = event(u"DTSTART;VALUE=DATE:19900613\r\nRRULE:FREQ=YEARLY\r\nSUMMARY:Birthday"_s);
        QCOMPARE(titles(yearly, QDate(2026, 6, 13)), QStringList{u"Birthday"_s});
        QVERIFY(titles(yearly, QDate(2026, 6, 14)).isEmpty());
    }

    void sortedAllDayFirst()
    {
        const QString text = u"BEGIN:VCALENDAR\r\n"
                             u"BEGIN:VEVENT\r\nDTSTART:20261113T150000\r\nSUMMARY:Late\r\nEND:VEVENT\r\n"
                             u"BEGIN:VEVENT\r\nDTSTART:20261113T090000\r\nSUMMARY:Early\r\nEND:VEVENT\r\n"
                             u"BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20261113\r\nSUMMARY:Holiday\r\nEND:VEVENT\r\n"
                             u"END:VCALENDAR\r\n"_s;
        QCOMPARE(titles(text, QDate(2026, 11, 13)), (QStringList{u"Holiday"_s, u"Early"_s, u"Late"_s}));
    }
};

QTEST_GUILESS_MAIN(CalendarTest)

#include "calendartest.moc"
