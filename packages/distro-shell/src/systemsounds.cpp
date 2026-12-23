/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "systemsounds.h"

#include <KConfigGroup>
#include <KSharedConfig>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QFileInfo>
#include <QProcess>
#include <QSocketNotifier>
#include <QVariantMap>

#include <linux/netlink.h>
#include <sys/socket.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
// How long devices stay silent after the start or a wake.
constexpr int settleMs = 8000;
// Devices that come or go within this time make one sound.
constexpr int togetherMs = 1500;
}

SystemSounds::SystemSounds(QObject *parent)
    : QObject(parent)
{
    m_awake.start();

    m_socket = ::socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC | SOCK_NONBLOCK, NETLINK_KOBJECT_UEVENT);
    if (m_socket >= 0) {
        sockaddr_nl address = {};
        address.nl_family = AF_NETLINK;
        // The kernel's own announcements.
        address.nl_groups = 1;
        if (::bind(m_socket, reinterpret_cast<sockaddr *>(&address), sizeof(address)) == 0) {
            m_notifier = new QSocketNotifier(m_socket, QSocketNotifier::Read, this);
            connect(m_notifier, &QSocketNotifier::activated, this, &SystemSounds::readKernel);
        } else {
            ::close(m_socket);
            m_socket = -1;
        }
    }

    auto bus = QDBusConnection::systemBus();
    bus.connect(u"org.freedesktop.UPower"_s,
                u"/org/freedesktop/UPower"_s,
                u"org.freedesktop.DBus.Properties"_s,
                u"PropertiesChanged"_s,
                this,
                SLOT(powerChanged(QDBusMessage)));
    bus.connect(u"org.freedesktop.login1"_s,
                u"/org/freedesktop/login1"_s,
                u"org.freedesktop.login1.Manager"_s,
                u"PrepareForSleep"_s,
                this,
                SLOT(prepareForSleep(bool)));
}

SystemSounds::~SystemSounds()
{
    delete m_notifier;
    if (m_socket >= 0) {
        ::close(m_socket);
    }
}

void SystemSounds::play(const QString &name)
{
    const auto config = KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s);
    if (!config->group(u"Sounds"_s).readEntry("Events", true)) {
        return;
    }
    const QString file = u"/usr/share/sounds/@DISTRO_ID@/stereo/%1.oga"_s.arg(name);
    if (QFileInfo::exists(file)) {
        QProcess::startDetached(u"pw-play"_s, {u"--volume"_s, u"0.7"_s, file});
    }
}

QByteArray SystemSounds::usbAction(const QByteArray &uevent)
{
    // "add@/devices/..." and then KEY=value fields, each ended by a zero.
    const QList<QByteArray> fields = uevent.split('\0');
    if (!fields.contains("SUBSYSTEM=usb") || !fields.contains("DEVTYPE=usb_device")) {
        return {};
    }
    for (const QByteArray &field : fields) {
        // The class of the device, "class/subclass/protocol": 9 is a hub.
        if (field.startsWith("TYPE=9/")) {
            return {};
        }
    }
    if (fields.contains("ACTION=add")) {
        return "add";
    }
    return fields.contains("ACTION=remove") ? QByteArray("remove") : QByteArray();
}

void SystemSounds::readKernel()
{
    char buffer[8192];
    for (;;) {
        const ssize_t length = ::recv(m_socket, buffer, sizeof(buffer), 0);
        if (length <= 0) {
            return;
        }
        const QByteArray action = usbAction(QByteArray(buffer, length));
        if (!action.isEmpty()) {
            deviceSound(action);
        }
    }
}

void SystemSounds::deviceSound(const QByteArray &action)
{
    const bool first = !m_lastDevice.isValid() || m_lastDevice.elapsed() > togetherMs;
    // Counted from the last one, so a device that keeps coming and going
    // is heard once.
    m_lastDevice.start();
    if (first && !m_asleep && m_awake.elapsed() > settleMs) {
        play(action == "add" ? u"device-added"_s : u"device-removed"_s);
    }
}

void SystemSounds::powerChanged(const QDBusMessage &message)
{
    const auto arguments = message.arguments();
    if (arguments.size() < 2 || arguments.at(0).toString() != "org.freedesktop.UPower"_L1) {
        return;
    }
    const QVariantMap changed = qdbus_cast<QVariantMap>(arguments.at(1));
    const auto onBattery = changed.constFind(u"OnBattery"_s);
    if (onBattery != changed.constEnd() && !m_asleep && m_awake.elapsed() > settleMs) {
        play(onBattery->toBool() ? u"power-unplug"_s : u"power-plug"_s);
    }
}

void SystemSounds::prepareForSleep(bool asleep)
{
    m_asleep = asleep;
    m_awake.start();
}
