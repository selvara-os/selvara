/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

// "Open at Login" of an application in the dock's menu (ADR-0438): the
// applications Settings lists under Login Items are the desktop entries in
// the user's autostart folder, so turning it on copies the application's
// entry there and turning it off removes that copy. An entry that exists
// but is marked Hidden (how Login Items switches a system one off) counts
// as off, and turning it on shows it again.
namespace Autostart
{
// ~/.config/autostart.
QString directory();
bool isEnabled(const QString &directory, const QString &desktopId);
// entryPath is the application's own desktop entry, copied when there is
// no entry in the folder yet. False when nothing could be written.
bool setEnabled(const QString &directory, const QString &desktopId, const QString &entryPath, bool enabled);
}
