/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusConnection>
#include <QDBusContext>
#include <QDBusObjectPath>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

// The batteries of what is plugged in or paired (ADR-0937): a wireless
// mouse on a receiver, a keyboard, a controller, a headset, a phone. They
// come from UPower, which already reads the kernel's power supplies (a
// Logitech receiver is not Bluetooth, so BlueZ never sees it), and are
// listed together with the levels BlueZ reports (BluetoothBattery).
//
// Reading is by the system's own signals only (a device came, went or
// changed): nothing polls, and UPower is never started for this.
//
// An entry is a map with "id", "name", "kind" (see kindOf), "kindName",
// "icon", "percent", "coarse" (a level the device gives in steps: shown
// with "~"), "charging", "low", "address" (Bluetooth address, or empty) and
// "source" ("upower" or "bluetooth").
class PowerDevices : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_PROPERTY(QVariantList devices READ devices NOTIFY changed)
    // Changes with every change of the list, so that bindings read it again.
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    // A level at or below this is low, and is told once (not while charging).
    static constexpr int lowPercent = 20;
    // The notice comes again only after the level has risen above this.
    static constexpr int rearmPercent = 30;

    // live: read UPower (on the system bus) and post notices (on the session
    // bus). Without it nothing is connected: entries are given with apply()
    // and drop(). The buses can be given, for a test with a bus of its own.
    explicit PowerDevices(bool live = true, const QDBusConnection &system = QDBusConnection::systemBus(),
                          const QDBusConnection &session = QDBusConnection::sessionBus(), QObject *parent = nullptr);

    QVariantList devices() const;
    int revision() const
    {
        return m_revision;
    }

    // The UPower devices followed by the levels BlueZ reports (entries with
    // "name", "address", "percent", "coarse" and optionally "icon", as
    // DesktopWidgets::bluetoothBatteries and DeviceLevels give them), the
    // one that runs out first at the top. A Bluetooth device that UPower
    // also lists is shown once.
    Q_INVOKABLE QVariantList combine(const QVariantList &bluetooth);

    // The entry for a UPower device from its org.freedesktop.UPower.Device
    // properties; empty when it is not something to list (the laptop's own
    // battery, mains power, a device that reports no level).
    static QVariantMap describe(const QString &path, const QVariantMap &properties);
    // "mouse", "keyboard", "controller", "headset", "headphones", "speaker",
    // "phone", "tablet", "pen", "touchpad", "remote", "player", "backup" or
    // "other", from UPower's Type.
    static QString kindOf(uint upowerType);
    // The same from the Icon property of a BlueZ device.
    static QString kindFromBluezIcon(const QString &icon);
    // The plain name of a kind ("Mouse") and its icon.
    static QString kindName(const QString &kind);
    static QString iconFor(const QString &kind);
    static bool isLow(int percent, bool charging)
    {
        return percent >= 0 && percent <= lowPercent && !charging;
    }

    // For the D-Bus side and for tests.
    void apply(const QString &path, const QVariantMap &properties);
    void drop(const QString &path);

Q_SIGNALS:
    void changed();
    // A device has just run low: its name, level and kind.
    void lowLevel(const QString &name, int percent, const QString &kind);

private Q_SLOTS:
    void onDeviceAdded(const QDBusObjectPath &path);
    void onDeviceRemoved(const QDBusObjectPath &path);
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated);

private:
    void connectToUPower();
    void readAll();
    void readDevice(const QString &path);
    void entryChanged();
    // Tells (once) of every entry that has become low; one that is charging
    // or has risen well above the level is told of again when it runs low.
    void noteLevels(const QVariantList &entries);
    void notify(const QString &name, int percent, const QString &kind);

    bool m_live;
    QDBusConnection m_system;
    QDBusConnection m_session;
    QHash<QString, QVariantMap> m_devices;
    QSet<QString> m_told;
    QTimer m_settle;
    int m_revision = 0;
};
