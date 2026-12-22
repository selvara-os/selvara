/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "systemd.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusReply>
#include <QDBusVariant>

using namespace Qt::Literals::StringLiterals;

namespace
{
const QString service = u"org.freedesktop.systemd1"_s;
const QString managerPath = u"/org/freedesktop/systemd1"_s;
const QString managerInterface = u"org.freedesktop.systemd1.Manager"_s;

// One (sv) of SetUnitProperties.
struct Property {
    QString name;
    QDBusVariant value;
};

QDBusArgument &operator<<(QDBusArgument &argument, const Property &p)
{
    argument.beginStructure();
    argument << p.name << p.value;
    argument.endStructure();
    return argument;
}

const QDBusArgument &operator>>(const QDBusArgument &argument, Property &p)
{
    argument.beginStructure();
    argument >> p.name >> p.value;
    argument.endStructure();
    return argument;
}
}

Q_DECLARE_METATYPE(Property)

namespace
{
QDBusMessage managerCall(const QString &method)
{
    return QDBusMessage::createMethodCall(service, managerPath, managerInterface, method);
}

// The cgroup properties live on the type's own interface.
QString unitInterface(const QString &unit)
{
    if (unit.endsWith(u".scope"_s)) {
        return u"org.freedesktop.systemd1.Scope"_s;
    }
    if (unit.endsWith(u".service"_s)) {
        return u"org.freedesktop.systemd1.Service"_s;
    }
    return {};
}

QVariant unitProperty(const QString &unit, const QString &name, QString *error)
{
    QDBusMessage get = managerCall(u"GetUnit"_s);
    get << unit;
    const QDBusReply<QDBusObjectPath> path = QDBusConnection::sessionBus().call(get, QDBus::Block, 5000);
    if (!path.isValid()) {
        if (error) {
            *error = path.error().name() == u"org.freedesktop.systemd1.NoSuchUnit"_s ? u"unknown"_s : path.error().name();
        }
        return {};
    }
    QDBusMessage prop = QDBusMessage::createMethodCall(service, path.value().path(), u"org.freedesktop.DBus.Properties"_s, u"Get"_s);
    prop << unitInterface(unit) << name;
    const QDBusReply<QDBusVariant> value = QDBusConnection::sessionBus().call(prop, QDBus::Block, 5000);
    if (!value.isValid()) {
        if (error) {
            *error = value.error().name();
        }
        return {};
    }
    return value.value().variant();
}
}

QString Systemd::controlGroup(const QString &unit, QString *error)
{
    if (unitInterface(unit).isEmpty()) {
        *error = u"not-an-app"_s;
        return {};
    }
    const QString cgroup = unitProperty(unit, u"ControlGroup"_s, error).toString();
    if (cgroup.isEmpty() && error->isEmpty()) {
        // Loaded but not running: no cgroup.
        *error = u"not-running"_s;
    }
    return cgroup;
}

QString Systemd::oomPreference(const QString &unit)
{
    QString error;
    const QString value = unitProperty(unit, u"ManagedOOMPreference"_s, &error).toString();
    return value.isEmpty() ? u"none"_s : value;
}

QDBusPendingCall Systemd::freeze(const QString &unit)
{
    QDBusMessage call = managerCall(u"FreezeUnit"_s);
    call << unit;
    return QDBusConnection::sessionBus().asyncCall(call, 30000);
}

QDBusPendingCall Systemd::thaw(const QString &unit)
{
    QDBusMessage call = managerCall(u"ThawUnit"_s);
    call << unit;
    return QDBusConnection::sessionBus().asyncCall(call, 30000);
}

bool Systemd::thawNow(const QString &unit, QString *error)
{
    QDBusMessage call = managerCall(u"ThawUnit"_s);
    call << unit;
    const QDBusMessage reply = QDBusConnection::sessionBus().call(call, QDBus::Block, 10000);
    if (reply.type() == QDBusMessage::ErrorMessage) {
        *error = reply.errorName();
        return false;
    }
    return true;
}

QDBusPendingCall Systemd::setOomPreference(const QString &unit, const QString &preference)
{
    static const int registered = [] {
        qDBusRegisterMetaType<Property>();
        qDBusRegisterMetaType<QList<Property>>();
        return 0;
    }();
    Q_UNUSED(registered)
    QDBusMessage call = managerCall(u"SetUnitProperties"_s);
    const QList<Property> properties{{u"ManagedOOMPreference"_s, QDBusVariant(preference)}};
    call << unit << true << QVariant::fromValue(properties);
    return QDBusConnection::sessionBus().asyncCall(call, 10000);
}
