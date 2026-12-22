// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "services.h"

#include <QDBusArgument>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QTimer>

using namespace Qt::StringLiterals;

namespace Monitor
{
namespace
{
QDBusConnection bus(bool system)
{
    return system ? QDBusConnection::systemBus() : QDBusConnection::sessionBus();
}

QDBusMessage call(const QString &method)
{
    return QDBusMessage::createMethodCall(u"org.freedesktop.systemd1"_s, u"/org/freedesktop/systemd1"_s,
                                          u"org.freedesktop.systemd1.Manager"_s, method);
}
}

Services::Services(QObject *parent)
    : QObject(parent)
{
}

void Services::refresh()
{
    ask(true);
    ask(false);
}

void Services::ask(bool system)
{
    auto watcher = new QDBusPendingCallWatcher(bus(system).asyncCall(call(u"ListUnits"_s)), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, system](QDBusPendingCallWatcher *done) {
        done->deleteLater();
        const QDBusMessage reply = done->reply();
        if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
            return;
        }
        QList<Service> found;
        const QDBusArgument array = reply.arguments().first().value<QDBusArgument>();
        array.beginArray();
        while (!array.atEnd()) {
            // a(ssssssouso): name, description, load, active, sub, followed,
            // object, job id, job type, job object.
            QString name, description, load, active, sub, followed, jobType;
            QDBusObjectPath object, job;
            uint jobId = 0;
            array.beginStructure();
            array >> name >> description >> load >> active >> sub >> followed >> object >> jobId >> jobType >> job;
            array.endStructure();
            // Applications started by the desktop are listed as processes.
            if (name.endsWith(u".service"_s) && load == u"loaded"_s && !name.startsWith(u"app-"_s)) {
                found.append({name, description, active, sub, system});
            }
        }
        array.endArray();
        (system ? m_system : m_user) = found;
        m_all = m_system + m_user;
        Q_EMIT changed();
    });
}

void Services::control(const QString &unit, bool system, const QString &action)
{
    QDBusMessage message = call(action);
    message << unit << u"replace"_s;
    // The system asks for the password itself when it needs one.
    message.setInteractiveAuthorizationAllowed(true);
    auto watcher = new QDBusPendingCallWatcher(bus(system).asyncCall(message, 120000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, unit](QDBusPendingCallWatcher *done) {
        done->deleteLater();
        if (done->isError()) {
            Q_EMIT failed(unit);
        }
        refresh();
        QTimer::singleShot(1500, this, &Services::refresh);
    });
}
}
