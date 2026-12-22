/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "bluetoothbattery.h"

#include <algorithm>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QVariantMap>

using namespace Qt::StringLiterals;

namespace
{
constexpr auto BluezService = "org.bluez";
constexpr auto ObjectManagerInterface = "org.freedesktop.DBus.ObjectManager";
constexpr auto PropertiesInterface = "org.freedesktop.DBus.Properties";
constexpr auto BatteryInterface = "org.bluez.Battery1";
}

BluetoothBattery::BluetoothBattery(QObject *parent)
    : QObject(parent)
{
    subscribe();
    refresh();
}

int BluetoothBattery::revision() const
{
    return m_revision;
}

QString BluetoothBattery::source(const QString &address) const
{
    return m_sources.value(address.toUpper());
}

bool BluetoothBattery::coarse(const QString &address) const
{
    return coarseSource(source(address));
}

int BluetoothBattery::shownPercent(const QString &address, int reported) const
{
    return coarse(address) ? roundedPercent(reported) : reported;
}

QString BluetoothBattery::addressForDevicePath(const QString &path)
{
    // /org/bluez/hci0/dev_A4_C1_38_12_34_56, also with a battery behind it.
    const int start = path.indexOf(u"dev_"_s);
    if (start < 0) {
        return {};
    }
    const QString rest = path.mid(start + 4, 17);
    const QStringList parts = rest.split(u'_');
    if (parts.size() != 6) {
        return {};
    }
    for (const QString &part : parts) {
        if (part.length() != 2) {
            return {};
        }
    }
    return parts.join(u':').toUpper();
}

bool BluetoothBattery::coarseSource(const QString &source)
{
    if (source.isEmpty()) {
        return false;
    }
    const QString value = source.toUpper();
    // An input device over HID reports its own exact level.
    if (value.startsWith(u"HID"_s)) {
        return false;
    }
    // The standard battery service and the hands-free profile are the
    // paths that report in 10% steps on most phones and headsets.
    if (value.contains(u"GATT"_s) || value.startsWith(u"HFP"_s)) {
        return true;
    }
    // The battery service as a profile UUID (0x180F).
    if (value.startsWith(u"0000180F"_s)) {
        return true;
    }
    return false;
}

int BluetoothBattery::roundedPercent(int percent)
{
    return std::max(0, (percent / 10) * 10);
}

void BluetoothBattery::subscribe()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    bus.connect(QString::fromLatin1(BluezService), u"/"_s, QString::fromLatin1(ObjectManagerInterface),
                u"InterfacesAdded"_s, this, SLOT(onInterfacesAdded(QDBusObjectPath, QVariantMap)));
    bus.connect(QString::fromLatin1(BluezService), u"/"_s, QString::fromLatin1(ObjectManagerInterface),
                u"InterfacesRemoved"_s, this, SLOT(onInterfacesRemoved(QDBusObjectPath)));
    // Any battery that changes its level or its source (an empty path means
    // any object): the sources are read again, which is cheap and rare.
    bus.connect(QString::fromLatin1(BluezService), QString(), QString::fromLatin1(BatteryInterface),
                u"PropertiesChanged"_s, this, SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
}

void BluetoothBattery::onInterfacesAdded(const QDBusObjectPath &path, const QVariantMap &interfaces)
{
    const QVariantMap battery = interfaces.value(QString::fromLatin1(BatteryInterface)).toMap();
    if (!battery.isEmpty()) {
        readBattery(path.path(), battery);
    }
}

void BluetoothBattery::onInterfacesRemoved(const QDBusObjectPath &path)
{
    forget(path.path());
}

void BluetoothBattery::onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &)
{
    if (interface != QString::fromLatin1(BatteryInterface)) {
        return;
    }
    if (changed.contains(u"Source"_s) || changed.contains(u"Device"_s)) {
        refresh();
    }
}

void BluetoothBattery::refresh()
{
    const QDBusMessage call = QDBusMessage::createMethodCall(QString::fromLatin1(BluezService), u"/"_s,
                                                              QString::fromLatin1(ObjectManagerInterface),
                                                              u"GetManagedObjects"_s);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (reply.type() != QDBusMessage::ReplyMessage) {
            return;
        }
        // Objects are keyed by path; each value maps an interface to its
        // properties.
        const ManagedObjects objects = managedObjects(reply);
        for (auto it = objects.cbegin(); it != objects.cend(); ++it) {
            const QVariantMap battery = it.value().value(QString::fromLatin1(BatteryInterface));
            if (!battery.isEmpty()) {
                readBattery(it.key().path(), battery);
            }
        }
    });
}

BluetoothBattery::ManagedObjects BluetoothBattery::managedObjects(const QDBusMessage &reply)
{
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return {};
    }
    return qdbus_cast<ManagedObjects>(reply.arguments().constFirst());
}

QVariantList BluetoothBattery::levels(const ManagedObjects &objects, const QHash<QString, QString> &sources)
{
    QVariantList out;
    for (auto it = objects.cbegin(); it != objects.cend(); ++it) {
        const QVariantMap battery = it.value().value(QString::fromLatin1(BatteryInterface));
        if (battery.isEmpty()) {
            continue;
        }
        int percent = battery.value(u"Percentage"_s).toInt();
        if (percent < 0 || percent > 100) {
            continue;
        }
        const QVariantMap device = it.value().value(u"org.bluez.Device1"_s);
        QString address = device.value(u"Address"_s).toString();
        if (address.isEmpty()) {
            address = addressForDevicePath(it.key().path());
        }
        // A device that reports 45 is not reporting in steps of ten.
        const bool coarse = !address.isEmpty() && coarseSource(sources.value(address.toUpper())) && percent % 10 == 0;
        QString name = device.value(u"Alias"_s).toString();
        if (name.isEmpty()) {
            name = device.value(u"Name"_s).toString();
        }
        out.append(QVariantMap{{u"name"_s, name}, {u"address"_s, address}, {u"percent"_s, percent}, {u"coarse"_s, coarse},
                               {u"icon"_s, device.value(u"Icon"_s).toString()}});
    }
    return out;
}

QString BluetoothBattery::devicePathOf(const QString &batteryPath) const
{
    QDBusMessage get = QDBusMessage::createMethodCall(QString::fromLatin1(BluezService), batteryPath,
                                                      QString::fromLatin1(PropertiesInterface), u"Get"_s);
    get << QString::fromLatin1(BatteryInterface) << u"Device"_s;
    const QDBusMessage answer = QDBusConnection::systemBus().call(get, QDBus::Block, 200);
    if (answer.type() == QDBusMessage::ReplyMessage && !answer.arguments().isEmpty()) {
        return answer.arguments().first().value<QDBusVariant>().variant().value<QDBusObjectPath>().path();
    }
    return {};
}

void BluetoothBattery::readBattery(const QString &path, const QVariantMap &properties)
{
    QString devicePath = properties.value(u"Device"_s).value<QDBusObjectPath>().path();
    if (devicePath.isEmpty()) {
        devicePath = devicePathOf(path);
    }
    const QString address = addressForDevicePath(devicePath.isEmpty() ? path : devicePath);
    if (address.isEmpty()) {
        return;
    }
    const QString value = properties.value(u"Source"_s).toString();
    if (value == m_sources.value(address)) {
        return;
    }
    m_sources[address] = value;
    ++m_revision;
    Q_EMIT changed();
}

void BluetoothBattery::forget(const QString &path)
{
    const QString address = addressForDevicePath(path);
    if (address.isEmpty() || !m_sources.remove(address)) {
        return;
    }
    ++m_revision;
    Q_EMIT changed();
}
