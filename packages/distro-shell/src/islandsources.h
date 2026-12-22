/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDate>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QVariantList>

// Today's events for the Activity Island, from local calendar files only
// (ADR-0223): the iCalendar (.ics) files in
// ~/.local/share/@DISTRO_ID@/calendar/, single and repeating events. Nothing
// is read from the network.
// Files are read only when the island asks (it opens), never in the
// background.
class CalendarEvents : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    struct Event {
        QDateTime start;
        bool allDay = false;
        QString title;
    };
    // The events of one iCalendar text that fall on the day, single or
    // repeating (RRULE with FREQ DAILY, WEEKLY, MONTHLY or YEARLY, INTERVAL,
    // COUNT, UNTIL and weekly BYDAY; EXDATE).
    static QList<Event> parse(const QString &text, const QDate &day);

    // The events of a day, sorted by start: maps with "title", "time"
    // (the start in the locale's short format, empty for all-day events)
    // and "allDay".
    Q_INVOKABLE QVariantList eventsOn(const QDate &day) const;

    // The events of a span of days, for the Calendar widget's list of what
    // is coming: maps with "title", "time", "allDay" and "day" (the day as
    // an ISO date). The files are read once for the whole span.
    Q_INVOKABLE QVariantList eventsBetween(const QDate &from, const QDate &to) const;

    // The first event with a time of day that starts after now, or started
    // less than five minutes before, within seven days: "title" and
    // "startMs". Empty when there is none. Reads the .ics files of directory.
    static QVariantMap nextAfter(const QString &directory, const QDateTime &now);
};
