/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QHash>
#include <QMap>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// The battery of a Bluetooth device, with the step of its reports (item
// 23). BluezQt exposes only the percentage, so the reporting path is read
// from BlueZ itself (org.bluez.Battery1, its Source and Device properties):
// a phone over the standard battery service ("GATT" or a profile UUID) and
// a headset over "HFP" report in 10% steps, while an input device over
// "HID" reports the exact level. A coarse level is rounded down and shown
// with "~", so the computer never says more than the device does.
class BluetoothBattery : public QObject
{
    Q_OBJECT
    // Changes when a battery appeared or left, so bindings re-read.
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    explicit BluetoothBattery(QObject *parent = nullptr);

    int revision() const;

    // Where the level of this device comes from, as BlueZ names it
    // ("HID", "HFP 1.7", a profile UUID), or an empty string when unknown.
    Q_INVOKABLE QString source(const QString &address) const;
    // Whether that path reports the level in coarse steps.
    Q_INVOKABLE bool coarse(const QString &address) const;
    // The level to show: the reported one when it is precise, else rounded
    // down to the step of the path.
    Q_INVOKABLE int shownPercent(const QString &address, int reported) const;

    // What BlueZ's GetManagedObjects returns: the objects by path, each with
    // its interfaces and their properties (a{oa{sa{sv}}}).
    using ManagedObjects = QMap<QDBusObjectPath, QMap<QString, QVariantMap>>;
    // Reads the reply of GetManagedObjects. The keys are object paths, which a
    // map with string keys (QVariantMap) cannot read: every entry came out
    // empty, so no battery was ever found (ADR-0948).
    static ManagedObjects managedObjects(const QDBusMessage &reply);
    // The Bluetooth devices that report a battery level, from the objects:
    // maps with "name", "address", "percent", "coarse" and "icon". A level
    // that is not a multiple of ten is exact whatever the path reports.
    // sources: the BlueZ Source of each address (sources()).
    static QVariantList levels(const ManagedObjects &objects, const QHash<QString, QString> &sources);
    QHash<QString, QString> sources() const
    {
        return m_sources;
    }

    // The address in the form BlueZ uses in an object path
    // (/org/bluez/hci0/dev_A4_C1_38_12_34_56), or an empty string.
    static QString addressForDevicePath(const QString &path);
    // Whether a BlueZ Source reports in coarse steps.
    static bool coarseSource(const QString &source);
    // The level rounded down to a coarse step.
    static int roundedPercent(int percent);

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void onInterfacesAdded(const QDBusObjectPath &path, const QVariantMap &interfaces);
    void onInterfacesRemoved(const QDBusObjectPath &path);
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated);

private:
    void subscribe();
    void refresh();
    void readBattery(const QString &path, const QVariantMap &properties);
    void forget(const QString &path);
    QString devicePathOf(const QString &batteryPath) const;

    // Address ("A4:C1:38:12:34:56") to the BlueZ Source of its battery.
    QHash<QString, QString> m_sources;
    int m_revision = 0;
};
