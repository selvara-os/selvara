/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "islandsources.h"

#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QSet>
#include <QFile>
#include <QLocale>
#include <QProcess>
#include <QStandardPaths>
#include <QTimeZone>

#include <algorithm>

using namespace Qt::StringLiterals;

namespace
{
// Unfolds iCalendar lines (RFC 5545 3.1): a line starting with a space or
// a tab continues the one before.
QStringList unfold(const QString &text)
{
    QStringList lines;
    const auto raw = text.split(u'\n');
    for (QString line : raw) {
        if (line.endsWith(u'\r')) {
            line.chop(1);
        }
        if (!lines.isEmpty() && (line.startsWith(u' ') || line.startsWith(u'\t'))) {
            lines.last().append(line.mid(1));
        } else {
            lines.append(line);
        }
    }
    return lines;
}

QString unescape(QString value)
{
    value.replace(u"\\n"_s, u" "_s).replace(u"\\N"_s, u" "_s).replace(u"\\,"_s, u","_s).replace(u"\\;"_s, u";"_s).replace(u"\\\\"_s, u"\\"_s);
    return value;
}

// A DTSTART or DTEND property: its parameters and value, as a local time;
// allDay for a DATE value.
QDateTime parseTime(const QString &line, bool *allDay)
{
    const qsizetype colon = line.indexOf(u':');
    const QString params = line.left(colon);
    const QString value = line.mid(colon + 1).trimmed();
    *allDay = params.contains(u"VALUE=DATE"_s) && !params.contains(u"VALUE=DATE-TIME"_s);
    if (*allDay || value.size() == 8) {
        *allDay = true;
        return QDateTime(QDate::fromString(value, u"yyyyMMdd"_s), QTime(0, 0));
    }
    QDateTime time = QDateTime::fromString(value.left(15), u"yyyyMMdd'T'HHmmss"_s);
    if (value.endsWith(u'Z')) {
        time.setTimeZone(QTimeZone::utc());
    } else if (const qsizetype tz = params.indexOf(u"TZID="_s); tz >= 0) {
        const QTimeZone zone(params.mid(tz + 5).section(u';', 0, 0).toUtf8());
        if (zone.isValid()) {
            time.setTimeZone(zone);
        }
    }
    return time.toLocalTime();
}
}

namespace
{
// Whether a repeating event (RFC 5545 RRULE: FREQ DAILY, WEEKLY, MONTHLY
// or YEARLY, with INTERVAL, COUNT, UNTIL and, weekly, BYDAY) has an
// occurrence that covers the day. Occurrences start on `first` and last
// `span` days; dates in `excluded` (EXDATE) are skipped.
bool repeatsOn(const QString &rule, const QDate &first, int span, const QSet<QDate> &excluded, const QDate &day)
{
    QHash<QString, QString> parts;
    for (const QString &part : rule.split(u';', Qt::SkipEmptyParts)) {
        parts.insert(part.section(u'=', 0, 0).toUpper(), part.section(u'=', 1));
    }
    const QString frequency = parts.value(u"FREQ"_s);
    const int interval = std::max(1, parts.value(u"INTERVAL"_s, u"1"_s).toInt());
    const int count = parts.value(u"COUNT"_s).toInt();
    const QDate until = QDate::fromString(parts.value(u"UNTIL"_s).left(8), u"yyyyMMdd"_s);
    static const QStringList weekdays{u"MO"_s, u"TU"_s, u"WE"_s, u"TH"_s, u"FR"_s, u"SA"_s, u"SU"_s};
    QList<int> byDay;
    for (const QString &name : parts.value(u"BYDAY"_s).split(u',', Qt::SkipEmptyParts)) {
        const int index = weekdays.indexOf(name.right(2).toUpper());
        if (index >= 0) {
            byDay.append(index + 1);
        }
    }
    std::sort(byDay.begin(), byDay.end());

    int seen = 0;
    // Checks one occurrence; false once the rule has ended or passed the day.
    const auto occurrence = [&](const QDate &start, bool *covers) {
        if ((until.isValid() && start > until) || (count > 0 && seen >= count) || start > day) {
            return false;
        }
        ++seen;
        if (!excluded.contains(start) && start <= day && day <= start.addDays(span)) {
            *covers = true;
        }
        return true;
    };
    bool covers = false;
    // Enough steps for daily events over several years; the loop stops at
    // the day anyway.
    for (int step = 0; step < 5000 && !covers; ++step) {
        if (frequency == u"DAILY"_s) {
            if (!occurrence(first.addDays(qint64(step) * interval), &covers)) {
                break;
            }
        } else if (frequency == u"WEEKLY"_s) {
            const QDate weekStart = first.addDays(1 - first.dayOfWeek()).addDays(qint64(step) * 7 * interval);
            bool going = true;
            for (int weekday : byDay.isEmpty() ? QList<int>{first.dayOfWeek()} : byDay) {
                const QDate start = weekStart.addDays(weekday - 1);
                if (start < first) {
                    continue;
                }
                if (!occurrence(start, &covers)) {
                    going = false;
                    break;
                }
            }
            if (!going) {
                break;
            }
        } else if (frequency == u"MONTHLY"_s) {
            const QDate month = first.addMonths(step * interval);
            if (month.day() != first.day()) {
                continue; // The 31st does not exist in that month.
            }
            if (!occurrence(month, &covers)) {
                break;
            }
        } else if (frequency == u"YEARLY"_s) {
            const QDate year = first.addYears(step * interval);
            if (year.day() != first.day()) {
                continue; // 29 February in a common year.
            }
            if (!occurrence(year, &covers)) {
                break;
            }
        } else {
            break;
        }
    }
    return covers;
}
}

QList<CalendarEvents::Event> CalendarEvents::parse(const QString &text, const QDate &day)
{
    QList<Event> events;
    bool inEvent = false;
    Event event{};
    QDateTime end;
    QString rule;
    QSet<QDate> excluded;
    for (const QString &line : unfold(text)) {
        if (line == u"BEGIN:VEVENT"_s) {
            inEvent = true;
            event = Event{};
            end = QDateTime();
            rule.clear();
            excluded.clear();
        } else if (line == u"END:VEVENT"_s && inEvent) {
            inEvent = false;
            if (!event.start.isValid()) {
                continue;
            }
            const QDate first = event.start.date();
            // An all-day event's end date is the day after its last day.
            const QDate last = end.isValid() ? (event.allDay ? end.date().addDays(-1) : end.date()) : first;
            const int span = int(std::max<qint64>(0, first.daysTo(last)));
            const bool on = rule.isEmpty() ? (first <= day && day <= first.addDays(span)) : repeatsOn(rule, first, span, excluded, day);
            if (on) {
                events.append(event);
            }
        } else if (inEvent && line.startsWith(u"DTSTART"_s)) {
            event.start = parseTime(line, &event.allDay);
        } else if (inEvent && line.startsWith(u"DTEND"_s)) {
            bool allDay = false;
            end = parseTime(line, &allDay);
        } else if (inEvent && line.startsWith(u"RRULE"_s)) {
            rule = line.mid(line.indexOf(u':') + 1).trimmed();
        } else if (inEvent && line.startsWith(u"EXDATE"_s)) {
            for (const QString &value : line.mid(line.indexOf(u':') + 1).split(u',')) {
                bool allDay = false;
                excluded.insert(parseTime(u"EXDATE:"_s + value.trimmed(), &allDay).date());
            }
        } else if (inEvent && line.startsWith(u"SUMMARY"_s)) {
            event.title = unescape(line.mid(line.indexOf(u':') + 1).trimmed());
        }
    }
    std::sort(events.begin(), events.end(), [](const Event &a, const Event &b) {
        return a.allDay != b.allDay ? a.allDay : a.start.time() < b.start.time();
    });
    return events;
}

QVariantMap CalendarEvents::nextAfter(const QString &directory, const QDateTime &now)
{
    QStringList texts;
    const auto files = QDir(directory).entryInfoList({u"*.ics"_s}, QDir::Files);
    for (const QFileInfo &info : files) {
        QFile file(info.absoluteFilePath());
        if (file.open(QIODevice::ReadOnly)) {
            texts.append(QString::fromUtf8(file.readAll()));
        }
    }
    const QDateTime earliest = now.addSecs(-5 * 60);
    for (QDate day = earliest.date(); !texts.isEmpty() && day <= now.date().addDays(7); day = day.addDays(1)) {
        QDateTime best;
        QString title;
        for (const QString &text : std::as_const(texts)) {
            const auto events = parse(text, day);
            for (const Event &event : events) {
                const QDateTime start(day, event.start.time());
                if (!event.allDay && start > earliest && (!best.isValid() || start < best)) {
                    best = start;
                    title = event.title;
                }
            }
        }
        if (best.isValid()) {
            return {{u"title"_s, title}, {u"startMs"_s, best.toMSecsSinceEpoch()}};
        }
    }
    return {};
}

QVariantList CalendarEvents::eventsBetween(const QDate &from, const QDate &to) const
{
    QVariantList list;
    if (!from.isValid() || !to.isValid() || to < from) {
        return list;
    }
    const QDir directory(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/calendar"_s);
    QStringList texts;
    const auto files = directory.entryInfoList({u"*.ics"_s}, QDir::Files);
    for (const QFileInfo &info : files) {
        QFile file(info.absoluteFilePath());
        if (file.open(QIODevice::ReadOnly)) {
            texts.append(QString::fromUtf8(file.readAll()));
        }
    }
    for (QDate day = from; day <= to; day = day.addDays(1)) {
        QList<Event> events;
        for (const QString &text : std::as_const(texts)) {
            events.append(parse(text, day));
        }
        std::sort(events.begin(), events.end(), [](const Event &a, const Event &b) {
            return a.allDay != b.allDay ? a.allDay : a.start.time() < b.start.time();
        });
        for (const Event &event : std::as_const(events)) {
            list.append(QVariantMap{
                {u"title"_s, event.title},
                {u"time"_s, event.allDay ? QString() : QLocale().toString(event.start.time(), QLocale::ShortFormat)},
                {u"allDay"_s, event.allDay},
                {u"day"_s, day.toString(Qt::ISODate)},
            });
        }
    }
    return list;
}

QVariantList CalendarEvents::eventsOn(const QDate &day) const
{
    QList<Event> events;
    const QDir directory(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/@DISTRO_ID@/calendar"_s);
    const auto files = directory.entryInfoList({u"*.ics"_s}, QDir::Files);
    for (const QFileInfo &info : files) {
        QFile file(info.absoluteFilePath());
        if (file.open(QIODevice::ReadOnly)) {
            events.append(parse(QString::fromUtf8(file.readAll()), day));
        }
    }
    std::sort(events.begin(), events.end(), [](const Event &a, const Event &b) {
        return a.allDay != b.allDay ? a.allDay : a.start.time() < b.start.time();
    });
    QVariantList list;
    for (const Event &event : std::as_const(events)) {
        list.append(QVariantMap{
            {u"title"_s, event.title},
            {u"time"_s, event.allDay ? QString() : QLocale().toString(event.start.time(), QLocale::ShortFormat)},
            {u"allDay"_s, event.allDay},
        });
    }
    return list;
}
