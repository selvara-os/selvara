/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "powerdevices.h"

#include "bluetoothbattery.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QRegularExpression>

#include <KLocalizedString>

#include <algorithm>
#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
const QString upowerService = u"org.freedesktop.UPower"_s;
const QString upowerPath = u"/org/freedesktop/UPower"_s;
const QString deviceInterface = u"org.freedesktop.UPower.Device"_s;
const QString propertiesInterface = u"org.freedesktop.DBus.Properties"_s;
// What UPower calls "None": the device gives a percentage, not a coarse
// level (the other values are 3 low, 4 critical, 6 normal, 7 high, 8 full).
constexpr uint levelNone = 1;
constexpr uint typeUps = 3;
constexpr uint typeBattery = 2;
}

PowerDevices::PowerDevices(bool live, const QDBusConnection &system, const QDBusConnection &session, QObject *parent)
    : QObject(parent)
    , m_live(live)
    , m_system(system)
    , m_session(session)
{
    // The bursts of a device that changes several properties at once make
    // one change for the interface.
    m_settle.setSingleShot(true);
    m_settle.setInterval(60);
    connect(&m_settle, &QTimer::timeout, this, [this] {
        ++m_revision;
        Q_EMIT changed();
    });
    if (m_live) {
        connect(this, &PowerDevices::lowLevel, this, &PowerDevices::notify);
        connectToUPower();
    }
}

QVariantList PowerDevices::devices() const
{
    QVariantList out;
    for (const QVariantMap &entry : m_devices) {
        out.append(entry);
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap();
        const QVariantMap y = b.toMap();
        const int levels = x.value(u"percent"_s).toInt() - y.value(u"percent"_s).toInt();
        return levels != 0 ? levels < 0 : x.value(u"id"_s).toString() < y.value(u"id"_s).toString();
    });
    return out;
}

QString PowerDevices::kindOf(uint type)
{
    switch (type) {
    case 3:
        return u"backup"_s;
    case 5:
        return u"mouse"_s;
    case 6:
        return u"keyboard"_s;
    case 7:
    case 8:
        return u"phone"_s;
    case 9:
        return u"player"_s;
    case 10:
        return u"tablet"_s;
    case 12:
        return u"controller"_s;
    case 13:
        return u"pen"_s;
    case 14:
        return u"touchpad"_s;
    case 17:
        return u"headset"_s;
    case 18:
    case 21:
        return u"speaker"_s;
    case 19:
        return u"headphones"_s;
    case 22:
        return u"remote"_s;
    default:
        return u"other"_s;
    }
}

QString PowerDevices::kindFromBluezIcon(const QString &icon)
{
    // BlueZ names the icon after the class of the device.
    if (icon == "input-mouse"_L1) {
        return u"mouse"_s;
    }
    if (icon == "input-keyboard"_L1) {
        return u"keyboard"_s;
    }
    if (icon == "input-gaming"_L1) {
        return u"controller"_s;
    }
    if (icon == "input-tablet"_L1) {
        return u"tablet"_s;
    }
    if (icon == "audio-headset"_L1) {
        return u"headset"_s;
    }
    if (icon == "audio-headphones"_L1) {
        return u"headphones"_s;
    }
    if (icon == "audio-card"_L1 || icon == "audio-speakers"_L1) {
        return u"speaker"_s;
    }
    if (icon == "phone"_L1 || icon == "smartphone"_L1) {
        return u"phone"_s;
    }
    if (icon == "multimedia-player"_L1) {
        return u"player"_s;
    }
    return u"other"_s;
}

QString PowerDevices::kindName(const QString &kind)
{
    if (kind == "mouse"_L1) {
        return i18nc("@info a kind of device with a battery", "Mouse");
    }
    if (kind == "keyboard"_L1) {
        return i18nc("@info a kind of device with a battery", "Keyboard");
    }
    if (kind == "controller"_L1) {
        return i18nc("@info a kind of device with a battery", "Game Controller");
    }
    if (kind == "headset"_L1) {
        return i18nc("@info a kind of device with a battery", "Headset");
    }
    if (kind == "headphones"_L1) {
        return i18nc("@info a kind of device with a battery", "Headphones");
    }
    if (kind == "speaker"_L1) {
        return i18nc("@info a kind of device with a battery", "Speaker");
    }
    if (kind == "phone"_L1) {
        return i18nc("@info a kind of device with a battery", "Phone");
    }
    if (kind == "tablet"_L1) {
        return i18nc("@info a kind of device with a battery", "Tablet");
    }
    if (kind == "pen"_L1) {
        return i18nc("@info a kind of device with a battery", "Pen");
    }
    if (kind == "touchpad"_L1) {
        return i18nc("@info a kind of device with a battery", "Touchpad");
    }
    if (kind == "remote"_L1) {
        return i18nc("@info a kind of device with a battery", "Remote Control");
    }
    if (kind == "player"_L1) {
        return i18nc("@info a kind of device with a battery", "Music Player");
    }
    if (kind == "backup"_L1) {
        return i18nc("@info a kind of device with a battery: keeps the computer on in a power cut", "Power Backup");
    }
    return i18nc("@info a kind of device with a battery", "Device");
}

QString PowerDevices::iconFor(const QString &kind)
{
    if (kind == "mouse"_L1) {
        return u"input-mouse"_s;
    }
    if (kind == "keyboard"_L1) {
        return u"input-keyboard"_s;
    }
    if (kind == "controller"_L1) {
        return u"input-gaming"_s;
    }
    if (kind == "headset"_L1) {
        return u"audio-headset"_s;
    }
    if (kind == "headphones"_L1) {
        return u"audio-headphones"_s;
    }
    if (kind == "speaker"_L1) {
        return u"audio-speakers"_s;
    }
    if (kind == "phone"_L1) {
        return u"smartphone"_s;
    }
    if (kind == "tablet"_L1 || kind == "pen"_L1) {
        return u"input-tablet"_s;
    }
    if (kind == "touchpad"_L1) {
        return u"input-touchpad"_s;
    }
    if (kind == "player"_L1) {
        return u"multimedia-player"_s;
    }
    if (kind == "backup"_L1) {
        return u"uninterruptible-power-supply"_s;
    }
    return u"preferences-desktop-peripherals"_s;
}

QVariantMap PowerDevices::describe(const QString &path, const QVariantMap &properties)
{
    // The sum of all batteries has no kind of its own, and mains power has no
    // level.
    if (path.endsWith("/DisplayDevice"_L1)) {
        return {};
    }
    const uint type = properties.value(u"Type"_s).toUInt();
    if (type == 0 || type == 1) {
        return {};
    }
    // What powers this computer (the laptop's battery) is the battery of the
    // computer, not of a device; a power backup is listed.
    if (properties.value(u"PowerSupply"_s).toBool() && type != typeUps) {
        return {};
    }
    if (!properties.value(u"IsPresent"_s, true).toBool()) {
        return {};
    }
    const uint level = properties.value(u"BatteryLevel"_s, levelNone).toUInt();
    const bool coarse = level != levelNone && level != 0;
    const uint state = properties.value(u"State"_s).toUInt();
    const int percent = std::clamp(int(std::lround(properties.value(u"Percentage"_s).toDouble())), 0, 100);
    // A power source that says nothing at all (no level, no state) reports
    // no level.
    if (!coarse && percent == 0 && (state == 0 || state > 6)) {
        return {};
    }

    const QString kind = kindOf(type);
    QString name = properties.value(u"Model"_s).toString().trimmed();
    if (name.isEmpty()) {
        name = properties.value(u"Vendor"_s).toString().trimmed();
    }
    if (name.isEmpty()) {
        name = kindName(kind);
    }
    // A device that is Bluetooth too is the same device for BlueZ.
    QString address = BluetoothBattery::addressForDevicePath(properties.value(u"NativePath"_s).toString());
    if (address.isEmpty()) {
        static const QRegularExpression mac(u"^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"_s);
        const QString serial = properties.value(u"Serial"_s).toString();
        if (mac.match(serial).hasMatch()) {
            address = serial.toUpper();
        }
    }
    const bool charging = state == 1 || state == 5;
    return QVariantMap{{u"id"_s, path},
                       {u"name"_s, name},
                       {u"kind"_s, kind},
                       {u"kindName"_s, kindName(kind)},
                       {u"icon"_s, iconFor(kind)},
                       {u"percent"_s, percent},
                       {u"coarse"_s, coarse},
                       {u"charging"_s, charging},
                       {u"low"_s, isLow(percent, charging)},
                       {u"address"_s, address},
                       {u"source"_s, u"upower"_s}};
}

void PowerDevices::apply(const QString &path, const QVariantMap &properties)
{
    const QVariantMap entry = describe(path, properties);
    if (entry.isEmpty()) {
        drop(path);
        return;
    }
    if (m_devices.value(path) == entry) {
        return;
    }
    m_devices.insert(path, entry);
    noteLevels({entry});
    entryChanged();
}

void PowerDevices::drop(const QString &path)
{
    if (m_devices.remove(path) > 0) {
        entryChanged();
    }
}

void PowerDevices::entryChanged()
{
    m_settle.start();
}

QVariantList PowerDevices::combine(const QVariantList &bluetooth)
{
    QSet<QString> bluetoothAddresses;
    QVariantList out;
    for (const QVariant &item : bluetooth) {
        const QVariantMap device = item.toMap();
        const QString address = device.value(u"address"_s).toString();
        const int percent = device.value(u"percent"_s).toInt();
        if (percent < 0) {
            continue;
        }
        if (!address.isEmpty()) {
            bluetoothAddresses.insert(address.toUpper());
        }
        const QString kind = kindFromBluezIcon(device.value(u"icon"_s).toString());
        QString name = device.value(u"name"_s).toString();
        if (name.isEmpty()) {
            name = i18nc("@info a Bluetooth device that reports no name", "Bluetooth Device");
        }
        out.append(QVariantMap{{u"id"_s, QString(u"bluetooth:"_s + (address.isEmpty() ? name : address))},
                               {u"name"_s, name},
                               {u"kind"_s, kind},
                               {u"kindName"_s, kindName(kind)},
                               {u"icon"_s, iconFor(kind)},
                               {u"percent"_s, percent},
                               {u"coarse"_s, device.value(u"coarse"_s).toBool()},
                               {u"charging"_s, false},
                               {u"low"_s, isLow(percent, false)},
                               {u"address"_s, address},
                               {u"source"_s, u"bluetooth"_s}});
    }
    for (const QVariantMap &entry : std::as_const(m_devices)) {
        const QString address = entry.value(u"address"_s).toString().toUpper();
        if (address.isEmpty() || !bluetoothAddresses.contains(address)) {
            out.append(entry);
        }
    }
    // The one that runs out first, first.
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap();
        const QVariantMap y = b.toMap();
        const int levels = x.value(u"percent"_s).toInt() - y.value(u"percent"_s).toInt();
        return levels != 0 ? levels < 0 : x.value(u"name"_s).toString().localeAwareCompare(y.value(u"name"_s).toString()) < 0;
    });
    noteLevels(out);
    return out;
}

void PowerDevices::noteLevels(const QVariantList &entries)
{
    for (const QVariant &item : entries) {
        const QVariantMap entry = item.toMap();
        // A device that is both Bluetooth and a power supply device is one.
        const QString address = entry.value(u"address"_s).toString().toUpper();
        const QString key = address.isEmpty() ? entry.value(u"id"_s).toString() : address;
        const int percent = entry.value(u"percent"_s).toInt();
        if (entry.value(u"low"_s).toBool()) {
            if (!m_told.contains(key)) {
                m_told.insert(key);
                Q_EMIT lowLevel(entry.value(u"name"_s).toString(), percent, entry.value(u"kind"_s).toString());
            }
        } else if (entry.value(u"charging"_s).toBool() || percent > rearmPercent) {
            m_told.remove(key);
        }
    }
}

void PowerDevices::notify(const QString &name, int percent, const QString &kind)
{
    // The shell owns the notification service: the notice is posted the way
    // any program posts one.
    QDBusMessage message = QDBusMessage::createMethodCall(u"org.freedesktop.Notifications"_s, u"/org/freedesktop/Notifications"_s,
                                                          u"org.freedesktop.Notifications"_s, u"Notify"_s);
    message << i18nc("@title the sender of a notification", "Battery") << uint(0) << iconFor(kind) << i18nc("@title notification, %1 the name of a device", "%1 needs charging", name)
            << i18nc("@info notification, %1 the name of a device, %2 its charge in percent", "%1 has %2% left. Charge it soon.", name, percent)
            << QStringList() << QVariantMap() << 10000;
    m_session.asyncCall(message);
}

void PowerDevices::connectToUPower()
{
    QDBusConnection bus = m_system;
    // Never start UPower for this: it is read when it is there, and again
    // when it comes.
    auto *watcher = new QDBusServiceWatcher(upowerService, bus, QDBusServiceWatcher::WatchForRegistration | QDBusServiceWatcher::WatchForUnregistration, this);
    connect(watcher, &QDBusServiceWatcher::serviceRegistered, this, &PowerDevices::readAll);
    connect(watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        if (!m_devices.isEmpty()) {
            m_devices.clear();
            entryChanged();
        }
    });
    bus.connect(upowerService, upowerPath, upowerService, u"DeviceAdded"_s, this, SLOT(onDeviceAdded(QDBusObjectPath)));
    bus.connect(upowerService, upowerPath, upowerService, u"DeviceRemoved"_s, this, SLOT(onDeviceRemoved(QDBusObjectPath)));
    // Any path: the device says which of its levels changed.
    bus.connect(upowerService, QString(), propertiesInterface, u"PropertiesChanged"_s, this,
                SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
    const QDBusConnectionInterface *busInterface = bus.interface();
    if (busInterface && busInterface->isServiceRegistered(upowerService)) {
        readAll();
    }
}

void PowerDevices::readAll()
{
    auto call = m_system.asyncCall(QDBusMessage::createMethodCall(upowerService, upowerPath, upowerService, u"EnumerateDevices"_s));
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *done) {
        done->deleteLater();
        const QDBusPendingReply<QList<QDBusObjectPath>> reply = *done;
        if (reply.isError()) {
            return;
        }
        const auto paths = reply.value();
        for (const QDBusObjectPath &path : paths) {
            readDevice(path.path());
        }
    });
}

void PowerDevices::readDevice(const QString &path)
{
    QDBusMessage message = QDBusMessage::createMethodCall(upowerService, path, propertiesInterface, u"GetAll"_s);
    message << deviceInterface;
    auto *watcher = new QDBusPendingCallWatcher(m_system.asyncCall(message), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, path](QDBusPendingCallWatcher *done) {
        done->deleteLater();
        const QDBusPendingReply<QVariantMap> reply = *done;
        if (!reply.isError()) {
            apply(path, reply.value());
        }
    });
}

void PowerDevices::onDeviceAdded(const QDBusObjectPath &path)
{
    readDevice(path.path());
}

void PowerDevices::onDeviceRemoved(const QDBusObjectPath &path)
{
    drop(path.path());
}

void PowerDevices::onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated)
{
    if (interface != deviceInterface || !calledFromDBus()) {
        return;
    }
    const QString path = message().path();
    if (path.endsWith("/DisplayDevice"_L1)) {
        return;
    }
    // Only what can change what is listed: the time of the last reading
    // alone changes nothing. The whole device is read again, as a level and
    // a state often change together and the answer is small.
    static const QStringList watched = {u"Percentage"_s, u"State"_s, u"BatteryLevel"_s, u"IsPresent"_s, u"Model"_s, u"Type"_s, u"PowerSupply"_s};
    const bool relevant = !invalidated.isEmpty() || std::any_of(watched.cbegin(), watched.cend(), [&changed](const QString &key) {
        return changed.contains(key);
    });
    if (relevant) {
        readDevice(path);
    }
}
