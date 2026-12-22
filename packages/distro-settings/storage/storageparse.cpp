// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "storageparse.h"

#include <KFormat>
#include <KLocalizedString>

#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>

#include <utility>

using namespace Qt::StringLiterals;

namespace
{
// The folders a disk may not be erased under, because the system or the
// person keeps what they need in them. Where removable media is mounted is not
// one of them: on this system udisks2 mounts a stick or a card at
// /media/<user>/<label> (and a distribution that mounts at /run/media uses
// that), so both are left out - with /media in this list a stick could never
// be formatted, ejected or opened from the page, which is the everyday case the
// page exists for.
const QStringList protectedPrefixes{u"/boot"_s, u"/usr"_s,  u"/var"_s, u"/etc"_s,   u"/home"_s, u"/root"_s, u"/run"_s,
                                    u"/opt"_s,  u"/srv"_s,  u"/sys"_s, u"/proc"_s,  u"/dev"_s,  u"/lib"_s,  u"/lib32"_s,
                                    u"/lib64"_s, u"/libx32"_s, u"/bin"_s, u"/sbin"_s, u"/snap"_s, u"/nix"_s,
                                    u"/live"_s};
// Where the session keeps what it mounts for the person: never the system.
const QStringList removablePrefixes{u"/run/media"_s, u"/run/user"_s, u"/run/mount"_s, u"/media"_s};

qint64 numberOf(const QJsonValue &value)
{
    if (value.isString()) {
        return value.toString().toLongLong();
    }
    return static_cast<qint64>(value.toDouble());
}

bool flagOf(const QJsonValue &value)
{
    return value.isBool() ? value.toBool() : (value.isString() ? value.toString() == u"1"_s || value.toString() == u"true"_s : value.toInt() != 0);
}

// The volumes of a disk: every descendant that has a file system.
void collect(const QJsonObject &node, QVariantList &volumes, bool &system)
{
    // Every mount point of the device, not only the first: one partition
    // can hold several places at once (a btrfs subvolume per folder), and
    // any of them may be the one the system needs.
    QStringList mounts;
    const QJsonValue mountpoints = node.value(u"mountpoints"_s);
    if (mountpoints.isArray()) {
        for (const QJsonValue &mount : mountpoints.toArray()) {
            if (!mount.isNull() && !mount.toString().isEmpty()) {
                mounts << mount.toString();
            }
        }
    } else if (!node.value(u"mountpoint"_s).isNull()) {
        const QString single = node.value(u"mountpoint"_s).toString();
        if (!single.isEmpty()) {
            mounts << single;
        }
    }
    for (const QString &mount : std::as_const(mounts)) {
        if (mount == u"[SWAP]"_s || StoragePlan::isSystemMountPoint(mount)) {
            system = true;
        }
    }
    const QString mount = mounts.isEmpty() ? QString() : mounts.first();
    const QString fstype = node.value(u"fstype"_s).toString();
    // Swap space is the system's too: a disk holding it is never erased.
    if (fstype == u"swap"_s) {
        system = true;
    }
    if (!fstype.isEmpty() && fstype != u"crypto_LUKS"_s && fstype != u"LVM2_member"_s && fstype != u"swap"_s) {
        const qint64 size = numberOf(node.value(u"size"_s));
        const qint64 used = node.value(u"fsused"_s).isNull() ? -1 : numberOf(node.value(u"fsused"_s));
        QString label = node.value(u"label"_s).toString();
        if (label.isEmpty()) {
            label = node.value(u"name"_s).toString();
        }
        volumes.append(QVariantMap{{u"name"_s, node.value(u"name"_s).toString()},
                                   {u"label"_s, label},
                                   {u"fstype"_s, fstype},
                                   {u"size"_s, size},
                                   {u"used"_s, used},
                                   {u"mountpoint"_s, mount},
                                   {u"mounted"_s, !mount.isEmpty()},
                                   {u"protected"_s, StoragePlan::isProtectedMountPoint(mount)}});
    }
    for (const QJsonValue &child : node.value(u"children"_s).toArray()) {
        collect(child.toObject(), volumes, system);
    }
}
}

bool StoragePlan::isSystemMountPoint(const QString &mountpoint)
{
    // Swap has no mount point at all: lsblk prints a marker for it.
    if (mountpoint == u"[SWAP]"_s) {
        return true;
    }
    const QString path = QDir::cleanPath(mountpoint);
    return path == u"/"_s;
}

bool StoragePlan::mayActOnDrive(const QVariantMap &drive)
{
    if (drive.isEmpty() || drive.value(u"system"_s).toBool() || drive.value(u"readOnly"_s).toBool()) {
        return false;
    }
    // The flag can be missing when a caller builds the map by hand: the
    // volumes themselves are then asked.
    for (const QVariant &volume : drive.value(u"volumes"_s).toList()) {
        const QVariantMap fields = volume.toMap();
        if (fields.value(u"protected"_s).toBool() || isProtectedMountPoint(fields.value(u"mountpoint"_s).toString())) {
            return false;
        }
    }
    return true;
}

bool StoragePlan::mayFormatDrive(const QVariantMap &drive)
{
    return mayActOnDrive(drive) && !drive.value(u"optical"_s).toBool() && !drive.value(u"volumes"_s).toList().isEmpty();
}

bool StoragePlan::isProtectedMountPoint(const QString &mountpoint)
{
    if (mountpoint.isEmpty()) {
        return false;
    }
    if (isSystemMountPoint(mountpoint)) {
        return true;
    }
    const QString path = QDir::cleanPath(mountpoint);
    for (const QString &prefix : removablePrefixes) {
        if (path == prefix || path.startsWith(prefix + u'/')) {
            return false;
        }
    }
    for (const QString &prefix : protectedPrefixes) {
        if (path == prefix || path.startsWith(prefix + u'/')) {
            return true;
        }
    }
    return false;
}

QVariantList StoragePlan::parseDrives(const QByteArray &lsblkJson)
{
    QVariantList drives;
    const QJsonArray devices = QJsonDocument::fromJson(lsblkJson).object().value(u"blockdevices"_s).toArray();
    for (const QJsonValue &value : devices) {
        const QJsonObject disk = value.toObject();
        const QString type = disk.value(u"type"_s).toString();
        const QString name = disk.value(u"name"_s).toString();
        if (type != u"disk"_s && type != u"rom"_s) {
            continue;
        }
        // Compressed memory (zram) and RAM disks are memory, not a drive
        // for a person to look after (Nightly 4, item 8).
        if (name.startsWith(u"zram"_s) || name.startsWith(u"ram"_s)) {
            continue;
        }
        const qint64 size = numberOf(disk.value(u"size"_s));
        if (size <= 0) {
            continue;
        }
        QVariantList volumes;
        bool system = false;
        collect(disk, volumes, system);
        // A disk holding a folder the system needs is not the system disk,
        // but nothing on the page may act on it either.
        bool readOnly = system;
        for (const QVariant &volume : std::as_const(volumes)) {
            if (volume.toMap().value(u"protected"_s).toBool()) {
                readOnly = true;
            }
        }
        const QString model = disk.value(u"model"_s).toString().trimmed();
        const QString vendor = disk.value(u"vendor"_s).toString().trimmed();
        qint64 used = 0;
        for (const QVariant &volume : std::as_const(volumes)) {
            used += qMax<qint64>(0, volume.toMap().value(u"used"_s).toLongLong());
        }
        // The volume's own name is the main label ("SelvaraOS"); the drive's
        // model is the quiet line under it (item 8).
        QString label;
        // A volume with no label of its own carries its device name
        // (`vda1`) as label: that is not a name for a person.
        const auto ownLabel = [](const QVariant &volume) {
            const QVariantMap map = volume.toMap();
            const QString volumeLabel = map.value(u"label"_s).toString();
            return volumeLabel == map.value(u"name"_s).toString() ? QString() : volumeLabel;
        };
        for (const QVariant &volume : std::as_const(volumes)) {
            const QString volumeLabel = ownLabel(volume);
            if (!volumeLabel.isEmpty() && volume.toMap().value(u"mounted"_s).toBool()) {
                label = volumeLabel;
                break;
            }
        }
        if (label.isEmpty()) {
            for (const QVariant &volume : std::as_const(volumes)) {
                const QString volumeLabel = ownLabel(volume);
                if (!volumeLabel.isEmpty() && !volume.toMap().value(u"system"_s).toBool()) {
                    label = volumeLabel;
                    break;
                }
            }
        }
        if (label.isEmpty()) {
            label = model;
        }
        // Never the device name (`vda`, `sdb`): that stays in the details.
        if (label.isEmpty()) {
            label = type == u"rom"_s ? i18nc("@label a disc drive with no name", "%1 drive", StoragePlan::formatSize(size))
                                     : i18nc("@label a disk with no name of its own, %1 is its size", "%1 disk", StoragePlan::formatSize(size));
        }
        drives.append(QVariantMap{{u"name"_s, name},
                                  {u"title"_s, label},
                                  {u"model"_s, model},
                                  {u"size"_s, size},
                                  {u"used"_s, used},
                                  {u"removable"_s, flagOf(disk.value(u"rm"_s)) || flagOf(disk.value(u"hotplug"_s))},
                                  {u"virtual"_s, isVirtualDisk(name, model, vendor)},
                                  {u"system"_s, system},
                                  {u"readOnly"_s, readOnly},
                                  {u"optical"_s, type == u"rom"_s},
                                  {u"volumes"_s, volumes}});
    }
    // The system disk first, then by size.
    std::stable_sort(drives.begin(), drives.end(), [](const QVariant &a, const QVariant &b) {
        const bool sa = a.toMap().value(u"system"_s).toBool();
        const bool sb = b.toMap().value(u"system"_s).toBool();
        return sa != sb ? sa : a.toMap().value(u"size"_s).toLongLong() > b.toMap().value(u"size"_s).toLongLong();
    });
    return drives;
}

qint64 StoragePlan::parseHumanSize(const QString &text)
{
    static const QRegularExpression pattern(uR"(^\s*([0-9]+(?:[.,][0-9]+)?)\s*([A-Za-z]*)\s*$)"_s);
    const QRegularExpressionMatch match = pattern.match(text);
    if (!match.hasMatch()) {
        return 0;
    }
    const double number = match.captured(1).replace(u',', u'.').toDouble();
    const QString unit = match.captured(2).toLower();
    static const QHash<QString, double> factors{{u""_s, 1},      {u"bytes"_s, 1}, {u"byte"_s, 1},   {u"b"_s, 1},          {u"kb"_s, 1e3},
                                                {u"mb"_s, 1e6},  {u"gb"_s, 1e9},  {u"tb"_s, 1e12},  {u"kib"_s, 1024.0},   {u"mib"_s, 1048576.0},
                                                {u"gib"_s, 1073741824.0}, {u"tib"_s, 1099511627776.0}};
    return static_cast<qint64>(number * factors.value(unit, 1));
}

QVariantList StoragePlan::parseFlatpakList(const QByteArray &output)
{
    QVariantList apps;
    for (const QByteArray &line : output.split('\n')) {
        const QStringList cells = QString::fromUtf8(line).split(u'\t');
        if (cells.size() < 4 || cells.at(0).trimmed().isEmpty()) {
            continue;
        }
        apps.append(QVariantMap{{u"kind"_s, u"flatpak"_s},
                                {u"id"_s, cells.at(0).trimmed()},
                                {u"name"_s, cells.at(1).trimmed().isEmpty() ? cells.at(0).trimmed() : cells.at(1).trimmed()},
                                {u"appSize"_s, parseHumanSize(cells.at(2))},
                                {u"installation"_s, cells.at(3).trimmed()},
                                {u"origin"_s, cells.value(4).trimmed()}});
    }
    return apps;
}

QVariantList StoragePlan::parseDebApps(const QByteArray &packages, const QByteArray &owners, const QByteArray &appstream)
{
    // What each program owns, and where its app entry is: "pkg1, pkg2:amd64:
    // /usr/share/applications/x.desktop" lists the owners of one entry.
    QHash<QString, QString> desktopOf;
    for (const QByteArray &line : owners.split('\n')) {
        const int colon = line.indexOf(": /");
        if (colon <= 0) {
            continue;
        }
        const QString desktop = QString::fromUtf8(line.mid(colon + 2)).trimmed();
        for (QString part : QString::fromUtf8(line.left(colon)).split(u", "_s)) {
            part = part.section(u':', 0, 0).trimmed();
            if (!part.isEmpty()) {
                desktopOf.insert(part, desktop);
            }
        }
    }
    // The programs of the apps the Store offers.
    QSet<QString> inStore;
    for (const QByteArray &line : appstream.split('\n')) {
        const int colon = line.indexOf(": /");
        if (colon <= 0) {
            continue;
        }
        for (QString part : QString::fromUtf8(line.left(colon)).split(u", "_s)) {
            part = part.section(u':', 0, 0).trimmed();
            if (!part.isEmpty()) {
                inStore.insert(part);
            }
        }
    }
    QVariantList apps;
    for (const QByteArray &line : packages.split('\n')) {
        const QStringList cells = QString::fromUtf8(line).split(u'\t');
        if (cells.size() < 2 || !desktopOf.contains(cells.at(0))) {
            continue;
        }
        const QString package = cells.at(0);
        const QString desktop = desktopOf.value(package);
        const QString desktopId = QFileInfo(desktop).completeBaseName();
        QStringList ids{package};
        if (!desktopId.isEmpty() && desktopId != package) {
            ids.prepend(desktopId);
        }
        apps.append(QVariantMap{{u"kind"_s, u"deb"_s},
                                {u"id"_s, package},
                                {u"name"_s, package},
                                {u"appSize"_s, cells.at(1).toLongLong() * 1024},
                                {u"summary"_s, cells.value(2)},
                                {u"fromStore"_s, inStore.contains(package)},
                                {u"desktopPath"_s, desktop},
                                {u"desktopId"_s, desktopId},
                                {u"ids"_s, ids},
                                {u"removable"_s, deletablePackage(package)}});
    }
    return apps;
}

QVariantMap StoragePlan::parseDesktopEntry(const QByteArray &contents)
{
    QVariantMap entry{{u"type"_s, u"Application"_s}};
    for (const QByteArray &raw : contents.split('\n')) {
        const QString line = QString::fromUtf8(raw).trimmed();
        if (line.isEmpty() || line.startsWith(u'#')) {
            continue;
        }
        const int equals = line.indexOf(u'=');
        if (equals <= 0) {
            continue;
        }
        const QString key = line.left(equals);
        const QString value = line.mid(equals + 1).trimmed();
        // Only the plain names: Name[it] is the same app named in one language.
        if (key == u"Name"_s) {
            entry.insert(u"name"_s, value);
        } else if (key == u"Icon"_s) {
            entry.insert(u"icon"_s, value);
        } else if (key == u"Exec"_s) {
            entry.insert(u"exec"_s, value);
            entry.insert(u"program"_s, execProgram(value));
        } else if (key == u"Type"_s) {
            entry.insert(u"type"_s, value);
        } else if (key == u"NoDisplay"_s) {
            entry.insert(u"hidden"_s, value.compare(u"true"_s, Qt::CaseInsensitive) == 0);
        } else if (key == u"Hidden"_s && value.compare(u"true"_s, Qt::CaseInsensitive) == 0) {
            entry.insert(u"hidden"_s, true);
        }
    }
    if (!entry.contains(u"program"_s)) {
        entry.insert(u"program"_s, QString());
    }
    return entry;
}

QString StoragePlan::execProgram(const QString &exec)
{
    QStringList words = QProcess::splitCommand(exec.trimmed());
    // "env A=B prog" starts prog with a variable set.
    while (!words.isEmpty() && (words.first() == u"env"_s || words.first().contains(u'='))) {
        words.removeFirst();
    }
    if (words.isEmpty()) {
        return {};
    }
    QString program = words.first();
    // A field code of the launcher is never part of the file name.
    static const QRegularExpression fieldCode(uR"( ?%[a-zA-Z])"_s);
    program.remove(fieldCode).remove(u'"').remove(u'\'');
    return program.trimmed();
}

QString StoragePlan::kindOfProgram(const QString &path)
{
    const QString program = path.trimmed();
    if (program.isEmpty()) {
        return {};
    }
    if (program == u"flatpak"_s || program.contains(u"/flatpak/exports/"_s)) {
        return u"flatpak"_s;
    }
    // A plain name is looked up in the folders of the system.
    if (!program.startsWith(u'/')) {
        return u"system"_s;
    }
    if (program.endsWith(u".AppImage"_s, Qt::CaseInsensitive)) {
        return u"appimage"_s;
    }
    static const QStringList systemDirs{u"/usr/"_s, u"/bin/"_s, u"/sbin/"_s, u"/lib/"_s, u"/lib32/"_s, u"/lib64/"_s, u"/libexec/"_s,
                                       u"/snap/"_s, u"/var/"_s, u"/etc/"_s, u"/nix/"_s, u"/run/"_s};
    for (const QString &dir : systemDirs) {
        if (program.startsWith(dir)) {
            return u"system"_s;
        }
    }
    // /opt and the folders of the person hold apps unpacked from an archive.
    if (program.startsWith(u"/opt/"_s) || program.startsWith(u"/home/"_s) || program.startsWith(u"/root/"_s) || program.startsWith(u"/srv/"_s)) {
        return u"archive"_s;
    }
    return {};
}

QString StoragePlan::installRoot(const QString &programPath, const QString &home)
{
    const QString program = QDir::cleanPath(programPath);
    if (program.isEmpty()) {
        return {};
    }
    // A single-file app is its own folder.
    if (program.endsWith(u".AppImage"_s, Qt::CaseInsensitive)) {
        return program;
    }
    const QString root = QDir::cleanPath(home);
    static const QStringList appRoots{u"/Applications"_s, u"/Apps"_s, u"/.local/opt"_s, u"/opt"_s};
    for (const QString &suffix : appRoots) {
        const QString prefix = root + suffix + u'/';
        if (program.startsWith(prefix)) {
            const QString name = program.mid(prefix.size()).section(u'/', 0, 0);
            return name.isEmpty() ? program : prefix + name;
        }
    }
    // The program sits right in ~/.local/bin: the app is that one file.
    if (program.startsWith(root + u"/.local/bin/"_s)) {
        return program;
    }
    if (!program.startsWith(root + u'/')) {
        // Outside the person's folders: /opt/<name> is the app's folder.
        if (program.startsWith(u"/opt/"_s)) {
            const QString name = program.mid(5).section(u'/', 0, 0);
            return name.isEmpty() ? program : u"/opt/"_s + name;
        }
        return program;
    }
    // The folder of its own, unless that folder is the home or one of the
    // folders the person keeps their own files in.
    const QString parent = QFileInfo(program).absolutePath();
    static const QStringList personal{u"Desktop"_s, u"Documents"_s, u"Downloads"_s, u"Music"_s, u"Pictures"_s, u"Videos"_s, u"Templates"_s,
                                      u"Public"_s, u".local"_s, u".local/share"_s, u".config"_s, u".cache"_s, u".var"_s, u".config/autostart"_s};
    if (parent == root) {
        return program;
    }
    for (const QString &folder : personal) {
        if (parent == root + u'/' + folder) {
            return program;
        }
    }
    return parent;
}

QVariantList StoragePlan::appFolders(const QString &home, const QString &kind, const QStringList &ids)
{
    QVariantList folders;
    const QString root = QDir::cleanPath(home);
    // A plain name only: never a path, never the home folder itself.
    auto usable = [](const QString &id) {
        return !id.isEmpty() && !id.contains(u'/') && id != u".."_s && id != u"..."_s && !id.startsWith(u'.');
    };
    if (kind == u"flatpak"_s) {
        for (const QString &id : ids) {
            if (!usable(id)) {
                continue;
            }
            const QString base = root + u"/.var/app/"_s + id;
            // The data folder holds the cache folder inside it.
            folders.append(QVariantMap{{u"path"_s, base}, {u"part"_s, u"data"_s}, {u"nested"_s, true}, {u"clearable"_s, false}});
            folders.append(QVariantMap{{u"path"_s, QString(base + u"/cache"_s)}, {u"part"_s, u"cache"_s}, {u"nested"_s, false}, {u"clearable"_s, true}});
        }
        return folders;
    }
    if (kind != u"deb"_s && kind != u"appimage"_s && kind != u"archive"_s) {
        return folders;
    }
    QSet<QString> seen;
    for (const QString &id : ids) {
        if (!usable(id) || seen.contains(id)) {
            continue;
        }
        seen.insert(id);
        folders.append(QVariantMap{{u"path"_s, QString(root + u"/.config/"_s + id)}, {u"part"_s, u"data"_s}, {u"nested"_s, false}, {u"clearable"_s, false}});
        folders.append(QVariantMap{{u"path"_s, QString(root + u"/.cache/"_s + id)}, {u"part"_s, u"cache"_s}, {u"nested"_s, false}, {u"clearable"_s, true}});
    }
    return folders;
}

QVariantList StoragePlan::sortApps(QVariantList apps)
{
    for (QVariant &value : apps) {
        QVariantMap app = value.toMap();
        const qint64 total = app.value(u"appSize"_s).toLongLong() + app.value(u"dataSize"_s).toLongLong() + app.value(u"cacheSize"_s).toLongLong();
        app.insert(u"total"_s, total);
        value = app;
    }
    std::stable_sort(apps.begin(), apps.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap first = a.toMap();
        const QVariantMap second = b.toMap();
        const qint64 left = first.value(u"total"_s).toLongLong();
        const qint64 right = second.value(u"total"_s).toLongLong();
        if (left != right) {
            return left > right;
        }
        return first.value(u"name"_s).toString().compare(second.value(u"name"_s).toString(), Qt::CaseInsensitive) < 0;
    });
    return apps;
}

bool StoragePlan::matchesSearch(const QVariantMap &app, const QString &query)
{
    const QString needle = query.trimmed();
    if (needle.isEmpty()) {
        return true;
    }
    for (const QString &field : {u"name"_s, u"id"_s, u"kindText"_s, u"origin"_s}) {
        if (app.value(field).toString().contains(needle, Qt::CaseInsensitive)) {
            return true;
        }
    }
    return false;
}

bool StoragePlan::isVirtualDisk(const QString &name, const QString &model, const QString &vendor)
{
    static const QRegularExpression names(uR"(^(vd[a-z]+|loop[0-9]+|ram[0-9]+|zram[0-9]+|fd[0-9]+|nbd[0-9]+)$)"_s);
    if (names.match(name).hasMatch()) {
        return true;
    }
    const QString text = (vendor + u' ' + model).toLower();
    for (const QString &word : {u"qemu"_s, u"vmware"_s, u"virtual"_s, u"vbox"_s, u"msft"_s, u"xen"_s, u"red hat"_s}) {
        if (text.contains(word)) {
            return true;
        }
    }
    return false;
}

bool StoragePlan::deletablePackage(const QString &name)
{
    // Our own packages and the desktop the person is using now stay.
    static const QRegularExpression keep(uR"(^(@DISTRO_ID@-.*|plasma-.*|kde-.*|kwin.*|sddm.*|systemsettings|libreoffice-core|network-manager|xorg.*|xserver.*)$)"_s);
    return !keep.match(name).hasMatch();
}

QString StoragePlan::formatSize(qint64 bytes)
{
    return KFormat().formatByteSize(static_cast<double>(bytes), 1, KFormat::MetricBinaryDialect);
}
