/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "timezonewatcher.h"

#include <QDBusConnection>
#include <QVariantMap>

#include <time.h>

using namespace Qt::StringLiterals;

TimeZoneWatcher::TimeZoneWatcher(QObject *parent)
    : QObject(parent)
{
    QDBusConnection::systemBus().connect(u"org.freedesktop.timedate1"_s,
                                         u"/org/freedesktop/timedate1"_s,
                                         u"org.freedesktop.DBus.Properties"_s,
                                         u"PropertiesChanged"_s,
                                         this,
                                         SLOT(onPropertiesChanged(QString, QVariantMap)));
}

void TimeZoneWatcher::onPropertiesChanged(const QString &interface, const QVariantMap &changedProperties)
{
    if (interface != u"org.freedesktop.timedate1"_s || !changedProperties.contains(u"Timezone"_s)) {
        return;
    }
    // The C library keeps the zone it read at the first use; ask it to read
    // /etc/localtime again so that local times follow the new zone.
    tzset();
    Q_EMIT changed();
}
