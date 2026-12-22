// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
#include "backend.h"

#include <QTimeZone>
#include <QLocale>
#include <QUrl>

namespace SelvaraCalendar {

Backend::Backend(QObject *parent)
    : QObject(parent)
    , m_store(this)
{
}

CalendarStore *Backend::store()
{
    return &m_store;
}

QString Backend::timeZoneId() const
{
    return QString::fromUtf8(QTimeZone::systemTimeZoneId());
}

int Backend::firstDayOfWeek() const
{
    return int(QLocale().firstDayOfWeek());
}

void Backend::openUrls(const QStringList &urls)
{
    for (const QString &value : urls) {
        m_store.openCalendarFile(QUrl::fromUserInput(value));
    }
}

}
