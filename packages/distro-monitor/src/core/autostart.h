// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QString>
#include <QStringList>

namespace Monitor
{
struct StartupEntry {
    QString file; // the file name, "name.desktop"
    QString path; // the file that decides, the user's one if there is one
    QString name;
    QString comment;
    QString icon;
    bool enabled = true;
    bool own = false; // added by the user, not shipped with the system
};
// The applications that open at sign-in: the autostart folders of the XDG
// specification, the same files Settings > Login Items edits. directories
// are in order of precedence, the user's first. Entries meant for other
// desktops and hidden system parts are left out.
QList<StartupEntry> readStartupEntries(const QStringList &directories, const QString &desktop, const QString &locale);
// Turns an entry on or off by writing the user's copy of it.
bool setStartupEnabled(const StartupEntry &entry, const QString &userDirectory, bool enabled);
}
