/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QString>

// Says when the system time zone changes (timedated's PropertiesChanged),
// so the top bar clock shows the new time at once instead of at the next
// minute.
class TimeZoneWatcher : public QObject
{
    Q_OBJECT

public:
    explicit TimeZoneWatcher(QObject *parent = nullptr);

Q_SIGNALS:
    // The process has re-read the time zone; clocks should read the time again.
    void changed();

private Q_SLOTS:
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed);
};
