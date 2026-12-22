// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QList>
#include <QString>
#include <QStringList>

namespace Migration
{

// A disk that is open for reading, as the disk service reports it.
struct OpenDisk {
    QString mountPoint;
    QString device;
    QString uuid;
    QString type;
    QString label;
    qint64 size = 0;
};

struct SourceUser {
    QString name;
    QString home;
    // False when the folder belongs to an account this one cannot read.
    bool readable = true;
};

struct SourceSystem {
    QString name;
    QString root;
    QString device;
    QString diskLabel;
    qint64 diskSize = 0;
    QList<SourceUser> users;
    // The disk that should hold the users' files but was not found.
    bool homeMissing = false;
};

struct FolderItem {
    QString key;
    QString path;
};

enum class BrowserFamily {
    Firefox,
    Chromium,
};

struct BrowserItem {
    QString id;
    BrowserFamily family = BrowserFamily::Firefox;
    // "Firefox", "Google Chrome", "Brave" ...
    QString app;
    QString profileName;
    QString path;
    int bookmarks = 0;
    int passwords = 0;
    // Chromium-family passwords cannot be read on another system.
    bool passwordsMovable = false;
    // Names of the extensions that were installed by the user.
    QStringList extensions;
};

struct FlatpakApp {
    QString id;
    QString name;
};

struct NativeApp {
    // The name on the other system.
    QString name;
    // What it becomes here, empty when there is no equivalent.
    QString debian;
    QString flatpak;
    // Why nothing is offered: "present", "browser" or "none".
    QString reason;
};

// The systems found on the open disks: every folder with an os-release
// file, the disk's top level and, on Btrfs, the subvolumes below it.
QList<SourceSystem> findSystems(const QList<OpenDisk> &disks);

// "Ubuntu 24.04 LTS" from the os-release file of ROOT; empty if none.
QString systemName(const QString &root);

// The usual folders of a user's home, from its user-dirs file, with
// English names as the fallback. Only folders that exist and hold files.
QList<FolderItem> homeFolders(const QString &home);

QList<BrowserItem> browserProfiles(const QString &home);

// Apps that came as Flatpaks on the other system and are not here.
QList<FlatpakApp> flatpakApps(const QString &root, const QString &home, const QStringList &installedHere);

// Programs with a launcher that the person installed on purpose, on a
// system whose list of programs can be read (Debian, Ubuntu, Mint, Arch).
// Empty when the format is unknown; UNREADABLE tells that apart.
QList<NativeApp> nativeApps(const QString &root, bool *unreadable);

// The Wi-Fi folder of the other system exists (its content needs a
// password to be read).
bool hasWifiFolder(const QString &root);

}
