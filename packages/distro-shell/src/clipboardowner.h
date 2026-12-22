/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QByteArray>
#include <QList>
#include <QString>

// Takes the Wayland clipboard selection through the data-control protocol,
// whether or not the shell has keyboard focus. KSystemClipboard::setMimeData
// uses the focus-bound data device while the shell is focused, and KWin
// ignores that request when no input event backs it: the stored copy would
// not be offered when the application that owned the selection closes.
namespace ClipboardOwner
{
struct Format {
    QString mime;
    QByteArray data;
};

// Makes this process the owner of the selection, offering every format.
// False when there is no Wayland session or no data-control manager.
bool offer(const QList<Format> &formats);

// True while this process still owns the selection it offered.
bool active();

// What this process offers as the selection in this format, empty when it
// owns no selection or does not offer it. Reading it through the clipboard
// would make this thread wait for itself.
QByteArray data(const QString &mime);

// Empties the selection if this process owns it.
void clear();
}
