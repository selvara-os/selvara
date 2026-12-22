// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

// The plain reading of what the system prints, apart from the module, so a
// test can feed it sample output (Settings > Storage).
namespace StoragePlan
{
// lsblk --json --bytes --output-all style listing: one entry per whole disk
// (name, model, size, removable, virtual, system, readOnly, volumes with
// label, fstype, size, mountpoint), the disk holding "/" marked as the system
// disk and "readOnly" set on every disk the page must never act on: the
// system disk and any disk holding a folder the system or the person needs.
QVariantList parseDrives(const QByteArray &lsblkJson);

// Whether a disk may be offered any action at all: not the system disk, and
// not one holding a folder the system or the person needs.
bool mayActOnDrive(const QVariantMap &drive);

// Whether the page may offer to erase a disk: it may act on it, it is not an
// optical disc, and it has a partition to put a file system on.
bool mayFormatDrive(const QVariantMap &drive);

// Whether a mount point is the root of the system the computer booted from.
bool isSystemMountPoint(const QString &mountpoint);

// Whether a mount point holds something the system or the person cannot lose:
// the root itself, the folders the system runs from, the home folder, swap,
// and whatever else the session needs. Removable media under /run/media and
// the runtime folders under /run/user are not the system.
bool isProtectedMountPoint(const QString &mountpoint);

// "1.2 GB", "340 kB", "12 bytes" as flatpak prints sizes (C locale).
qint64 parseHumanSize(const QString &text);

// `flatpak list --columns=application,name,size,installation,origin` in the
// C locale: one map per app with id, name, size (bytes), installation
// (user/system) and origin (the source it came from, when printed).
QVariantList parseFlatpakList(const QByteArray &output);

// `dpkg-query -W -f='${Package}\t${Installed-Size}\t${binary:Summary}\n'`
// joined with the programs that own a .desktop file (`dpkg-query -S` lines
// "pkg: /usr/share/applications/x.desktop") and the programs that come with
// what the Store shows (`dpkg-query -S` over /usr/share/metainfo): one map
// per app with its size in bytes, the name of its .desktop file, whether the
// Store offers it, and whether it may be removed.
QVariantList parseDebApps(const QByteArray &packages, const QByteArray &owners, const QByteArray &appstream = {});

// A .desktop file as the launchers write it: name, icon and the program it
// starts, with the field codes (%U, %f) taken away.
QVariantMap parseDesktopEntry(const QByteArray &contents);

// "env FOO=bar /home/a/Applications/App.AppImage %U" -> the program it starts;
// empty when there is none.
QString execProgram(const QString &exec);

// What a program is: "flatpak", "appimage", "system" (installed for every
// user in the folders of the system), "archive" (an app unpacked into a
// folder of its own), or empty when the path says nothing.
QString kindOfProgram(const QString &path);

// The folder an app takes up: the folder of an app unpacked from an archive,
// or the folder of a program started from outside the folders of the system.
// Empty when that folder would be the home folder or one of its own standard
// folders: measuring those would count the person's whole home.
QString installRoot(const QString &programPath, const QString &home);

// The folders whose sizes make up an app's total. Each entry has "path",
// "part" ("data" or "cache") and "clearable": whether Clear Cache may delete
// what is inside it. ids are the names the app may keep its files under (its
// .desktop file and its program), unused for Flatpak, whose files are always
// in the folder of its id.
QVariantList appFolders(const QString &home, const QString &kind, const QStringList &ids);

// The apps with "total" filled in and the largest first.
QVariantList sortApps(QVariantList apps);

// Whether an app answers a search: its name, its id or what kind it is.
bool matchesSearch(const QVariantMap &app, const QString &query);

// Whether a disk is a virtual one SMART cannot be read from (virtio, QEMU,
// VMware, VirtualBox, Hyper-V, loop, ram, zram).
bool isVirtualDisk(const QString &name, const QString &model, const QString &vendor);

// Whether a program may be offered for removal: not ours, not the desktop.
bool deletablePackage(const QString &name);

// "1.4 GB", in the locale of the user.
QString formatSize(qint64 bytes);
}
