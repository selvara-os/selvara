// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#include "core/calendarstore.h"

#include <KCalendarCore/Event>
#include <KCalendarCore/MemoryCalendar>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;
using SelvaraCalendar::CalendarStore;

class CalendarStoreTest final : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void parsesWeeklyEventAcrossDst();
    void preservesAllDayExclusiveEnd();
    void skipsExceptionDates();
    void findsReminderBeforeTimedEvent();
    void roundTripsCalendarFile();
    void localArchiveWritesAtomically();
};

void CalendarStoreTest::parsesWeeklyEventAcrossDst()
{
    const QByteArray source = R"(BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//SelvaraOS//Calendar//EN
BEGIN:VEVENT
UID:weekly-dst
DTSTART;TZID=America/New_York:20240303T090000
DTEND;TZID=America/New_York:20240303T100000
RRULE:FREQ=WEEKLY;COUNT=4
SUMMARY:Morning meeting
END:VEVENT
END:VCALENDAR
)";
    const auto calendar = CalendarStore::parseCalendar(source, QTimeZone("America/New_York"));
    QVERIFY(calendar);
    const auto rows = CalendarStore::occurrences(calendar, QDate(2024, 3, 3), QDate(2024, 3, 25), QTimeZone("America/New_York"), u"work"_s, u"#29b38a"_s);
    QCOMPARE(rows.size(), 4);
    const auto first = rows.at(0).toMap();
    const auto second = rows.at(1).toMap();
    QCOMPARE(QDateTime::fromMSecsSinceEpoch(first.value(u"startMs"_s).toLongLong(), QTimeZone("America/New_York")).time(), QTime(9, 0));
    QCOMPARE(QDateTime::fromMSecsSinceEpoch(second.value(u"startMs"_s).toLongLong(), QTimeZone("America/New_York")).date(), QDate(2024, 3, 10));
    QCOMPARE(QDateTime::fromMSecsSinceEpoch(second.value(u"startMs"_s).toLongLong(), QTimeZone("America/New_York")).time(), QTime(9, 0));
    QVERIFY(first.value(u"recurring"_s).toBool());
}

void CalendarStoreTest::preservesAllDayExclusiveEnd()
{
    const QByteArray source = R"(BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:all-day
DTSTART;VALUE=DATE:20240620
DTEND;VALUE=DATE:20240622
SUMMARY:Two day trip
END:VEVENT
END:VCALENDAR
)";
    const auto calendar = CalendarStore::parseCalendar(source, QTimeZone::UTC);
    QVERIFY(calendar);
    const auto rows = CalendarStore::occurrences(calendar, QDate(2024, 6, 20), QDate(2024, 6, 23), QTimeZone::UTC, u"personal"_s, u"#29b38a"_s);
    QCOMPARE(rows.size(), 1);
    QCOMPARE(rows.at(0).toMap().value(u"startDate"_s).toDate(), QDate(2024, 6, 20));
    QCOMPARE(rows.at(0).toMap().value(u"endDateKey"_s).toString(), QStringLiteral("2024-06-21"));
    QVERIFY(rows.at(0).toMap().value(u"allDay"_s).toBool());
}

void CalendarStoreTest::skipsExceptionDates()
{
    const QByteArray source = R"(BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:weekday
DTSTART;TZID=Europe/Rome:20240101T090000
DTEND;TZID=Europe/Rome:20240101T100000
RRULE:FREQ=DAILY;COUNT=4
EXDATE;TZID=Europe/Rome:20240102T090000
SUMMARY:Daily check-in
END:VEVENT
END:VCALENDAR
)";
    const auto calendar = CalendarStore::parseCalendar(source, QTimeZone("Europe/Rome"));
    QVERIFY(calendar);
    const auto rows = CalendarStore::occurrences(calendar, QDate(2024, 1, 1), QDate(2024, 1, 5), QTimeZone("Europe/Rome"), u"personal"_s, u"#29b38a"_s);
    QCOMPARE(rows.size(), 3);
    const auto date = QDateTime::fromMSecsSinceEpoch(rows.at(1).toMap().value(u"startMs"_s).toLongLong(), QTimeZone("Europe/Rome")).date();
    QCOMPARE(date, QDate(2024, 1, 3));
}

void CalendarStoreTest::findsReminderBeforeTimedEvent()
{
    const auto calendar = KCalendarCore::Calendar::Ptr(new KCalendarCore::MemoryCalendar(QTimeZone("Europe/Rome")));
    auto event = KCalendarCore::Event::Ptr(new KCalendarCore::Event);
    event->setUid(u"reminder"_s);
    event->setSummary(u"Dentist"_s);
    event->setDtStart(QDateTime(QDate(2024, 7, 10), QTime(9, 0), QTimeZone("Europe/Rome")));
    event->setDtEnd(QDateTime(QDate(2024, 7, 10), QTime(10, 0), QTimeZone("Europe/Rome")));
    auto alarm = event->newAlarm();
    alarm->setEnabled(true);
    alarm->setStartOffset(KCalendarCore::Duration(-15 * 60, KCalendarCore::Duration::Seconds));
    alarm->setDisplayAlarm(u"Dentist"_s);
    calendar->addEvent(event);
    const QDateTime after(QDate(2024, 7, 10), QTime(8, 30), QTimeZone("Europe/Rome"));
    const QDateTime before(QDate(2024, 7, 10), QTime(9, 0), QTimeZone("Europe/Rome"));
    QCOMPARE(CalendarStore::nextReminder(calendar, after, before), QDateTime(QDate(2024, 7, 10), QTime(8, 45), QTimeZone("Europe/Rome")));
}

void CalendarStoreTest::roundTripsCalendarFile()
{
    const auto calendar = KCalendarCore::Calendar::Ptr(new KCalendarCore::MemoryCalendar(QTimeZone("Europe/Rome")));
    auto event = KCalendarCore::Event::Ptr(new KCalendarCore::Event);
    event->setUid(u"round-trip"_s);
    event->setSummary(u"Review"_s);
    event->setDtStart(QDateTime(QDate(2024, 2, 1), QTime(11, 0), QTimeZone("Europe/Rome")));
    event->setDtEnd(QDateTime(QDate(2024, 2, 1), QTime(12, 0), QTimeZone("Europe/Rome")));
    event->recurrence()->setMonthly(1);
    calendar->addEvent(event);
    const auto bytes = CalendarStore::serializeCalendar(calendar);
    QVERIFY(bytes.contains("RRULE:FREQ=MONTHLY"));
    const auto parsed = CalendarStore::parseCalendar(bytes, QTimeZone("Europe/Rome"));
    QVERIFY(parsed);
    const auto rows = CalendarStore::occurrences(parsed, QDate(2024, 2, 1), QDate(2024, 4, 1), QTimeZone("Europe/Rome"), u"personal"_s, u"#29b38a"_s);
    QCOMPARE(rows.size(), 3);
}

void CalendarStoreTest::localArchiveWritesAtomically()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    SelvaraCalendar::LocalIcsArchive archive(temporary.path() + u"/calendar"_s);
    const QByteArray contents = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nEND:VCALENDAR\r\n";
    const QString path = temporary.path() + u"/calendar/personal.ics"_s;
    QVERIFY(archive.writeCalendar(path, contents));
    QCOMPARE(archive.calendarFiles(), QStringList{path});
    QCOMPARE(archive.readCalendar(path), contents);
}

QTEST_GUILESS_MAIN(CalendarStoreTest)
#include "calendarstoretest.moc"
