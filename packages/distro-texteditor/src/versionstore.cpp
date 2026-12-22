// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "versionstore.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QStandardPaths>

namespace
{
constexpr int MaxVersions = 50;

QString baseDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/@DISTRO_ID@/text-editor");
}
}

QString VersionStore::draftsDir()
{
    const QString dir = baseDir() + QStringLiteral("/drafts");
    QDir().mkpath(dir);
    return dir;
}

QString VersionStore::versionsDir(const QUrl &file)
{
    const QByteArray id = QCryptographicHash::hash(file.toString().toUtf8(), QCryptographicHash::Sha1).toHex();
    return baseDir() + QStringLiteral("/versions/") + QString::fromLatin1(id);
}

void VersionStore::keep(const QUrl &file, const QByteArray &previous)
{
    if (!file.isLocalFile() || previous.isEmpty()) {
        return;
    }
    const QString dir = versionsDir(file);
    QDir().mkpath(dir);
    QFile out(dir + QLatin1Char('/') + QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")));
    if (out.open(QIODevice::WriteOnly)) {
        out.write(previous);
        out.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    }
    QDir versions(dir);
    const QStringList all = versions.entryList(QDir::Files, QDir::Name);
    for (qsizetype i = 0; i + MaxVersions < all.size(); ++i) {
        versions.remove(all.at(i));
    }
}

QList<VersionStore::Version> VersionStore::versions(const QUrl &file)
{
    QList<Version> result;
    QDir dir(versionsDir(file));
    const QStringList all = dir.entryList(QDir::Files, QDir::Name | QDir::Reversed);
    for (const QString &name : all) {
        result.append({dir.filePath(name), QDateTime::fromString(name, QStringLiteral("yyyyMMdd-HHmmss-zzz"))});
    }
    return result;
}
