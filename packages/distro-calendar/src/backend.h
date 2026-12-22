// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "core/calendarstore.h"
#include <QObject>

namespace SelvaraCalendar {

class Backend final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(CalendarStore *store READ store CONSTANT)
    Q_PROPERTY(QString timeZoneId READ timeZoneId CONSTANT)
    Q_PROPERTY(int firstDayOfWeek READ firstDayOfWeek CONSTANT)

public:
    explicit Backend(QObject *parent = nullptr);
    CalendarStore *store();
    QString timeZoneId() const;
    int firstDayOfWeek() const;
    Q_INVOKABLE void openUrls(const QStringList &urls);

private:
    CalendarStore m_store;
};

}
