// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "batteryhealth.h"

#include <KLocalizedString>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
constexpr auto service = "org.freedesktop.UPower";
constexpr auto deviceInterface = "org.freedesktop.UPower.Device";
// UPower's Type for a battery of the computer (UpDeviceKind).
constexpr uint kindBattery = 2;
}

BatteryHealth::BatteryHealth(QObject *parent)
    : QObject(parent)
{
}

bool BatteryHealth::available() const
{
    return m_percent >= 0;
}

int BatteryHealth::percent() const
{
    return m_percent;
}

QString BatteryHealth::rating() const
{
    return available() ? ratingKey(ratingFor(m_percent)) : QString();
}

QString BatteryHealth::summary() const
{
    return available() ? summaryText(m_percent) : QString();
}

QString BatteryHealth::ratingTitle() const
{
    return available() ? ratingTitleText(ratingFor(m_percent)) : QString();
}

QString BatteryHealth::ratingNote() const
{
    return available() ? ratingNoteText(ratingFor(m_percent)) : QString();
}

QString BatteryHealth::cyclesLine() const
{
    return cyclesText(m_cycles);
}

int BatteryHealth::percentFrom(double capacity, double energyFull, double energyFullDesign)
{
    double share = -1;
    if (capacity > 0) {
        share = capacity;
    } else if (energyFull > 0 && energyFullDesign > 0) {
        share = 100.0 * energyFull / energyFullDesign;
    }
    if (share <= 0) {
        return -1;
    }
    return std::clamp(int(std::lround(share)), 1, 100);
}

BatteryHealth::Rating BatteryHealth::ratingFor(int percent)
{
    if (percent >= 90) {
        return Rating::Excellent;
    }
    if (percent >= 80) {
        return Rating::Good;
    }
    // UPower: under 75 % is usually a sign that the battery should be renewed.
    if (percent >= 70) {
        return Rating::Fair;
    }
    return Rating::Weak;
}

QString BatteryHealth::ratingKey(Rating rating)
{
    switch (rating) {
    case Rating::Excellent:
        return u"excellent"_s;
    case Rating::Good:
        return u"good"_s;
    case Rating::Fair:
        return u"fair"_s;
    case Rating::Weak:
        break;
    }
    return u"weak"_s;
}

QString BatteryHealth::summaryText(int percent)
{
    return i18nc("@info %1 is a percentage between 1 and 100", "Your battery holds %1% of its original charge", percent);
}

QString BatteryHealth::ratingTitleText(Rating rating)
{
    switch (rating) {
    case Rating::Excellent:
        return i18nc("@title battery health rating", "Excellent");
    case Rating::Good:
        return i18nc("@title battery health rating", "Good");
    case Rating::Fair:
        return i18nc("@title battery health rating", "Fair");
    case Rating::Weak:
        break;
    }
    return i18nc("@title battery health rating", "Weak");
}

QString BatteryHealth::ratingNoteText(Rating rating)
{
    switch (rating) {
    case Rating::Excellent:
        return i18nc("@info", "It lasts about as long as when it was new.");
    case Rating::Good:
        return i18nc("@info", "It lasts a little less than when it was new.");
    case Rating::Fair:
        return i18nc("@info", "It lasts clearly less than when it was new. Keep the charger at hand.");
    case Rating::Weak:
        break;
    }
    return i18nc("@info", "It lasts much less than when it was new. Think about replacing it.");
}

QString BatteryHealth::cyclesText(int cycles)
{
    if (cycles < 1) {
        return {};
    }
    return i18np("It has been through about %1 full charge.", "It has been through about %1 full charges.", cycles);
}

void BatteryHealth::refresh()
{
    auto message = QDBusMessage::createMethodCall(QString::fromLatin1(service), u"/org/freedesktop/UPower"_s, QString::fromLatin1(service), u"EnumerateDevices"_s);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        QDBusPendingReply<QList<QDBusObjectPath>> reply = *call;
        QStringList paths;
        if (reply.isValid()) {
            for (const QDBusObjectPath &path : reply.value()) {
                paths.append(path.path());
            }
        }
        devicesReceived(paths);
    });
}

void BatteryHealth::devicesReceived(const QStringList &paths)
{
    m_percent = -1;
    m_cycles = -1;
    m_pending = paths.size();
    if (paths.isEmpty()) {
        finish();
        return;
    }
    for (const QString &path : paths) {
        auto message = QDBusMessage::createMethodCall(QString::fromLatin1(service), path, u"org.freedesktop.DBus.Properties"_s, u"GetAll"_s);
        message << QString::fromLatin1(deviceInterface);
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(message), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
            call->deleteLater();
            QDBusPendingReply<QVariantMap> reply = *call;
            if (reply.isValid()) {
                deviceReceived(reply.value());
            }
            if (--m_pending == 0) {
                finish();
            }
        });
    }
}

void BatteryHealth::deviceReceived(const QVariantMap &properties)
{
    // The computer's own battery that is in: not a mouse or a phone, which
    // UPower lists with PowerSupply false.
    if (properties.value(u"Type"_s).toUInt() != kindBattery || !properties.value(u"PowerSupply"_s).toBool() || !properties.value(u"IsPresent"_s).toBool()) {
        return;
    }
    const int percent = percentFrom(properties.value(u"Capacity"_s).toDouble(),
                                    properties.value(u"EnergyFull"_s).toDouble(),
                                    properties.value(u"EnergyFullDesign"_s).toDouble());
    if (percent < 0) {
        return;
    }
    // With two batteries the weaker one is told, so a worn one is not hidden.
    if (m_percent < 0 || percent < m_percent) {
        m_percent = percent;
        m_cycles = properties.value(u"ChargeCycles"_s, -1).toInt();
    }
}

void BatteryHealth::finish()
{
    Q_EMIT changed();
}

