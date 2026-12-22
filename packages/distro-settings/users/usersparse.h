// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QColor>
#include <QString>
#include <QStringList>
#include <QVariantList>

// The plain reading and deciding of Settings > Users, apart from the
// module, so a test can feed it samples.
namespace UsersPlan
{
// The letter an initial-letter picture shows: the first letter or digit of
// the full name, else of the login name, upper case; "?" when there is none.
QString initialOf(const QString &realName, const QString &userName);

// The two ends of the gradient of an initial-letter picture, one of the
// system accents chosen from the login name, so the same person always gets
// the same colours.
QPair<QColor, QColor> colorsFor(const QString &userName);

// The members of the administrators' group ("sudo" on Debian) in the text of
// /etc/group.
QStringList adminMembers(const QByteArray &groupFile);

// Whether the person may be taken out of the administrators: false when they
// are the only one.
bool canLeaveAdmins(const QByteArray &groupFile, const QString &userName);

// The person SDDM logs in by itself: the last "User=" under "[Autologin]"
// across the configuration files, given in the order SDDM reads them (later
// files win). Empty when none.
QString autologinUser(const QList<QByteArray> &configs);

// Whether a path belongs to the Plasma avatar package's stock library.
bool isStockAvatar(const QString &path);

// The photographs of Plasma's stock avatar folder (its photos folder),
// with their file names, paths and stable picker order.
QVariantList avatarSet(const QString &folder);

// A chooser may apply only an image that was listed by avatarSet().
bool isAvatarInSet(const QString &path, const QVariantList &avatars);

// The full name, cleaned for AccountsService: line breaks and colons (the
// separator of /etc/passwd) become spaces, spaces at the ends go, 128 letters
// at most. Empty when nothing is left.
QString cleanRealName(const QString &text);

// Whether any disk is encrypted: a line that is not a comment in the text of
// /etc/crypttab.
bool hasEncryptedDisk(const QByteArray &crypttab);

// "Use this computer without a password": the lock screen settings of
// kscreenlocker 6.3 ([Daemon] Autolock, LockOnResume, RequirePassword in
// kscreenlockerrc, from its kscreenlockersettings.kcfg) are turned off, and
// what they were is kept in a state file so that turning the option off
// brings them back. The account's password is never touched.
// True when the state file says the option is on.
bool noPasswordActive(const QString &stateFile);

// Turns the lock settings off. Keeps in the state file the previous value of
// each key (or that it was not set) and whether automatic login was on.
// Does nothing, and returns true, when already on. False if a file could not
// be written.
bool enableNoPassword(const QString &lockerrc, const QString &stateFile, bool autoLoginWasOn);

// Puts the lock settings back as the state file recorded and removes it.
// Returns whether automatic login was on before the option was turned on
// (true when there is no state file, so nothing else is switched off).
bool disableNoPassword(const QString &lockerrc, const QString &stateFile, bool *autoLoginBefore = nullptr);

// The text of a helper's failure for a person: from the exit status of the
// password helper (0 changed, 2 wrong current, 3 refused with a reason).
QString passwordProblem(int exitCode, const QByteArray &reason);
}
