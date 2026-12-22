/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QDBusPendingCall>
#include <QString>

// The calls to the user's systemd manager on the session bus
// (org.freedesktop.systemd1(5), systemd 257).
namespace Systemd
{
// The unit's ControlGroup, or empty with the reason in *error ("unknown"
// when the unit is not loaded).
QString controlGroup(const QString &unit, QString *error);

// ManagedOOMPreference of the unit ("none", "avoid", "omit").
QString oomPreference(const QString &unit);

// Manager.FreezeUnit and Manager.ThawUnit; the reply comes when the kernel
// reports the cgroup frozen or thawed.
QDBusPendingCall freeze(const QString &unit);
QDBusPendingCall thaw(const QString &unit);
// The same, waiting for the answer (for leaving and recovering).
bool thawNow(const QString &unit, QString *error);

// Manager.SetUnitProperties(unit, runtime, [ManagedOOMPreference]).
QDBusPendingCall setOomPreference(const QString &unit, const QString &preference);
}
