/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "unresponsivewindows.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

UnresponsiveWindows::UnresponsiveWindows(QObject *parent)
    : QObject(parent)
{
}

void UnresponsiveWindows::start()
{
    auto bus = QDBusConnection::sessionBus();
    bus.registerObject(u"/Unresponsive"_s, this, QDBusConnection::ExportScriptableSlots);

    const QString script = QStandardPaths::locate(QStandardPaths::GenericDataLocation, u"kwin/scripts/@DISTRO_ID@-unresponsive/contents/code/main.js"_s);
    if (script.isEmpty()) {
        qInfo("unresponsive: the KWin script is not installed, \"Not responding\" is not shown");
        return;
    }
    // Asynchronous: KWin may be busy while the session starts. The script is
    // loaded as a transient one: it is gone with KWin and the shell loads it
    // again at each start.
    QDBusMessage load = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Scripting"_s, u"org.kde.kwin.Scripting"_s, u"loadScript"_s);
    load.setArguments({script, u"@DISTRO_ID@-unresponsive"_s});
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(load, 5000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        const QDBusPendingReply<int> id = *call;
        if (id.isError() || id.value() < 0) {
            qWarning("unresponsive: KWin did not load the script: %s", qPrintable(id.error().message()));
            return;
        }
        QDBusMessage run = QDBusMessage::createMethodCall(u"org.kde.KWin"_s, u"/Scripting/Script%1"_s.arg(id.value()), u"org.kde.kwin.Script"_s, u"run"_s);
        QDBusConnection::sessionBus().asyncCall(run);
        qInfo("unresponsive: KWin script %d running", id.value());
    });
}

bool UnresponsiveWindows::isUnresponsive(int pid) const
{
    for (auto it = m_windows.cbegin(); it != m_windows.cend(); ++it) {
        if (it.value() == pid) {
            return true;
        }
    }
    return false;
}

void UnresponsiveWindows::report(const QString &windowId, int pid, bool unresponsive)
{
    set(windowId, pid, unresponsive);
}

void UnresponsiveWindows::set(const QString &windowId, int pid, bool unresponsive)
{
    const bool had = m_windows.contains(windowId);
    if (unresponsive && pid > 0) {
        m_windows.insert(windowId, pid);
    } else {
        m_windows.remove(windowId);
    }
    if (had != m_windows.contains(windowId)) {
        Q_EMIT changed();
    }
}
