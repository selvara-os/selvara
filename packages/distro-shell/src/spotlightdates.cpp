/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightdates.h"

#include <KLocalizedString>

#include <QHash>
#include <QRegularExpression>
#include <QTimeZone>

using namespace Qt::StringLiterals;

namespace
{
QRegularExpression pattern(const QString &expression)
{
    return QRegularExpression(u"^(?:%1)$"_s.arg(expression), QRegularExpression::UseUnicodePropertiesOption);
}

int monthNumber(const QString &word)
{
    static const QStringList months[] = {
        u"january february march april may june july august september october november december"_s.split(u' '),
        u"gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre"_s.split(u' '),
    };
    if (word.size() < 3) {
        return 0;
    }
    for (const QStringList &list : months) {
        for (int i = 0; i < 12; ++i) {
            if (list.at(i) == word || (word.size() <= 4 && list.at(i).startsWith(word))) {
                return i + 1;
            }
        }
    }
    return 0;
}

// Which way a date without a year points.
enum Direction { Nearest, Future, Past };

QDate withYear(int day, int month, const QString &year, QDate today, Direction direction)
{
    if (!year.isEmpty()) {
        const int value = year.toInt();
        return QDate(year.size() == 2 ? 2000 + value : value, month, day);
    }
    // The next or the last one: 29 February may be years away.
    for (int offset = 0; offset <= 8; ++offset) {
        const QDate date(today.year() + (direction == Past ? -offset : offset), month, day);
        if (date.isValid() && (direction == Nearest || (direction == Future ? date >= today : date <= today))) {
            return date;
        }
    }
    return {};
}

QDate parseDate(QString text, const QLocale &locale, QDate today, Direction direction)
{
    text = text.trimmed();
    static const QRegularExpression article(u"^(?:il |the |al |a |l')"_s);
    text.remove(article);
    if (text == u"today"_s || text == u"oggi"_s) return today;
    if (text == u"tomorrow"_s || text == u"domani"_s) return today.addDays(1);
    if (text == u"yesterday"_s || text == u"ieri"_s) return today.addDays(-1);
    if (text == u"christmas"_s || text == u"xmas"_s || text == u"natale"_s) return withYear(25, 12, {}, today, direction);
    if (text == u"new year"_s || text == u"new year's day"_s || text == u"capodanno"_s) return withYear(1, 1, {}, today, direction);
    if (text == u"ferragosto"_s) return withYear(15, 8, {}, today, direction);
    if (text == u"halloween"_s) return withYear(31, 10, {}, today, direction);

    static const QRegularExpression iso = pattern(u"(\\d{4})-(\\d{1,2})-(\\d{1,2})"_s);
    if (const auto m = iso.match(text); m.hasMatch()) {
        return QDate(m.captured(1).toInt(), m.captured(2).toInt(), m.captured(3).toInt());
    }
    static const QRegularExpression figures = pattern(u"(\\d{1,2})[/.](\\d{1,2})(?:[/.](\\d{4}|\\d{2}))?"_s);
    if (const auto m = figures.match(text); m.hasMatch()) {
        const bool monthFirst = locale.dateFormat(QLocale::ShortFormat).startsWith(u'M');
        return withYear(m.captured(monthFirst ? 2 : 1).toInt(), m.captured(monthFirst ? 1 : 2).toInt(), m.captured(3), today, direction);
    }
    static const QRegularExpression dayFirst = pattern(u"(\\d{1,2})(?:st|nd|rd|th|°|º)? (?:of |di )?(\\p{L}+)\\.?(?:,? (\\d{4}))?"_s);
    if (const auto m = dayFirst.match(text); m.hasMatch() && monthNumber(m.captured(2))) {
        return withYear(m.captured(1).toInt(), monthNumber(m.captured(2)), m.captured(3), today, direction);
    }
    static const QRegularExpression monthFirst = pattern(u"(\\p{L}+)\\.? (\\d{1,2})(?:st|nd|rd|th)?(?:,? (\\d{4}))?"_s);
    if (const auto m = monthFirst.match(text); m.hasMatch() && monthNumber(m.captured(1))) {
        return withYear(m.captured(2).toInt(), monthNumber(m.captured(1)), m.captured(3), today, direction);
    }
    return {};
}

// 0 days, 1 weeks, 2 months, 3 years.
const QString periodWords = u"(days?|giorni|giorno|weeks?|settimane|settimana|months?|mesi|mese|years?|anni|anno)"_s;

int period(const QString &word)
{
    if (word.startsWith(u'd') || word.startsWith(u'g')) return 0;
    if (word.startsWith(u'w') || word.startsWith(u's')) return 1;
    return word.startsWith(u'm') ? 2 : 3;
}

QDate moved(QDate date, int amount, int unit)
{
    switch (unit) {
    case 0: return date.addDays(amount);
    case 1: return date.addDays(7LL * amount);
    case 2: return date.addMonths(amount);
    default: return date.addYears(amount);
    }
}

QString days(qint64 count)
{
    return i18ncp("@info a number of days", "%1 day", "%1 days", int(count));
}

SpotlightAnswer dateAnswer(QDate date, QDate today, const QLocale &locale)
{
    if (!date.isValid() || date.year() < 1 || date.year() > 9999) {
        return {};
    }
    SpotlightAnswer answer;
    answer.title = i18nc("@title kind of answer", "Date");
    answer.result = locale.toString(date, QLocale::LongFormat);
    answer.copy = answer.result;
    const qint64 away = today.daysTo(date);
    answer.detail = away == 0 ? i18nc("@info", "Today")
        : away > 0           ? i18nc("@info %1 is a number of days", "%1 from today", days(away))
                             : i18nc("@info %1 is a number of days", "%1 ago", days(-away));
    const QString brief = locale.toString(date, QLocale::ShortFormat);
    const QString iso = date.toString(Qt::ISODate);
    answer.alternatives = {{brief, brief}};
    if (iso != brief) {
        answer.alternatives.append({iso, iso});
    }
    const QString week = i18nc("@info the week of the year", "Week %1", date.weekNumber());
    answer.alternatives.append({week, QString::number(date.weekNumber())});
    return answer;
}

SpotlightAnswer spanAnswer(QDate from, QDate to, int unit, const QLocale &locale)
{
    if (!from.isValid() || !to.isValid()) {
        return {};
    }
    const qint64 count = std::abs(from.daysTo(to));
    SpotlightAnswer answer;
    answer.title = i18nc("@title kind of answer", "Time Between Dates");
    const QString weeks = count % 7 == 0
        ? i18ncp("@info", "%1 week", "%1 weeks", int(count / 7))
        : i18nc("@info %1 is a number of weeks, %2 of days", "%1, %2", i18ncp("@info", "%1 week", "%1 weeks", int(count / 7)), days(count % 7));
    answer.result = unit == 1 ? weeks : days(count);
    answer.copy = QString::number(unit == 1 ? count / 7 : count);
    answer.detail = u"%1 → %2"_s.arg(locale.toString(from, QLocale::LongFormat), locale.toString(to, QLocale::LongFormat));
    if (count >= 7) {
        const QString other = unit == 1 ? days(count) : weeks;
        answer.alternatives.append({other, other});
    }
    qint64 working = 0;
    // From the day after the first to the last, as the count of days.
    if (count <= 36600) {
        const QDate first = std::min(from, to);
        for (qint64 i = 1; i <= count; ++i) {
            working += first.addDays(i).dayOfWeek() <= 5;
        }
        const QString text = i18ncp("@info Monday to Friday", "%1 weekday", "%1 weekdays", int(working));
        answer.alternatives.append({text, QString::number(working)});
    }
    return answer;
}

SpotlightAnswer calendar(const QString &text, const QLocale &locale, QDate today)
{
    static const QRegularExpression until = pattern(
        u"(?:how many |quanti |quante )?"_s + periodWords
        + u"(?: mancano| left)? (?:until|till|to|before|fino al|fino alla|fino a|al|alla|all'|a|per arrivare a) ?(.+)"_s);
    static const QRegularExpression missing = pattern(u"quanto manca (?:al |alla |all'|a )(.+)"_s);
    static const QRegularExpression since = pattern(u"(?:how many |quanti |quante )?"_s + periodWords + u"(?: passati| passate)? (?:since|dal|dalla|da) (.+)"_s);
    static const QRegularExpression between = pattern(u"(?:how many |quanti |quante )?"_s + periodWords + u" (?:between|from|tra|fra|dal) (.+?) (?:and|to|e|al) (.+)"_s);
    if (const auto m = between.match(text); m.hasMatch() && period(m.captured(1)) < 2) {
        const QDate first = parseDate(m.captured(2), locale, today, Nearest);
        const QDate second = parseDate(m.captured(3), locale, first.isValid() ? first : today, Future);
        return spanAnswer(first, second, period(m.captured(1)), locale);
    }
    if (const auto m = until.match(text); m.hasMatch() && period(m.captured(1)) < 2) {
        return spanAnswer(today, parseDate(m.captured(2), locale, today, Future), period(m.captured(1)), locale);
    }
    if (const auto m = missing.match(text); m.hasMatch()) {
        return spanAnswer(today, parseDate(m.captured(1), locale, today, Future), 0, locale);
    }
    if (const auto m = since.match(text); m.hasMatch() && period(m.captured(1)) < 2) {
        return spanAnswer(parseDate(m.captured(2), locale, today, Past), today, period(m.captured(1)), locale);
    }
    static const QRegularExpression sum = pattern(u"(.+?) ?([+-]) ?(\\d{1,5}) ?"_s + periodWords);
    if (const auto m = sum.match(text); m.hasMatch()) {
        const int sign = m.captured(2) == u"-"_s ? -1 : 1;
        const QDate from = parseDate(m.captured(1), locale, today, Nearest);
        return from.isValid() ? dateAnswer(moved(from, sign * m.captured(3).toInt(), period(m.captured(4))), today, locale) : SpotlightAnswer();
    }
    static const QRegularExpression ahead = pattern(u"(?:in|tra|fra) (\\d{1,5}) "_s + periodWords);
    if (const auto m = ahead.match(text); m.hasMatch()) {
        return dateAnswer(moved(today, m.captured(1).toInt(), period(m.captured(2))), today, locale);
    }
    static const QRegularExpression relative = pattern(u"(\\d{1,5}) "_s + periodWords + u" (ago|fa|from now|from today|da oggi|after (.+)|before (.+)|dopo (.+)|prima di (.+))"_s);
    if (const auto m = relative.match(text); m.hasMatch()) {
        const QString how = m.captured(3);
        const bool back = how == u"ago"_s || how == u"fa"_s || how.startsWith(u"before"_s) || how.startsWith(u"prima"_s);
        QString other = m.captured(4) + m.captured(5) + m.captured(6) + m.captured(7);
        const QDate from = other.isEmpty() ? today : parseDate(other, locale, today, Nearest);
        return from.isValid() ? dateAnswer(moved(from, (back ? -1 : 1) * m.captured(1).toInt(), period(m.captured(2))), today, locale) : SpotlightAnswer();
    }
    return {};
}

struct Place {
    QByteArray zone;
    QString name;
};

// Cities of the time zone database by their names, with the Italian names
// and some large cities that have no zone of their own.
Place place(QString text)
{
    text = text.trimmed();
    static const QHash<QString, QByteArray> others = [] {
        QHash<QString, QByteArray> result;
        const std::pair<const char *, const char *> list[] = {
            {"londra", "Europe/London"}, {"parigi", "Europe/Paris"}, {"roma", "Europe/Rome"}, {"milano", "Europe/Rome"}, {"milan", "Europe/Rome"},
            {"napoli", "Europe/Rome"}, {"torino", "Europe/Rome"}, {"italia", "Europe/Rome"}, {"italy", "Europe/Rome"}, {"berlino", "Europe/Berlin"},
            {"monaco di baviera", "Europe/Berlin"}, {"munich", "Europe/Berlin"}, {"barcellona", "Europe/Madrid"}, {"barcelona", "Europe/Madrid"},
            {"lisbona", "Europe/Lisbon"}, {"atene", "Europe/Athens"}, {"mosca", "Europe/Moscow"}, {"varsavia", "Europe/Warsaw"}, {"praga", "Europe/Prague"},
            {"vienna", "Europe/Vienna"}, {"bruxelles", "Europe/Brussels"}, {"copenaghen", "Europe/Copenhagen"}, {"stoccolma", "Europe/Stockholm"},
            {"zurigo", "Europe/Zurich"}, {"ginevra", "Europe/Zurich"}, {"geneva", "Europe/Zurich"}, {"dublino", "Europe/Dublin"},
            {"bucarest", "Europe/Bucharest"}, {"belgrado", "Europe/Belgrade"}, {"pechino", "Asia/Shanghai"}, {"beijing", "Asia/Shanghai"},
            {"cina", "Asia/Shanghai"}, {"china", "Asia/Shanghai"}, {"giappone", "Asia/Tokyo"}, {"japan", "Asia/Tokyo"}, {"seul", "Asia/Seoul"},
            {"india", "Asia/Kolkata"}, {"mumbai", "Asia/Kolkata"}, {"delhi", "Asia/Kolkata"}, {"new delhi", "Asia/Kolkata"}, {"bangalore", "Asia/Kolkata"},
            {"il cairo", "Africa/Cairo"}, {"gerusalemme", "Asia/Jerusalem"}, {"hong kong", "Asia/Hong_Kong"}, {"nuova york", "America/New_York"},
            {"nyc", "America/New_York"}, {"washington", "America/New_York"}, {"boston", "America/New_York"}, {"miami", "America/New_York"},
            {"san francisco", "America/Los_Angeles"}, {"seattle", "America/Los_Angeles"}, {"la", "America/Los_Angeles"}, {"dallas", "America/Chicago"},
            {"houston", "America/Chicago"}, {"montreal", "America/Toronto"}, {"città del messico", "America/Mexico_City"},
            {"san paolo", "America/Sao_Paulo"}, {"rio de janeiro", "America/Sao_Paulo"}, {"utc", "UTC"}, {"gmt", "UTC"}, {"cet", "Europe/Paris"},
            {"est", "America/New_York"}, {"cst", "America/Chicago"}, {"pst", "America/Los_Angeles"}, {"jst", "Asia/Tokyo"},
        };
        for (const auto &[name, zone] : list) {
            result.insert(QString::fromUtf8(name), zone);
        }
        return result;
    }();
    static const QHash<QString, QByteArray> cities = [] {
        QHash<QString, QByteArray> result;
        const QList<QByteArray> ids = QTimeZone::availableTimeZoneIds();
        for (const QByteArray &id : ids) {
            const int slash = id.lastIndexOf('/');
            if (slash < 0 || id.startsWith("Etc/") || id.startsWith("SystemV/") || id.startsWith("posix/") || id.startsWith("right/")) {
                continue;
            }
            result.insert(QString::fromLatin1(id.mid(slash + 1)).replace(u'_', u' ').toLower(), id);
        }
        return result;
    }();
    QByteArray zone = others.value(text);
    if (zone.isEmpty()) {
        zone = cities.value(text);
    }
    if (zone.isEmpty() || !QTimeZone(zone).isValid()) {
        return {};
    }
    QString name;
    if (text.size() <= 3 && text != u"la"_s) {
        name = text.toUpper();
    } else {
        QStringList words = text.split(u' ');
        for (QString &word : words) {
            if (!word.isEmpty() && word != u"di"_s && word != u"de"_s && word != u"del"_s) {
                word[0] = word.at(0).toUpper();
            }
        }
        name = text == u"nyc"_s || text == u"la"_s ? text.toUpper() : words.join(u' ');
    }
    return {zone, name};
}

QString offsetText(const QDateTime &there, const QDateTime &here, const QLocale &locale)
{
    const int minutes = (there.offsetFromUtc() - here.offsetFromUtc()) / 60;
    if (minutes == 0) {
        return i18nc("@info time difference", "Same time as here");
    }
    const int size = std::abs(minutes);
    QString amount = size % 60 ? u"%1:%2"_s.arg(size / 60).arg(size % 60, 2, 10, QLatin1Char('0')) : locale.toString(size / 60);
    return minutes > 0 ? i18nc("@info %1 is a number of hours", "%1 h ahead of here", amount)
                       : i18nc("@info %1 is a number of hours", "%1 h behind here", amount);
}

SpotlightAnswer clockAnswer(const Place &there, const QDateTime &moment, const QDateTime &now, const QLocale &locale, const QString &read)
{
    const QDateTime local = moment.toTimeZone(QTimeZone(there.zone));
    const QDateTime here = moment.toTimeZone(now.timeZone());
    SpotlightAnswer answer;
    answer.title = i18nc("@title kind of answer; %1 is a city", "Time in %1", there.name);
    answer.result = locale.toString(local.time(), QLocale::ShortFormat);
    answer.copy = answer.result;
    const QString date = locale.toString(local.date(), QLocale::LongFormat);
    answer.detail = read.isEmpty() ? u"%1 · %2"_s.arg(date, offsetText(local, here, locale)) : u"%1 · %2"_s.arg(read, date);
    if (!read.isEmpty()) {
        const QString mine = i18nc("@info %1 is a time", "%1 here", locale.toString(here.time(), QLocale::ShortFormat));
        answer.alternatives.append({mine, locale.toString(here.time(), QLocale::ShortFormat)});
    }
    const QString zone = QString::fromLatin1(there.zone);
    answer.alternatives.append({local.timeZoneAbbreviation(), local.timeZoneAbbreviation()});
    answer.alternatives.append({zone, zone});
    return answer;
}

SpotlightAnswer clocks(const QString &text, const QLocale &locale, const QDateTime &now)
{
    static const QRegularExpression asked = pattern(
        u"(?:what time is it in|what's the time in|current time in|time in|che ora è a|che ore sono a|che ora è in|che ore sono in|orario a|ora a|ora in|ore a) (.+)"_s);
    static const QRegularExpression named = pattern(u"(.+) (?:time|local time)"_s);
    for (const QRegularExpression *expression : {&asked, &named}) {
        if (const auto m = expression->match(text); m.hasMatch()) {
            const Place there = place(m.captured(1));
            if (!there.zone.isEmpty()) {
                return clockAnswer(there, now, now, locale, {});
            }
        }
    }
    // A time of one place in another: "3pm london in tokyo", "15:00 in tokyo".
    static const QRegularExpression convert =
        pattern(u"(\\d{1,2})(?:[:.](\\d{2}))? ?(am|pm)?(?: (.+?))?(?: (?:in|to|a)) (.+)"_s);
    const auto m = convert.match(text);
    if (!m.hasMatch() || (m.captured(2).isEmpty() && m.captured(3).isEmpty())) {
        return {};
    }
    int hour = m.captured(1).toInt();
    if (!m.captured(3).isEmpty()) {
        if (hour < 1 || hour > 12) {
            return {};
        }
        hour = hour % 12 + (m.captured(3) == u"pm"_s ? 12 : 0);
    }
    const QTime time(hour, m.captured(2).toInt());
    const Place there = place(m.captured(5));
    QString source = m.captured(4);
    static const QRegularExpression preposition(u"^(?:in|a|from|da) "_s);
    source.remove(preposition);
    const Place from = source.isEmpty() ? Place{now.timeZone().id(), {}} : place(source);
    if (!time.isValid() || there.zone.isEmpty() || from.zone.isEmpty()) {
        return {};
    }
    const QTimeZone zone(from.zone);
    const QDateTime moment(now.toTimeZone(zone).date(), time, zone);
    const QString typed = locale.toString(time, QLocale::ShortFormat);
    const QString read = from.name.isEmpty() ? i18nc("@info %1 is a time", "%1 here", typed)
                                             : i18nc("@info %1 is a time, %2 a city", "%1 in %2", typed, from.name);
    return clockAnswer(there, moment, now, locale, read);
}
}

namespace SpotlightDates
{
SpotlightAnswer answer(const QString &query, const QLocale &locale, const QDateTime &now)
{
    QString text = query.simplified().toLower();
    text.replace(u'’', u'\'');
    while (text.endsWith(u'?') || text.endsWith(u' ')) {
        text.chop(1);
    }
    if (text.size() < 4 || text.size() > 100) {
        return {};
    }
    const SpotlightAnswer clock = clocks(text, locale, now);
    return clock.isValid() ? clock : calendar(text, locale, now.date());
}
}
