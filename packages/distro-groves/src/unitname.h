/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

namespace UnitName
{
// True for the units an app runs in: app-*.scope and app-*.service, the
// names KIO, Flatpak and the systemd desktop convention give them. Units of
// the desktop itself (session.slice) and of the system never match.
bool isApp(const QString &unit);

// The application id of an app unit, unescaped: "org.kde.dolphin" for
// app-org.kde.dolphin@<uuid>.service (KIO), app-flatpak-org.mozilla.firefox-1234.scope
// (Flatpak) and app-gnome-org.gnome.Maps-5678.scope (with a launcher).
// Empty when the name is not an app unit.
QString appId(const QString &unit);

// True for the units Flatpak starts (app-flatpak-<id>-<pid>.scope).
bool isFlatpak(const QString &unit);

// "\x2d" back to "-", as systemd and KIO escape unit names.
QString unescape(QStringView escaped);
}
