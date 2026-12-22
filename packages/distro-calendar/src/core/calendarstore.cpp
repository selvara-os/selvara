// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#include "calendarstore.h"

#include <KCalendarCore/Alarm>
#include <KCalendarCore/Duration>
#include <KCalendarCore/Event>
#include <KCalendarCore/ICalFormat>
#include <KCalendarCore/MemoryCalendar>
#include <KCalendarCore/OccurrenceIterator>
#include <KCalendarCore/RecurrenceRule>
#include <KLocalizedString>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QUuid>
#include <algorithm>

using namespace Qt::StringLiterals;

namespace SelvaraCalendar {

CalendarStore::CalendarStore(QObject *parent)
    : CalendarStore(std::make_shared<LocalIcsArchive>(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/selvara/calendar"_s), parent)
{
}

CalendarStore::CalendarStore(std::shared_ptr<CalendarArchive> archive, QObject *parent)
    : QObject(parent)
    , m_archive(archive ? std::move(archive) : std::make_shared<LocalIcsArchive>(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/selvara/calendar"_s))
    , m_folder(m_archive->dataDirectory())
    , m_metadataPath(m_folder + u"/calendars.json"_s)
{
    QDir().mkpath(m_folder);
    m_refreshTimer.setSingleShot(true);
    m_refreshTimer.setInterval(120);
    connect(&m_refreshTimer, &QTimer::timeout, this, [this] {
        refresh();
        Q_EMIT changed();
    });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &CalendarStore::scheduleRefresh);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &CalendarStore::scheduleRefresh);
    refresh();
}

QString CalendarStore::folder() const
{
    return m_folder;
}

QVariantList CalendarStore::calendars() const
{
    QVariantList result;
    for (const auto &calendar : m_entries) {
        result.append(QVariantMap{{u"id"_s, calendar.id}, {u"name"_s, calendar.name}, {u"color"_s, calendar.color}});
    }
    return result;
}

QString CalendarStore::selectedCalendar() const
{
    return m_selectedCalendar;
}

void CalendarStore::setSelectedCalendar(const QString &calendarId)
{
    if (entry(calendarId) && m_selectedCalendar != calendarId) {
        m_selectedCalendar = calendarId;
        Q_EMIT changed();
    }
}

KCalendarCore::Calendar::Ptr CalendarStore::parseCalendar(const QByteArray &contents, const QTimeZone &timeZone)
{
    auto calendar = KCalendarCore::Calendar::Ptr(new KCalendarCore::MemoryCalendar(timeZone));
    KCalendarCore::ICalFormat format;
    if (!format.fromRawString(calendar, contents)) {
        return {};
    }
    return calendar;
}

QByteArray CalendarStore::serializeCalendar(const KCalendarCore::Calendar::Ptr &calendar)
{
    if (!calendar) {
        return {};
    }
    KCalendarCore::ICalFormat format;
    return format.toString(calendar).toUtf8();
}

QVariantList CalendarStore::occurrences(const KCalendarCore::Calendar::Ptr &calendar,
                                        const QDate &from,
                                        const QDate &to,
                                        const QTimeZone &timeZone,
                                        const QString &calendarId,
                                        const QString &color)
{
    QVariantList result;
    if (!calendar || !from.isValid() || !to.isValid() || to < from || !timeZone.isValid()) {
        return result;
    }
    const QDateTime rangeStart(from, QTime(0, 0), timeZone);
    const QDateTime rangeEnd(to.addDays(1), QTime(0, 0), timeZone);
    KCalendarCore::OccurrenceIterator iterator(*calendar, rangeStart, rangeEnd);
    while (iterator.hasNext()) {
        iterator.next();
        const auto incidence = iterator.incidence();
        const auto event = qSharedPointerDynamicCast<KCalendarCore::Event>(incidence);
        if (!event) {
            continue;
        }
        const QDateTime start = iterator.occurrenceStartDate();
        const QDateTime end = iterator.occurrenceEndDate();
        result.append(QVariantMap{
            {u"uid"_s, event->uid()},
            {u"title"_s, event->summary()},
            {u"description"_s, event->description()},
            {u"location"_s, event->location()},
            {u"calendarId"_s, calendarId},
            {u"calendarColor"_s, color},
            {u"startMs"_s, start.toMSecsSinceEpoch()},
            {u"endMs"_s, end.isValid() ? end.toMSecsSinceEpoch() : start.addSecs(3600).toMSecsSinceEpoch()},
            {u"startDate"_s, start.date()},
            {u"dateKey"_s, start.date().toString(Qt::ISODate)},
            {u"endDateKey"_s, end.date().toString(Qt::ISODate)},
            {u"startTime"_s, start.time().toString(u"HH:mm"_s)},
            {u"endTime"_s, end.time().toString(u"HH:mm"_s)},
            {u"allDay"_s, event->allDay()},
            {u"timeZoneId"_s, event->dtStart().timeZone().id()},
            {u"recurring"_s, event->recurrence() && event->recurrence()->recurs()},
        });
    }
    std::sort(result.begin(), result.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value(u"startMs"_s).toLongLong() < right.toMap().value(u"startMs"_s).toLongLong();
    });
    return result;
}

QDateTime CalendarStore::nextReminder(const KCalendarCore::Calendar::Ptr &calendar,
                                      const QDateTime &after,
                                      const QDateTime &before)
{
    if (!calendar || !after.isValid() || !before.isValid() || before <= after) {
        return {};
    }
    KCalendarCore::OccurrenceIterator iterator(*calendar, after.addDays(-2), before.addDays(2));
    QDateTime next;
    while (iterator.hasNext()) {
        iterator.next();
        const auto incidence = iterator.incidence();
        const auto event = qSharedPointerDynamicCast<KCalendarCore::Event>(incidence);
        if (!event) {
            continue;
        }
        for (const auto &alarm : event->alarms()) {
            if (!alarm->enabled() || !alarm->hasStartOffset()) {
                continue;
            }
            const QDateTime trigger = iterator.occurrenceStartDate().addSecs(alarm->startOffset().asSeconds());
            if (trigger > after && trigger <= before && (!next.isValid() || trigger < next)) {
                next = trigger;
            }
        }
    }
    return next;
}

QVariantList CalendarStore::remindersBetween(const KCalendarCore::Calendar::Ptr &calendar,
                                             const QDateTime &after,
                                             const QDateTime &before,
                                             const QString &calendarId)
{
    QVariantList result;
    if (!calendar || !after.isValid() || !before.isValid() || before <= after) {
        return result;
    }
    KCalendarCore::OccurrenceIterator iterator(*calendar, after.addDays(-2), before.addDays(2));
    while (iterator.hasNext()) {
        iterator.next();
        const auto incidence = iterator.incidence();
        const auto event = qSharedPointerDynamicCast<KCalendarCore::Event>(incidence);
        if (!event) {
            continue;
        }
        for (const auto &alarm : event->alarms()) {
            if (!alarm->enabled() || !alarm->hasStartOffset()) {
                continue;
            }
            const QDateTime trigger = iterator.occurrenceStartDate().addSecs(alarm->startOffset().asSeconds());
            if (trigger > after && trigger <= before) {
                result.append(QVariantMap{{u"uid"_s, event->uid()},
                                          {u"title"_s, event->summary()},
                                          {u"calendarId"_s, calendarId},
                                          {u"triggerMs"_s, trigger.toMSecsSinceEpoch()}});
            }
        }
    }
    return result;
}

QDateTime CalendarStore::nextReminder() const
{
    const QDateTime now = QDateTime::currentDateTime();
    const QDateTime horizon = now.addYears(2);
    QDateTime next;
    for (const auto &calendar : m_entries) {
        const QDateTime candidate = nextReminder(readCalendar(calendar), now, horizon);
        if (candidate.isValid() && (!next.isValid() || candidate < next)) {
            next = candidate;
        }
    }
    return next;
}

QVariantList CalendarStore::dueReminders(const QDateTime &after, const QDateTime &before) const
{
    QVariantList result;
    for (const auto &calendar : m_entries) {
        result.append(remindersBetween(readCalendar(calendar), after, before, calendar.id));
    }
    return result;
}

QVariantList CalendarStore::eventsBetween(const QDate &from, const QDate &to, const QString &timeZoneId) const
{
    const QTimeZone zone = timeZoneId.isEmpty() ? QTimeZone::systemTimeZone() : QTimeZone(timeZoneId.toUtf8());
    QVariantList result;
    for (const auto &calendar : m_entries) {
        auto list = occurrences(readCalendar(calendar), from, to, zone, calendar.id, calendar.color);
        for (const auto &item : std::as_const(list)) {
            result.append(item);
        }
    }
    std::sort(result.begin(), result.end(), [](const QVariant &left, const QVariant &right) {
        const auto a = left.toMap();
        const auto b = right.toMap();
        return a.value(u"startMs"_s).toLongLong() < b.value(u"startMs"_s).toLongLong();
    });
    return result;
}

QVariantMap CalendarStore::eventInfo(const QString &uid) const
{
    for (const auto &calendar : m_entries) {
        const auto content = readCalendar(calendar);
        if (!content) {
            continue;
        }
        for (const auto &incidence : content->incidences()) {
            const auto event = qSharedPointerDynamicCast<KCalendarCore::Event>(incidence);
            if (!event || event->uid() != uid) {
                continue;
            }
            QString repeat = u"none"_s;
            int interval = 1;
            int repeatCount = 0;
            QString repeatUntil;
            const auto recurrence = event->recurrence();
            if (recurrence && recurrence->recurs()) {
                interval = recurrence->frequency();
                repeatCount = recurrence->duration();
                repeatUntil = recurrence->endDate().toString(Qt::ISODate);
                switch (recurrence->recurrenceType()) {
                case KCalendarCore::RecurrenceRule::rDaily:
                    repeat = u"daily"_s;
                    break;
                case KCalendarCore::RecurrenceRule::rWeekly:
                    repeat = u"weekly"_s;
                    break;
                case KCalendarCore::RecurrenceRule::rMonthly:
                    repeat = u"monthly"_s;
                    break;
                case KCalendarCore::RecurrenceRule::rYearly:
                    repeat = u"yearly"_s;
                    break;
                default:
                    break;
                }
            }
            return {{u"uid"_s, event->uid()},
                    {u"calendarId"_s, calendar.id},
                    {u"title"_s, event->summary()},
                    {u"description"_s, event->description()},
                    {u"location"_s, event->location()},
                    {u"startMs"_s, event->dtStart().toMSecsSinceEpoch()},
                    {u"endMs"_s, event->dtEnd().toMSecsSinceEpoch()},
                    {u"allDay"_s, event->allDay()},
                    {u"timeZoneId"_s, event->dtStart().timeZone().id()},
                    {u"recurring"_s, recurrence && recurrence->recurs()},
                    {u"repeat"_s, repeat},
                    {u"interval"_s, interval},
                    {u"repeatCount"_s, repeatCount},
                    {u"repeatUntil"_s, repeatUntil},
                    {u"reminderMinutes"_s, event->alarms().isEmpty() ? -1 : -event->alarms().first()->startOffset().asSeconds() / 60}};
        }
    }
    return {};
}

QString CalendarStore::createCalendar(const QString &name, const QString &color)
{
    const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    CalendarEntry calendar{id, name.trimmed().isEmpty() ? i18n("New calendar") : name.trimmed(), color, m_folder + u"/"_s + id + u".ics"_s};
    auto data = KCalendarCore::Calendar::Ptr(new KCalendarCore::MemoryCalendar(QTimeZone::systemTimeZone()));
    if (!writeCalendar(calendar, data)) {
        return {};
    }
    m_entries.append(calendar);
    m_selectedCalendar = id;
    saveMetadata();
    updateWatches();
    Q_EMIT changed();
    return id;
}

bool CalendarStore::saveEvent(const QVariantMap &values)
{
    QString calendarId = values.value(u"calendarId"_s, m_selectedCalendar).toString();
    auto *calendarEntry = entry(calendarId);
    if (!calendarEntry) {
        return false;
    }
    const QByteArray zoneId = values.value(u"timeZoneId"_s, QTimeZone::systemTimeZoneId()).toByteArray();
    const QTimeZone zone(zoneId);
    if (!zone.isValid()) {
        return false;
    }
    auto calendar = readCalendar(*calendarEntry);
    if (!calendar) {
        return false;
    }
    const QString uid = values.value(u"uid"_s).toString();
    KCalendarCore::Event::Ptr event;
    if (!uid.isEmpty()) {
        event = qSharedPointerDynamicCast<KCalendarCore::Event>(calendar->event(uid));
    }
    if (!event) {
        event = KCalendarCore::Event::Ptr(new KCalendarCore::Event);
        event->setUid(QUuid::createUuid().toString(QUuid::WithoutBraces));
        calendar->addEvent(event);
    }
    const bool allDay = values.value(u"allDay"_s).toBool();
    const QDateTime start = QDateTime::fromMSecsSinceEpoch(values.value(u"startMs"_s).toLongLong(), QTimeZone::UTC).toTimeZone(zone);
    const QDateTime end = QDateTime::fromMSecsSinceEpoch(values.value(u"endMs"_s).toLongLong(), QTimeZone::UTC).toTimeZone(zone);
    if (!start.isValid() || !end.isValid() || end <= start) {
        return false;
    }
    event->setAllDay(allDay);
    event->setDtStart(allDay ? QDateTime(start.date(), QTime(0, 0), zone) : start);
    event->setDtEnd(allDay ? QDateTime(end.date(), QTime(0, 0), zone) : end);
    event->setSummary(values.value(u"title"_s).toString().trimmed());
    event->setDescription(values.value(u"description"_s).toString());
    event->setLocation(values.value(u"location"_s).toString());

    const QString repeat = values.value(u"repeat"_s, u"none"_s).toString();
    if (values.contains(u"repeat"_s)) {
        event->recurrence()->clear();
        const int interval = qBound(1, values.value(u"interval"_s, 1).toInt(), 366);
        if (repeat == u"daily"_s) {
            event->recurrence()->setDaily(interval);
        } else if (repeat == u"weekly"_s) {
            event->recurrence()->setWeekly(interval);
        } else if (repeat == u"monthly"_s) {
            event->recurrence()->setMonthly(interval);
        } else if (repeat == u"yearly"_s) {
            event->recurrence()->setYearly(interval);
        }
        const int count = values.value(u"repeatCount"_s).toInt();
        if (count > 0) {
            event->recurrence()->setDuration(qBound(1, count, 100000));
        } else if (values.contains(u"repeatUntil"_s)) {
            const QDate until = QDate::fromString(values.value(u"repeatUntil"_s).toString(), Qt::ISODate);
            if (until.isValid()) {
                event->recurrence()->setEndDate(until);
            }
        }
    }

    const int reminderMinutes = values.value(u"reminderMinutes"_s).toInt();
    if (values.contains(u"reminderMinutes"_s)) {
        const auto alarms = event->alarms();
        for (const auto &alarm : alarms) {
            event->removeAlarm(alarm);
        }
        if (reminderMinutes >= 0) {
            auto alarm = event->newAlarm();
            alarm->setEnabled(true);
            alarm->setStartOffset(KCalendarCore::Duration(-reminderMinutes * 60, KCalendarCore::Duration::Seconds));
            alarm->setDisplayAlarm(event->summary());
        }
    }
    if (event->summary().isEmpty()) {
        event->setSummary(i18n("New event"));
    }
    if (!writeCalendar(*calendarEntry, calendar)) {
        return false;
    }
    scheduleRefresh();
    return true;
}

bool CalendarStore::moveEvent(const QString &uid, qint64 startMs, qint64 endMs)
{
    auto values = eventInfo(uid);
    if (values.isEmpty()) {
        return false;
    }
    values.insert(u"startMs"_s, startMs);
    values.insert(u"endMs"_s, endMs);
    return saveEvent(values);
}

bool CalendarStore::removeEvent(const QString &uid)
{
    for (auto &calendarEntry : m_entries) {
        auto calendar = readCalendar(calendarEntry);
        if (!calendar) {
            continue;
        }
        const auto event = calendar->event(uid);
        if (event && calendar->deleteEvent(event)) {
            if (!writeCalendar(calendarEntry, calendar)) {
                return false;
            }
            scheduleRefresh();
            return true;
        }
    }
    return false;
}

bool CalendarStore::importFile(const QUrl &url)
{
    if (!url.isLocalFile()) {
        return false;
    }
    // Only a regular file of a sane size: never a device, a pipe or a huge file.
    const QFileInfo info(url.toLocalFile());
    constexpr qint64 MaxImportBytes = 16 * 1024 * 1024;
    if (!info.isFile() || info.size() > MaxImportBytes) {
        return false;
    }
    QFile file(info.absoluteFilePath());
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    const auto imported = parseCalendar(file.read(MaxImportBytes), QTimeZone::systemTimeZone());
    if (!imported || imported->incidences().isEmpty()) {
        return false;
    }
    auto *target = entry(m_selectedCalendar);
    if (!target) {
        return false;
    }
    auto calendar = readCalendar(*target);
    if (!calendar) {
        return false;
    }
    QSet<QString> existing;
    for (const auto &incidence : calendar->incidences()) {
        existing.insert(incidence->uid());
    }
    for (const auto &incidence : imported->incidences()) {
        if (!existing.contains(incidence->uid())) {
            calendar->addIncidence(KCalendarCore::Incidence::Ptr(incidence->clone()));
        }
    }
    const bool saved = writeCalendar(*target, calendar);
    if (saved) {
        scheduleRefresh();
    }
    return saved;
}

bool CalendarStore::exportCalendar(const QString &calendarId, const QUrl &url) const
{
    const auto *calendar = entry(calendarId);
    if (!calendar || !url.isLocalFile()) {
        return false;
    }
    QSaveFile file(url.toLocalFile());
    if (!file.open(QIODevice::WriteOnly)) {
        return false;
    }
    const auto contents = serializeCalendar(readCalendar(*calendar));
    return !contents.isEmpty() && file.write(contents) == contents.size() && file.commit();
}

bool CalendarStore::openCalendarFile(const QUrl &url)
{
    if (!url.isLocalFile()) {
        return false;
    }
    // A file opened from elsewhere is imported, whatever its name: only the
    // calendar's own file selects that calendar.
    const QString opened = QFileInfo(url.toLocalFile()).canonicalFilePath();
    for (const auto &calendar : m_entries) {
        if (!opened.isEmpty() && QFileInfo(calendar.path).canonicalFilePath() == opened) {
            setSelectedCalendar(calendar.id);
            Q_EMIT calendarFileOpened(calendar.id);
            return true;
        }
    }
    const bool imported = importFile(url);
    if (imported) {
        Q_EMIT calendarFileOpened(m_selectedCalendar);
    }
    return imported;
}

void CalendarStore::refresh()
{
    const QJsonObject metadata = [&] {
        QFile file(m_metadataPath);
        if (!file.open(QIODevice::ReadOnly)) {
            return QJsonObject{};
        }
        return QJsonDocument::fromJson(file.readAll()).object();
    }();
    QHash<QString, QJsonObject> saved;
    for (const auto &item : metadata.value(u"calendars"_s).toArray()) {
        const auto object = item.toObject();
        saved.insert(object.value(u"id"_s).toString(), object);
    }
    QList<CalendarEntry> entries;
    const auto files = m_archive->calendarFiles();
    for (const auto &path : files) {
        const QFileInfo file(path);
        const QString id = file.completeBaseName();
        const auto object = saved.value(id);
        entries.append(CalendarEntry{id,
                                     object.value(u"name"_s).toString(id == u"personal"_s ? i18n("Personal") : file.baseName()),
                                     object.value(u"color"_s).toString(u"#29b38a"_s),
                                     file.absoluteFilePath()});
    }
    if (entries.isEmpty()) {
        CalendarEntry personal{u"personal"_s, i18n("Personal"), u"#29b38a"_s, m_folder + u"/personal.ics"_s};
        auto calendar = KCalendarCore::Calendar::Ptr(new KCalendarCore::MemoryCalendar(QTimeZone::systemTimeZone()));
        writeCalendar(personal, calendar);
        entries.append(personal);
        m_entries = entries;
        saveMetadata();
    } else {
        m_entries = entries;
    }
    if (!entry(m_selectedCalendar)) {
        m_selectedCalendar = m_entries.first().id;
    }
    updateWatches();
}

void CalendarStore::saveMetadata() const
{
    QJsonArray calendars;
    for (const auto &calendar : m_entries) {
        calendars.append(QJsonObject{{u"id"_s, calendar.id}, {u"name"_s, calendar.name}, {u"color"_s, calendar.color}});
    }
    QSaveFile file(m_metadataPath);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject{{u"calendars"_s, calendars}}).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

CalendarStore::CalendarEntry *CalendarStore::entry(const QString &calendarId)
{
    const auto it = std::find_if(m_entries.begin(), m_entries.end(), [&](const CalendarEntry &calendar) { return calendar.id == calendarId; });
    return it == m_entries.end() ? nullptr : &*it;
}

const CalendarStore::CalendarEntry *CalendarStore::entry(const QString &calendarId) const
{
    const auto it = std::find_if(m_entries.cbegin(), m_entries.cend(), [&](const CalendarEntry &calendar) { return calendar.id == calendarId; });
    return it == m_entries.cend() ? nullptr : &*it;
}

KCalendarCore::Calendar::Ptr CalendarStore::readCalendar(const CalendarEntry &calendar) const
{
    return parseCalendar(m_archive->readCalendar(calendar.path), QTimeZone::systemTimeZone());
}

bool CalendarStore::writeCalendar(const CalendarEntry &calendar, const KCalendarCore::Calendar::Ptr &data) const
{
    const auto contents = serializeCalendar(data);
    return !contents.isEmpty() && m_archive->writeCalendar(calendar.path, contents);
}

void CalendarStore::updateWatches()
{
    const QStringList previous = m_watcher.files();
    if (!previous.isEmpty()) {
        m_watcher.removePaths(previous);
    }
    const QStringList directories = m_watcher.directories();
    if (!directories.contains(m_folder)) {
        if (!directories.isEmpty()) {
            m_watcher.removePaths(directories);
        }
        m_watcher.addPath(m_folder);
    }
    QStringList files;
    for (const auto &calendar : m_entries) {
        files.append(calendar.path);
    }
    if (!files.isEmpty()) {
        m_watcher.addPaths(files);
    }
}

void CalendarStore::scheduleRefresh()
{
    m_refreshTimer.start();
}

}
