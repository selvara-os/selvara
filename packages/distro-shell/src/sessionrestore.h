/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QString>

// Whether the windows of the session come back at the next login: the
// choice the Restart, Shut Down and Log Out question offers as "Reopen
// windows when logging back in". It is the session manager's own setting,
// in [General] loginMode of the user's ksmserverrc, so the desktop reads
// the same value from its settings and from this question.
namespace SessionRestore
{
// The user's ksmserverrc.
QString configPath();

// True when a login brings the windows of the last logout back, that is
// when loginMode is "restorePreviousLogout"; also the default of a fresh
// install, where the key is not written yet.
bool reopenWindows(const QString &path = configPath());

// Writes "restorePreviousLogout" (true) or "emptySession" (false) and
// leaves every other setting of the file as it is.
void setReopenWindows(bool reopen, const QString &path = configPath());
}
