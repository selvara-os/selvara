// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "diskscan.h"

#include <KLocalizedString>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusReply>

namespace Migration
{

namespace
{

using Interfaces = QMap<QString, QVariantMap>;
using Objects = QMap<QDBusObjectPath, Interfaces>;

const QString service = QStringLiteral("org.freedesktop.UDisks2");
constexpr int mountTimeout = 180000;

QString bytesToPath(const QVariant &value)
{
    const QByteArray bytes = value.toByteArray();
    return QString::fromUtf8(bytes.constData());
}

QStringList mountPointsOf(const QVariant &value)
{
    QStringList result;
    if (value.metaType() == QMetaType::fromType<QByteArrayList>()) {
        for (const QByteArray &bytes : value.value<QByteArrayList>()) {
            result.append(QString::fromUtf8(bytes.constData()));
        }
        return result;
    }
    // aay arrives as a list of byte arrays.
    const QDBusArgument argument = value.value<QDBusArgument>();
    if (argument.currentType() == QDBusArgument::ArrayType) {
        argument.beginArray();
        while (!argument.atEnd()) {
            QByteArray bytes;
            argument >> bytes;
            result.append(QString::fromUtf8(bytes.constData()));
        }
        argument.endArray();
    }
    return result;
}

bool belongsToThisSystem(const QStringList &mountPoints)
{
    for (const QString &point : mountPoints) {
        if (!point.startsWith(u"/run/media/") && !point.startsWith(u"/media/") && !point.startsWith(u"/mnt/")) {
            return true;
        }
    }
    return false;
}

QString mountOptions(const QString &type)
{
    // The disk is never written to: a journal that was not closed is not
    // replayed either.
    if (type.startsWith(u"ext")) {
        return QStringLiteral("ro,noload");
    }
    if (type == u"xfs") {
        return QStringLiteral("ro,norecovery");
    }
    return QStringLiteral("ro");
}

QString explain(const QString &error)
{
    if (error.contains(u"NotAuthorized") || error.contains(u"Authorization")) {
        return i18nc("@info", "You did not allow reading this disk.");
    }
    return i18nc("@info", "This disk could not be opened. It may be damaged or still in use by another system that was not shut down properly.");
}

}

DiskScan openDisks()
{
    DiskScan scan;
    qDBusRegisterMetaType<Interfaces>();
    qDBusRegisterMetaType<Objects>();
    QDBusConnection bus = QDBusConnection::systemBus();
    QDBusMessage call = QDBusMessage::createMethodCall(service, QStringLiteral("/org/freedesktop/UDisks2"), QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                                                       QStringLiteral("GetManagedObjects"));
    const QDBusMessage reply = bus.call(call, QDBus::Block, 30000);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        scan.unavailable = true;
        return scan;
    }
    Objects objects;
    reply.arguments().first().value<QDBusArgument>() >> objects;

    for (auto it = objects.cbegin(); it != objects.cend(); ++it) {
        const Interfaces &interfaces = it.value();
        if (!interfaces.contains(QStringLiteral("org.freedesktop.UDisks2.Block"))) {
            continue;
        }
        const QVariantMap block = interfaces.value(QStringLiteral("org.freedesktop.UDisks2.Block"));
        const QString type = block.value(QStringLiteral("IdType")).toString();
        if (block.value(QStringLiteral("HintIgnore")).toBool()) {
            continue;
        }
        if (type == u"crypto_LUKS") {
            ++scan.locked;
            continue;
        }
        if (!interfaces.contains(QStringLiteral("org.freedesktop.UDisks2.Filesystem"))) {
            continue;
        }
        static const QStringList readable = {QStringLiteral("ext2"), QStringLiteral("ext3"), QStringLiteral("ext4"), QStringLiteral("btrfs"), QStringLiteral("xfs"),
                                             QStringLiteral("f2fs")};
        if (!readable.contains(type)) {
            continue;
        }
        const QStringList mounts = mountPointsOf(interfaces.value(QStringLiteral("org.freedesktop.UDisks2.Filesystem")).value(QStringLiteral("MountPoints")));
        if (belongsToThisSystem(mounts)) {
            continue;
        }
        OpenDisk disk;
        disk.device = bytesToPath(block.value(QStringLiteral("Device")));
        disk.uuid = block.value(QStringLiteral("IdUUID")).toString();
        disk.label = block.value(QStringLiteral("IdLabel")).toString();
        disk.type = type;
        disk.size = block.value(QStringLiteral("Size")).toLongLong();
        if (!mounts.isEmpty()) {
            disk.mountPoint = mounts.first();
        } else {
            QDBusMessage mount = QDBusMessage::createMethodCall(service, it.key().path(), QStringLiteral("org.freedesktop.UDisks2.Filesystem"), QStringLiteral("Mount"));
            mount << QVariant::fromValue(QVariantMap{{QStringLiteral("options"), mountOptions(type)}});
            const QDBusMessage result = bus.call(mount, QDBus::Block, mountTimeout);
            if (result.type() != QDBusMessage::ReplyMessage || result.arguments().isEmpty()) {
                if (result.errorName().endsWith(u"AlreadyMounted")) {
                    continue;
                }
                scan.failures.append(explain(result.errorName() + u' ' + result.errorMessage()));
                continue;
            }
            disk.mountPoint = result.arguments().first().toString();
            scan.openedByUs.append(it.key().path());
        }
        scan.disks.append(disk);
    }
    return scan;
}

void closeDisks(const QStringList &objectPaths)
{
    for (const QString &path : objectPaths) {
        QDBusMessage call = QDBusMessage::createMethodCall(service, path, QStringLiteral("org.freedesktop.UDisks2.Filesystem"), QStringLiteral("Unmount"));
        call << QVariant::fromValue(QVariantMap());
        QDBusConnection::systemBus().call(call, QDBus::Block, 30000);
    }
}

}
