/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "keyboardcontrol.h"

#include <KIO/ApplicationLauncherJob>
#include <KService>

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>

using namespace Qt::StringLiterals;

namespace
{
const QString Name = u"org.@DISTRO_ID@.Keyboard"_s;
const QString Path = u"/Keyboard"_s;
const QString Desktop = u"@DISTRO_ID@-keyboard.desktop"_s;
}

KeyboardControl::KeyboardControl(QObject *parent)
    : QObject(parent)
{
    auto bus = QDBusConnection::sessionBus();
    bus.connect(Name, Path, Name, u"VisibleChanged"_s, this, SLOT(setShown(bool)));
    auto *watcher = new QDBusServiceWatcher(Name, bus, QDBusServiceWatcher::WatchForUnregistration, this);
    connect(watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        setShown(false);
    });
    // The shell may start while the keyboard is already up.
    if (bus.interface() && bus.interface()->isServiceRegistered(Name)) {
        auto *reply = new QDBusPendingCallWatcher(bus.asyncCall(QDBusMessage::createMethodCall(Name, Path, Name, u"Visible"_s)), this);
        connect(reply, &QDBusPendingCallWatcher::finished, this, [this, reply] {
            const QDBusPendingReply<bool> visible = *reply;
            if (!visible.isError()) {
                setShown(visible.value());
            }
            reply->deleteLater();
        });
    }
}

bool KeyboardControl::available() const
{
    return bool(KService::serviceByStorageId(Desktop));
}

bool KeyboardControl::shown() const
{
    return m_shown;
}

void KeyboardControl::setShown(bool shown)
{
    if (m_shown != shown) {
        m_shown = shown;
        Q_EMIT shownChanged();
    }
}

void KeyboardControl::toggle()
{
    auto bus = QDBusConnection::sessionBus();
    if (bus.interface() && bus.interface()->isServiceRegistered(Name)) {
        bus.asyncCall(QDBusMessage::createMethodCall(Name, Path, Name, u"Toggle"_s));
    } else if (const KService::Ptr service = KService::serviceByStorageId(Desktop)) {
        (new KIO::ApplicationLauncherJob(service, this))->start();
    }
}
