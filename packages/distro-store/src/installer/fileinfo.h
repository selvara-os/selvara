// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

// What a file the user opened is, and what it holds, read without running
// anything from it.
namespace FileInfo
{
enum class Kind {
    Unknown,
    // A .deb file.
    Deb,
    // A single-file app that runs from where it is.
    AppImage,
    // .flatpakref (a link to an app) and .flatpak (the app itself).
    FlatpakRef,
    FlatpakBundle,
    // An archive holding a ready-to-run app, its source code, or files.
    AppArchive,
    SourceArchive,
    FilesArchive,
    // Made for other Linux systems.
    Rpm,
    // A Windows program: the Windows app opener's job.
    Windows,
};

struct Info {
    Kind kind = Kind::Unknown;
    // The name the user knows it by, and its version.
    QString title;
    QString version;
    QString summary;
    // Short plain lines about what it is and what it does to the computer.
    QStringList facts;
    // The app's picture, when the file carries one.
    QByteArray icon;
    // What the app is called to Store search, for what the system cannot install.
    QString searchQuery;
    // Why this computer cannot use the file; empty when it can.
    QString blocked;

    // Deb.
    QString debName;
    QString debDesktop;
    bool debHasScripts = false;

    // AppImage and AppArchive: the embedded menu entry.
    QString desktopName;
    QString desktopIcon;
    QString desktopCategories;
    QString desktopComment;
    // AppArchive: the program inside the archive, and the folder that holds it.
    QString exePath;
    QString topDir;
    QString iconMember;
};

Kind detect(const QString &path);
Info read(const QString &path, Kind kind);

// Lower-case, letters and digits joined by hyphens: a name safe in a file name.
QString slug(const QString &text);
// "Foo-1.2.3-x86_64.AppImage" to "Foo": the app's name from its file name.
QString nameFromFile(const QString &fileName);

// Whether the file was downloaded from the internet: the download carries its
// address (the extended attribute user.xdg.origin.url), or it sits in the
// person's Downloads folder (where browsers, also through the portal, put it).
bool cameFromInternet(const QString &path, const QString &downloadsDir);

// An app of an archive that is already installed.
struct Installed {
    // The menu entry, the app's folder and its version.
    QString entry;
    QString folder;
    QString version;
};
// The app named `slugName` installed from an archive into a folder inside
// `appsDir` (the person's Applications folder), read from its menu entry in
// `applicationsDir`; empty when there is none or the entry points elsewhere.
Installed findInstalled(const QString &applicationsDir, const QString &appsDir, const QString &slugName);
// Negative when `candidate` is older than `installed`, zero when equal or
// not comparable, positive when newer.
int compareVersions(const QString &candidate, const QString &installed);

// Whether the library AppImages need to start is on this computer.
bool hasFuse();

// The value of Key= in the [Desktop Entry] group of a desktop file's text.
QString desktopValue(const QByteArray &text, const QString &key);
}
