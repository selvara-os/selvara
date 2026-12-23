/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "batteryalert.h"

#include "systemsounds.h"

#include <KLocalizedString>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QVariantMap>

using namespace Qt::StringLiterals;

BatteryAlert::BatteryAlert(QObject *parent)
    : QObject(parent)
{
}

BatteryAlert::Warning BatteryAlert::step(int percent, bool discharging, int health, int lowLevel)
{
    if (!discharging) {
        m_early = false;
        m_low = false;
        return None;
    }
    const int early = qMax(earlyPercent, lowLevel + rearm);
    if (percent > early + rearm) {
        m_early = false;
    }
    if (percent > lowLevel + rearm) {
        m_low = false;
    }
    if (percent <= lowLevel) {
        // The early one would only repeat it.
        m_early = true;
        if (!m_low) {
            m_low = true;
            return Low;
        }
        return None;
    }
    if (health > 0 && health < wornHealth && percent <= early && !m_early) {
        m_early = true;
        return Early;
    }
    return None;
}

void BatteryAlert::update(int percent, bool discharging, int health, int lowLevel)
{
    if (!discharging) {
        withdraw();
    }
    const Warning warning = step(percent, discharging, health, lowLevel);
    if (warning == None) {
        return;
    }
    SystemSounds::play(u"battery-low"_s);
    if (warning != Early) {
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                          u"/org/freedesktop/Notifications"_s,
                                                          u"org.freedesktop.Notifications"_s,
                                                          u"Notify"_s);
    message << i18nc("@title the sender of a notification", "Battery") << uint(0) << u"battery-020-symbolic"_s
            << i18nc("@title notification, %1 a percentage", "%1% battery left: plug in soon", percent)
            << i18nc("@info notification, %1 a percentage",
                     "This battery holds %1% of what it did when new, so the computer can turn off suddenly. Save your work and connect the charger.",
                     health)
            << QStringList() << QVariantMap{{u"urgency"_s, QVariant::fromValue(uchar(2))}} << 0;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<uint> reply = *call;
        if (reply.isValid()) {
            m_notice = reply.value();
        }
    });
}

void BatteryAlert::withdraw()
{
    if (m_notice == 0) {
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s,
                                                          u"/org/freedesktop/Notifications"_s,
                                                          u"org.freedesktop.Notifications"_s,
                                                          u"CloseNotification"_s);
    message << m_notice;
    m_notice = 0;
    QDBusConnection::sessionBus().asyncCall(message);
}
