// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "hardwarepresence.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDir>
#include <QFile>

using namespace Qt::StringLiterals;

namespace
{
const QString upower = u"org.freedesktop.UPower"_s;
const QString upowerPath = u"/org/freedesktop/UPower"_s;
const QString kwin = u"org.kde.KWin"_s;
const QString inputPath = u"/org/kde/KWin/InputDevice"_s;
const QString inputManager = u"org.kde.KWin.InputDeviceManager"_s;
const QString properties = u"org.freedesktop.DBus.Properties"_s;
constexpr int timeout = 2000;

QDBusMessage ask(const QDBusConnection &bus, const QString &service, const QString &path, const QString &interface,
                 const QString &method, const QVariantList &arguments = {})
{
    auto message = QDBusMessage::createMethodCall(service, path, interface, method);
    message.setArguments(arguments);
    return bus.call(message, QDBus::Block, timeout);
}

QVariantMap allProperties(const QDBusConnection &bus, const QString &service, const QString &path, const QString &interface)
{
    const QDBusMessage reply = ask(bus, service, path, properties, u"GetAll"_s, {interface});
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return {};
    }
    return qdbus_cast<QVariantMap>(reply.arguments().constFirst());
}
}

HardwarePresence::HardwarePresence(QObject *parent, const QDBusConnection &system, const QDBusConnection &session, const QString &powerSupplies)
    : QObject(parent)
    , m_system(system)
    , m_session(session)
    , m_powerSupplies(powerSupplies)
{
    for (const QString &signal : {u"DeviceAdded"_s, u"DeviceRemoved"_s}) {
        m_system.connect(upower, upowerPath, upower, signal, this, SLOT(refresh()));
    }
    for (const QString &signal : {u"deviceAdded"_s, u"deviceRemoved"_s}) {
        m_session.connect(kwin, inputPath, inputManager, signal, this, SLOT(refresh()));
    }
    m_battery = readBattery();
    m_touchpad = readTouchpad();
}

bool HardwarePresence::battery() const
{
    return m_battery;
}

bool HardwarePresence::touchpad() const
{
    return m_touchpad;
}

bool HardwarePresence::pageAvailable(const QString &page) const
{
    if (page == u"kcm_@DISTRO_ID@_battery"_s) {
        return m_battery;
    }
    if (page == u"kcm_@DISTRO_ID@_trackpad"_s) {
        return m_touchpad;
    }
    return true;
}

bool HardwarePresence::isSystemBattery(const QVariantMap &device)
{
    // UPower's UpDeviceKind 2 is a battery; a mouse or a headset has its own
    // kind, and a battery inside such a device does not supply the computer.
    return device.value(u"Type"_s).toUInt() == 2 && device.value(u"PowerSupply"_s).toBool();
}

bool HardwarePresence::sysfsHasBattery(const QString &powerSupplies)
{
    const QDir supplies(powerSupplies);
    const auto read = [&supplies](const QString &name, const QString &file) {
        QFile value(supplies.filePath(name) + u'/' + file);
        return value.open(QIODevice::ReadOnly) ? value.readAll().trimmed() : QByteArray();
    };
    for (const QString &name : supplies.entryList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::System)) {
        if (read(name, u"type"_s) == "Battery" && read(name, u"scope"_s) != "Device") {
            return true;
        }
    }
    return false;
}

void HardwarePresence::refresh()
{
    const bool battery = readBattery();
    const bool touchpad = readTouchpad();
    if (battery == m_battery && touchpad == m_touchpad) {
        return;
    }
    m_battery = battery;
    m_touchpad = touchpad;
    Q_EMIT changed();
}

bool HardwarePresence::readBattery() const
{
    const QDBusMessage reply = ask(m_system, upower, upowerPath, upower, u"EnumerateDevices"_s);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return sysfsHasBattery(m_powerSupplies);
    }
    const auto devices = qdbus_cast<QList<QDBusObjectPath>>(reply.arguments().constFirst());
    for (const QDBusObjectPath &device : devices) {
        if (isSystemBattery(allProperties(m_system, upower, device.path(), upower + u".Device"_s))) {
            return true;
        }
    }
    return false;
}

bool HardwarePresence::readTouchpad() const
{
    const QVariantMap manager = allProperties(m_session, kwin, inputPath, inputManager);
    if (!manager.contains(u"devicesSysNames"_s)) {
        return true;
    }
    const QStringList names = manager.value(u"devicesSysNames"_s).toStringList();
    for (const QString &name : names) {
        if (allProperties(m_session, kwin, inputPath + u'/' + name, u"org.kde.KWin.InputDevice"_s).value(u"touchpad"_s).toBool()) {
            return true;
        }
    }
    return false;
}
