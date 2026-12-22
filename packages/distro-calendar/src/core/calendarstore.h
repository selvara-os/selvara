// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "calendararchive.h"
#include <KCalendarCore/Calendar>
#include <QObject>
#include <QFileSystemWatcher>
#include <QTimer>
#include <QVariantList>
#include <memory>

namespace SelvaraCalendar {

class CalendarStore final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString folder READ folder CONSTANT)
    Q_PROPERTY(QVariantList calendars READ calendars NOTIFY changed)
    Q_PROPERTY(QString selectedCalendar READ selectedCalendar WRITE setSelectedCalendar NOTIFY changed)

public:
    explicit CalendarStore(QObject *parent = nullptr);
    explicit CalendarStore(std::shared_ptr<CalendarArchive> archive, QObject *parent = nullptr);

    QString folder() const;
    QVariantList calendars() const;
    QString selectedCalendar() const;
    void setSelectedCalendar(const QString &calendarId);

    Q_INVOKABLE QVariantList eventsBetween(const QDate &from, const QDate &to, const QString &timeZoneId = {}) const;
    Q_INVOKABLE QVariantMap eventInfo(const QString &uid) const;
    Q_INVOKABLE QString createCalendar(const QString &name, const QString &color);
    Q_INVOKABLE bool saveEvent(const QVariantMap &values);
    Q_INVOKABLE bool moveEvent(const QString &uid, qint64 startMs, qint64 endMs);
    Q_INVOKABLE bool removeEvent(const QString &uid);
    Q_INVOKABLE bool importFile(const QUrl &url);
    Q_INVOKABLE bool exportCalendar(const QString &calendarId, const QUrl &url) const;
    Q_INVOKABLE bool openCalendarFile(const QUrl &url);
    Q_INVOKABLE QDateTime nextReminder() const;
    Q_INVOKABLE QVariantList dueReminders(const QDateTime &after, const QDateTime &before) const;

    static KCalendarCore::Calendar::Ptr parseCalendar(const QByteArray &contents, const QTimeZone &timeZone);
    static QByteArray serializeCalendar(const KCalendarCore::Calendar::Ptr &calendar);
    static QVariantList occurrences(const KCalendarCore::Calendar::Ptr &calendar,
                                    const QDate &from,
                                    const QDate &to,
                                    const QTimeZone &timeZone,
                                    const QString &calendarId,
                                    const QString &color);
    static QDateTime nextReminder(const KCalendarCore::Calendar::Ptr &calendar,
                                  const QDateTime &after,
                                  const QDateTime &before);
    static QVariantList remindersBetween(const KCalendarCore::Calendar::Ptr &calendar,
                                         const QDateTime &after,
                                         const QDateTime &before,
                                         const QString &calendarId);

Q_SIGNALS:
    void changed();
    void calendarFileOpened(const QString &calendarId);

private:
    struct CalendarEntry {
        QString id;
        QString name;
        QString color;
        QString path;
    };

    std::shared_ptr<CalendarArchive> m_archive;
    QString m_folder;
    QString m_metadataPath;
    QString m_selectedCalendar;
    QList<CalendarEntry> m_entries;
    QFileSystemWatcher m_watcher;
    QTimer m_refreshTimer;

    void refresh();
    void saveMetadata() const;
    CalendarEntry *entry(const QString &calendarId);
    const CalendarEntry *entry(const QString &calendarId) const;
    KCalendarCore::Calendar::Ptr readCalendar(const CalendarEntry &entry) const;
    bool writeCalendar(const CalendarEntry &entry, const KCalendarCore::Calendar::Ptr &calendar) const;
    void updateWatches();
    void scheduleRefresh();
};

}
