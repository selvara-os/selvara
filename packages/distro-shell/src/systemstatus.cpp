/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "systemstatus.h"

#include "powerprofile.h"

#include <KLocalizedString>
#include <algorithm>
#include <NetworkManagerQt/AccessPoint>
#include <NetworkManagerQt/ActiveConnection>
#include <NetworkManagerQt/Manager>
#include <NetworkManagerQt/WirelessDevice>
#include <Solid/Battery>
#include <Solid/Device>
#include <Solid/DeviceNotifier>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>

using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

NetworkStatus::NetworkStatus(QObject *parent)
    : QObject(parent)
{
    auto notifier = NetworkManager::notifier();
    connect(notifier, &NetworkManager::Notifier::primaryConnectionChanged, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::primaryConnectionTypeChanged, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::statusChanged, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::wirelessEnabledChanged, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::activeConnectionsChanged, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::wwanEnabledChanged, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::deviceAdded, this, &NetworkStatus::update);
    connect(notifier, &NetworkManager::Notifier::deviceRemoved, this, &NetworkStatus::update);
    m_strengthTimer.setInterval(10s);
    connect(&m_strengthTimer, &QTimer::timeout, this, &NetworkStatus::update);
    update();
}

QString NetworkStatus::iconName() const
{
    return m_iconName;
}

QString NetworkStatus::description() const
{
    return m_description;
}

bool NetworkStatus::connected() const
{
    return m_connected;
}

bool NetworkStatus::wirelessAvailable() const
{
    const auto devices = NetworkManager::networkInterfaces();
    return std::any_of(devices.cbegin(), devices.cend(), [](const NetworkManager::Device::Ptr &device) {
        return device->type() == NetworkManager::Device::Wifi;
    });
}

bool NetworkStatus::wiredAvailable() const
{
    const auto devices = NetworkManager::networkInterfaces();
    return std::any_of(devices.cbegin(), devices.cend(), [](const NetworkManager::Device::Ptr &device) {
        return device->type() == NetworkManager::Device::Ethernet;
    });
}

bool NetworkStatus::wirelessEnabled() const
{
    return NetworkManager::isWirelessEnabled();
}

void NetworkStatus::setWirelessEnabled(bool enabled)
{
    NetworkManager::setWirelessEnabled(enabled);
}

bool NetworkStatus::wwanEnabled() const
{
    return NetworkManager::isWwanEnabled();
}

void NetworkStatus::setWwanEnabled(bool enabled)
{
    NetworkManager::setWwanEnabled(enabled);
}

void NetworkStatus::update()
{
    const auto connection = NetworkManager::primaryConnection();
    m_connected = connection && connection->state() == NetworkManager::ActiveConnection::Activated;
    m_strengthTimer.stop();

    // Our own icons, drawn like the login screen's (ADR-0213): Wi-Fi off
    // (faint and crossed), on but not connected (faint), connected with
    // zero to three arcs; the cable only when it is in use, or when the
    // computer has a network socket and no Wi-Fi at all.
    if (!m_connected) {
        if (wirelessAvailable()) {
            m_iconName = NetworkManager::isWirelessEnabled() ? u"@DISTRO_ID@-wifi-disconnected-symbolic"_s : u"@DISTRO_ID@-wifi-off-symbolic"_s;
            m_description = NetworkManager::isWirelessEnabled() ? i18nc("@info:status network", "Wi-Fi: not connected") : i18nc("@info:status network", "Wi-Fi: off");
        } else if (wiredAvailable()) {
            m_iconName = u"@DISTRO_ID@-wired-disconnected-symbolic"_s;
            m_description = i18nc("@info:status network", "Not connected");
        } else {
            m_iconName = u"@DISTRO_ID@-wifi-off-symbolic"_s;
            m_description = i18nc("@info:status network", "Not connected");
        }
    } else if (NetworkManager::primaryConnectionType() == NetworkManager::ConnectionSettings::Wireless) {
        int strength = 0;
        QString ssid;
        const auto devices = connection->devices();
        for (const QString &uni : devices) {
            const auto wireless = NetworkManager::findNetworkInterface(uni).objectCast<NetworkManager::WirelessDevice>();
            if (wireless && wireless->activeAccessPoint()) {
                strength = wireless->activeAccessPoint()->signalStrength();
                ssid = wireless->activeAccessPoint()->ssid();
                break;
            }
        }
        const int arcs = strength >= 67 ? 3 : strength >= 40 ? 2 : strength >= 15 ? 1 : 0;
        m_iconName = u"@DISTRO_ID@-wifi-signal-%1-symbolic"_s.arg(arcs);
        m_description = i18nc("@info:status network, %1 is the network name", "Wi-Fi: %1", ssid);
        m_strengthTimer.start();
    } else {
        m_iconName = u"@DISTRO_ID@-wired-symbolic"_s;
        m_description = i18nc("@info:status network", "Wired network");
    }
    Q_EMIT changed();
}

BatteryStatus::BatteryStatus(PowerProfile *profile, QObject *parent)
    : QObject(parent)
    , m_profile(profile)
{
    auto notifier = Solid::DeviceNotifier::instance();
    connect(notifier, &Solid::DeviceNotifier::deviceAdded, this, &BatteryStatus::findBattery);
    connect(notifier, &Solid::DeviceNotifier::deviceRemoved, this, &BatteryStatus::findBattery);
    findBattery();
    // The power mode lives in the daemon (PowerProfile): a change made by
    // anyone reaches the taskbar icon at once.
    connect(m_profile, &PowerProfile::changed, this, &BatteryStatus::profileChanged);
}

bool BatteryStatus::energySaverAvailable() const
{
    return m_profile->offers(u"power-saver"_s);
}

bool BatteryStatus::energySaver() const
{
    return m_profile->profile() == u"power-saver"_s;
}

void BatteryStatus::setEnergySaver(bool on)
{
    if (on == energySaver()) {
        return;
    }
    m_profile->setProfile(on ? u"power-saver"_s : u"balanced"_s);
}

bool BatteryStatus::pluggedIn() const
{
    return m_battery
        && (m_battery->chargeState() == Solid::Battery::FullyCharged || m_battery->chargeState() == Solid::Battery::NoCharge
            || m_battery->chargeState() == Solid::Battery::Charging);
}

QString BatteryStatus::timeText() const
{
    if (!m_battery) {
        return {};
    }
    const bool charging = this->charging();
    const qlonglong seconds = charging ? m_battery->timeToFull() : m_battery->timeToEmpty();
    if (m_battery->chargeState() == Solid::Battery::FullyCharged) {
        return i18nc("@info:status battery", "Fully charged");
    }
    if (seconds <= 0) {
        return charging ? i18nc("@info:status battery", "Charging") : QString();
    }
    const int minutes = int(seconds / 60);
    const QString duration = minutes >= 60 ? i18nc("@info:status hours and minutes", "%1 h %2 min", minutes / 60, minutes % 60)
                                           : i18nc("@info:status minutes", "%1 min", minutes);
    return charging ? i18nc("@info:status battery, %1 is a duration", "%1 until full", duration)
                    : i18nc("@info:status battery, %1 is a duration", "%1 remaining", duration);
}

void BatteryStatus::findBattery()
{
    if (m_battery) {
        disconnect(m_battery, nullptr, this, nullptr);
    }
    m_battery = nullptr;
    const auto devices = Solid::Device::listFromType(Solid::DeviceInterface::Battery);
    for (const Solid::Device &device : devices) {
        auto battery = const_cast<Solid::Device &>(device).as<Solid::Battery>();
        if (battery && battery->isPowerSupply() && battery->isPresent()) {
            m_battery = battery;
            connect(battery, &Solid::Battery::chargePercentChanged, this, &BatteryStatus::changed);
            connect(battery, &Solid::Battery::chargeStateChanged, this, &BatteryStatus::changed);
            connect(battery, &Solid::Battery::presentStateChanged, this, &BatteryStatus::changed);
            connect(battery, &Solid::Battery::timeToEmptyChanged, this, &BatteryStatus::changed);
            connect(battery, &Solid::Battery::timeToFullChanged, this, &BatteryStatus::changed);
            break;
        }
    }
    Q_EMIT changed();
}

bool BatteryStatus::present() const
{
    return m_battery && m_battery->isPresent();
}

int BatteryStatus::percent() const
{
    return m_battery ? m_battery->chargePercent() : 0;
}

int BatteryStatus::health() const
{
    return m_battery ? m_battery->capacity() : 0;
}

bool BatteryStatus::charging() const
{
    return m_battery && m_battery->chargeState() == Solid::Battery::Charging;
}

QString BatteryStatus::iconName() const
{
    if (!present()) {
        return u"battery-missing-symbolic"_s;
    }
    const int level = qBound(0, (percent() + 5) / 10 * 10, 100);
    return u"battery-%1%2-symbolic"_s.arg(level, 3, 10, QLatin1Char('0')).arg(charging() ? u"-charging"_s : QString());
}

QString BatteryStatus::description() const
{
    if (!present()) {
        return {};
    }
    if (charging()) {
        return i18nc("@info:status battery", "Battery %1%, charging", percent());
    }
    return pluggedIn() ? i18nc("@info:status battery", "Battery %1%, plugged in", percent())
                       : i18nc("@info:status battery", "Battery %1%", percent());
}
