// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QFile>

// The Safe Graphics start (the boot menu entry and the recovery menu's
// "Start the desktop with Safe Graphics") runs the kernel with "nomodeset"
// and shows a plain X11 desktop. It is a repair session: the Welcome app and
// the "What's new" screen, which start at login, must not open in it. They
// keep waiting for the next normal start, nothing is marked as seen.
namespace SafeGraphics
{
// Whether a kernel command line (/proc/cmdline) has the word "nomodeset".
inline bool inCommandLine(const QByteArray &commandLine)
{
    const auto words = commandLine.simplified().split(' ');
    return words.contains("nomodeset");
}

inline bool active()
{
    QFile file(QStringLiteral("/proc/cmdline"));
    return file.open(QIODevice::ReadOnly) && inCommandLine(file.readAll());
}
}
