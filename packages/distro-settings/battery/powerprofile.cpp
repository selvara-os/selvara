/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "powerprofile.h"

#include <KLocalizedString>

#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>

using namespace Qt::StringLiterals;
using namespace std::chrono_literals;

namespace
{
const QString propertiesInterface = u"org.freedesktop.DBus.Properties"_s;
// The modes the interface knows, in the order they are listed.
const QStringList knownModes{u"power-saver"_s, u"balanced"_s, u"performance"_s};

// The names of the daemon: newer first.
QStringList defaultServices()
{
    return {u"org.freedesktop.UPower.PowerProfiles"_s, u"net.hadess.PowerProfiles"_s};
}

// "org.freedesktop.UPower.PowerProfiles" lives at
// /org/freedesktop/UPower/PowerProfiles, "net.hadess.PowerProfiles" at
// /net/hadess/PowerProfiles.
QString pathOf(const QString &service)
{
    QString path = u"/"_s + service;
    path.replace(u'.', u'/');
    return path;
}

// The "Profile" of each entry of the daemon's Profiles (aa{sv}).
QStringList offeredModes(const QVariant &value)
{
    QStringList modes;
    if (!value.canConvert<QDBusArgument>()) {
        return modes;
    }
    const QDBusArgument argument = value.value<QDBusArgument>();
    argument.beginArray();
    while (!argument.atEnd()) {
        QVariantMap entry;
        argument >> entry;
        const QString mode = entry.value(u"Profile"_s).toString();
        if (!mode.isEmpty()) {
            modes.append(mode);
        }
    }
    argument.endArray();
    return modes;
}
}

PowerProfile::PowerProfile(QObject *parent)
    : PowerProfile(QDBusConnection::systemBus(), defaultServices(), parent)
{
}

PowerProfile::PowerProfile(const QDBusConnection &bus, const QStringList &services, QObject *parent)
    : QObject(parent)
    , m_bus(bus)
    , m_services(services)
{
    m_failedTimer.setSingleShot(true);
    m_failedTimer.setInterval(6s);
    connect(&m_failedTimer, &QTimer::timeout, this, [this] {
        setFailed(false);
    });
    // The daemon may start after the shell, and may go away.
    m_watcher = new QDBusServiceWatcher(this);
    m_watcher->setConnection(m_bus);
    m_watcher->setWatchMode(QDBusServiceWatcher::WatchForOwnerChange);
    m_watcher->setWatchedServices(m_services);
    connect(m_watcher, &QDBusServiceWatcher::serviceOwnerChanged, this, &PowerProfile::pickService);
    pickService();
}

void PowerProfile::pickService()
{
    QString wanted;
    if (auto *daemon = m_bus.interface()) {
        for (const QString &service : std::as_const(m_services)) {
            if (daemon->isServiceRegistered(service)) {
                wanted = service;
                break;
            }
        }
    }
    if (wanted != m_service) {
        if (!m_service.isEmpty()) {
            m_bus.disconnect(m_service, path(), propertiesInterface, u"PropertiesChanged"_s, this,
                             SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
        }
        m_service = wanted;
        if (!m_service.isEmpty()) {
            m_bus.connect(m_service, path(), propertiesInterface, u"PropertiesChanged"_s, this,
                          SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
        } else {
            m_profile.clear();
            m_offered.clear();
            m_degraded.clear();
            Q_EMIT changed();
        }
    }
    if (!m_service.isEmpty()) {
        read();
    }
}

QString PowerProfile::path() const
{
    return pathOf(m_service);
}

void PowerProfile::read()
{
    const QString service = m_service;
    auto message = QDBusMessage::createMethodCall(service, path(), propertiesInterface, u"GetAll"_s);
    message << service;
    auto *call = new QDBusPendingCallWatcher(m_bus.asyncCall(message), this);
    connect(call, &QDBusPendingCallWatcher::finished, this, [this, service](QDBusPendingCallWatcher *watcher) {
        const QDBusPendingReply<QVariantMap> reply = *watcher;
        watcher->deleteLater();
        // The daemon may have changed while the question was out.
        if (!reply.isError() && service == m_service) {
            apply(reply.value());
        }
    });
}

void PowerProfile::onPropertiesChanged(const QString &interface, const QVariantMap &changed, const QStringList &invalidated)
{
    if (interface != m_service) {
        return;
    }
    apply(changed);
    // A property the daemon only names has no value here: ask again.
    if (!invalidated.isEmpty()) {
        read();
    }
}

void PowerProfile::apply(const QVariantMap &properties)
{
    const QString oldProfile = m_profile;
    const QStringList oldOffered = m_offered;
    const QString oldDegraded = m_degraded;
    if (properties.contains(u"ActiveProfile"_s)) {
        m_profile = properties.value(u"ActiveProfile"_s).toString();
    }
    if (properties.contains(u"Profiles"_s)) {
        m_offered = offeredModes(properties.value(u"Profiles"_s));
    }
    // PerformanceDegraded is the reason Performance runs below its best; the
    // older PerformanceInhibited named the same kind of reason.
    if (properties.contains(u"PerformanceDegraded"_s) || properties.contains(u"PerformanceInhibited"_s)) {
        const QString degraded = properties.value(u"PerformanceDegraded"_s).toString();
        m_degraded = degraded.isEmpty() ? properties.value(u"PerformanceInhibited"_s).toString() : degraded;
    }
    if (m_profile != oldProfile || m_offered != oldOffered || m_degraded != oldDegraded) {
        // A change that arrived is no longer a failed one.
        if (m_profile != oldProfile) {
            setFailed(false);
        }
        Q_EMIT changed();
    }
}

bool PowerProfile::offers(const QString &id) const
{
    return m_offered.contains(id);
}

bool PowerProfile::available() const
{
    return !m_service.isEmpty() && profiles().size() >= 2;
}

QString PowerProfile::profile() const
{
    return m_profile;
}

QVariantList PowerProfile::profiles() const
{
    QVariantList list;
    for (const QString &id : knownModes) {
        if (m_offered.contains(id)) {
            list.append(QVariantMap{{u"id"_s, id}, {u"name"_s, nameOf(id)}, {u"effect"_s, effectOf(id)}});
        }
    }
    return list;
}

int PowerProfile::currentIndex() const
{
    int index = 0;
    for (const QString &id : knownModes) {
        if (!m_offered.contains(id)) {
            continue;
        }
        if (id == m_profile) {
            return index;
        }
        ++index;
    }
    return -1;
}

QString PowerProfile::performanceNote() const
{
    return offers(u"performance"_s) ? noteFor(m_degraded) : QString();
}

bool PowerProfile::failed() const
{
    return m_failed;
}

void PowerProfile::setFailed(bool failed)
{
    if (failed) {
        m_failedTimer.start();
    } else {
        m_failedTimer.stop();
    }
    if (failed != m_failed) {
        m_failed = failed;
        Q_EMIT failedChanged();
    }
}

void PowerProfile::setProfile(const QString &id)
{
    if (m_service.isEmpty() || !offers(id) || id == m_profile) {
        return;
    }
    setFailed(false);
    auto message = QDBusMessage::createMethodCall(m_service, path(), propertiesInterface, u"Set"_s);
    message << m_service << u"ActiveProfile"_s << QVariant::fromValue(QDBusVariant(id));
    auto *call = new QDBusPendingCallWatcher(m_bus.asyncCall(message), this);
    connect(call, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        const QDBusPendingReply<> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            setFailed(true);
            // Whatever the daemon says is what shows.
            read();
        }
    });
}

QString PowerProfile::nameOf(const QString &id)
{
    if (id == u"power-saver"_s) {
        return i18nc("@item:inlistbox a power mode of the computer", "Power saver");
    }
    if (id == u"performance"_s) {
        return i18nc("@item:inlistbox a power mode of the computer", "Performance");
    }
    return i18nc("@item:inlistbox a power mode of the computer", "Balanced");
}

QString PowerProfile::effectOf(const QString &id)
{
    if (id == u"power-saver"_s) {
        return i18nc("@info:status what the Power saver mode does", "Uses less power. The computer is slower.");
    }
    if (id == u"performance"_s) {
        return i18nc("@info:status what the Performance mode does", "The fastest. Uses more power and may be louder.");
    }
    return i18nc("@info:status what the Balanced mode does", "A good mix of speed and power use.");
}

QString PowerProfile::noteFor(const QString &reason)
{
    if (reason.isEmpty()) {
        return {};
    }
    if (reason == u"lap-detected"_s) {
        return i18nc("@info:status why Performance is held back", "Performance is limited because the computer seems to be on your lap.");
    }
    // "high-operating-temperature" says nothing about heat: the daemon gives
    // it whenever the processor's turbo is off, also on a cold computer whose
    // firmware or maker turned it off.
    if (reason == u"high-operating-temperature"_s) {
        return i18nc("@info:status why Performance is held back", "The processor's extra speed is off right now.");
    }
    return i18nc("@info:status why Performance is held back", "Performance is limited by the computer right now.");
}
