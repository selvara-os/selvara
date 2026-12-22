// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QString>
#include <QStringList>

#include <functional>

// When the portal asks which application to use (Nightly 3, Block 1 items
// 8, 9 and 11). The portal skips its question only for web links, mail and
// folders; for a Windows program, a .deb, an AppImage or an appstream:// link
// from a browser it always asks, even when a default is set, and the
// default that Files uses (KDE's mimeapps lists) does not count. This
// answers for those: when the default for the type is an application of
// ours (selvara-store, the Windows program question, the install question,
// Preview, ...) and the portal offers it, it is chosen without a window, so
// the browser and Files do the same. Any other case is asked, in our look.
namespace ChooserPolicy
{
// A desktop id as the portal writes it ("org.kde.kate"), from one as the
// lists do ("org.kde.kate.desktop").
QString plainId(const QString &desktopId);

// The files that name the default applications, the most important first,
// for a Plasma session: for each place the KDE list before the general one
// (the freedesktop mimeapps-list spec, with the desktop "KDE" always
// assumed: the portal's environment may not name it).
QStringList listFiles(const QString &configHome, const QStringList &configDirs, const QString &dataHome, const QStringList &dataDirs);

// The first application a list gives as the default for the type
// (`[Default Applications]`), one that `exists` (is installed); empty when
// the list says none. The desktop id has no ".desktop" suffix.
QString defaultFromFile(const QString &path, const QString &contentType, const std::function<bool(const QString &)> &exists);

// The default over all lists; empty when none.
QString defaultFor(const QStringList &files, const QString &contentType, const std::function<bool(const QString &)> &exists);

// The application to answer with at once, or empty when the user is to be
// asked: `defaultId` is the default for the type, if it is one of ours (its id
// starts with `ownPrefix`). `choices` (the portal's list) is not consulted: it
// can be empty.
QString immediateChoice(const QStringList &choices, const QString &defaultId, const QString &ownPrefix);

// Applications that are not meant to open files, hidden in the question
// (they are tools of the system, listed by their desktop id).
bool isInternalTool(const QString &desktopId);

// The content type the portal names for a link: "x-scheme-handler/<scheme>".
QString contentTypeOfUri(const QString &contentType, const QString &uri);
}
