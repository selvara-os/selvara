// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

namespace SelvaraCalendar {

class CalendarArchive
{
public:
    virtual ~CalendarArchive() = default;
    virtual QString dataDirectory() const = 0;
    virtual QStringList calendarFiles() const = 0;
    virtual QByteArray readCalendar(const QString &path) const = 0;
    virtual bool writeCalendar(const QString &path, const QByteArray &contents) const = 0;
};

class LocalIcsArchive final : public CalendarArchive
{
public:
    explicit LocalIcsArchive(QString directory);

    QString dataDirectory() const override;
    QStringList calendarFiles() const override;
    QByteArray readCalendar(const QString &path) const override;
    bool writeCalendar(const QString &path, const QByteArray &contents) const override;

private:
    QString m_directory;
};

}
