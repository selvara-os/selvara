// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QDBusConnection>
#include <QObject>
#include <QString>
#include <QVariantMap>

// Whether this computer has the hardware some pages of Settings are about: a
// battery of its own (UPower; not a mouse's or a headset's) and a touchpad
// (KWin's input devices). Followed while devices come and go. When a service
// cannot be asked, the battery is read from /sys and a touchpad is assumed:
// a page is hidden only when the hardware is known to be missing.
//
// The same two files are in Settings (the sidebar) and in the shell (Search);
// tests/shell/check-hardware-pages.py keeps them alike.
class HardwarePresence : public QObject
{
    Q_OBJECT

public:
    explicit HardwarePresence(QObject *parent = nullptr, const QDBusConnection &system = QDBusConnection::systemBus(),
                              const QDBusConnection &session = QDBusConnection::sessionBus(),
                              const QString &powerSupplies = QStringLiteral("/sys/class/power_supply"));

    bool battery() const;
    bool touchpad() const;
    // Whether a page of Settings applies to this computer.
    bool pageAvailable(const QString &page) const;

    // The properties of a UPower device: a battery that powers the computer.
    static bool isSystemBattery(const QVariantMap &device);
    // The same from /sys: a supply of type Battery that is not a device's.
    static bool sysfsHasBattery(const QString &powerSupplies);

public Q_SLOTS:
    void refresh();

Q_SIGNALS:
    void changed();

private:
    bool readBattery() const;
    bool readTouchpad() const;

    QDBusConnection m_system;
    QDBusConnection m_session;
    QString m_powerSupplies;
    bool m_battery = true;
    bool m_touchpad = true;
};
