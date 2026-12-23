/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>

namespace Solid
{
class Battery;
}

class PowerProfile;

// Network state for the top bar, from NetworkManager through NetworkManagerQt.
// It only reads local NetworkManager state; it never triggers a connectivity
// check.
class NetworkStatus : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString iconName READ iconName NOTIFY changed)
    Q_PROPERTY(QString description READ description NOTIFY changed)
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    // A Wi-Fi device exists.
    Q_PROPERTY(bool wirelessAvailable READ wirelessAvailable NOTIFY changed)
    Q_PROPERTY(bool wirelessEnabled READ wirelessEnabled WRITE setWirelessEnabled NOTIFY changed)
    Q_PROPERTY(bool wwanEnabled READ wwanEnabled WRITE setWwanEnabled NOTIFY changed)

public:
    explicit NetworkStatus(QObject *parent = nullptr);

    bool wirelessAvailable() const;
    // A network socket for a cable exists.
    bool wiredAvailable() const;
    bool wirelessEnabled() const;
    void setWirelessEnabled(bool enabled);
    bool wwanEnabled() const;
    void setWwanEnabled(bool enabled);

    QString iconName() const;
    QString description() const;
    bool connected() const;

Q_SIGNALS:
    void changed();

private:
    void update();

    QString m_iconName;
    QString m_description;
    bool m_connected = false;
    // Wireless signal strength has no single change signal across access
    // point switches, so it is re-read periodically while on Wi-Fi.
    QTimer m_strengthTimer;
};

// The system battery (the one powering the machine), from Solid.
class BatteryStatus : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool present READ present NOTIFY changed)
    Q_PROPERTY(int percent READ percent NOTIFY changed)
    Q_PROPERTY(bool charging READ charging NOTIFY changed)
    Q_PROPERTY(QString iconName READ iconName NOTIFY changed)
    Q_PROPERTY(QString description READ description NOTIFY changed)
    // Plugged in and full, or held at a charge limit.
    Q_PROPERTY(bool pluggedIn READ pluggedIn NOTIFY changed)
    // Time to empty while discharging, to full while charging, in plain
    // words; empty when the system does not know yet.
    Q_PROPERTY(QString timeText READ timeText NOTIFY changed)
    // The Power saver mode of power-profiles-daemon, through PowerProfile.
    Q_PROPERTY(bool energySaverAvailable READ energySaverAvailable NOTIFY profileChanged)
    Q_PROPERTY(bool energySaver READ energySaver WRITE setEnergySaver NOTIFY profileChanged)

public:
    explicit BatteryStatus(PowerProfile *profile, QObject *parent = nullptr);

    bool pluggedIn() const;
    QString timeText() const;
    bool energySaverAvailable() const;
    bool energySaver() const;
    void setEnergySaver(bool on);

    bool present() const;
    int percent() const;
    bool charging() const;
    // What the battery holds now against what it held when new, in percent;
    // 0 when the system does not know.
    int health() const;
    QString iconName() const;
    QString description() const;

Q_SIGNALS:
    void changed();
    void profileChanged();

private:
    void findBattery();

    QPointer<Solid::Battery> m_battery;
    PowerProfile *m_profile;
};
