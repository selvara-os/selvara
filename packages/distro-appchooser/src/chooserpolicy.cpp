// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "chooserpolicy.h"

#include <QFile>
#include <QSet>
#include <QUrl>

QString ChooserPolicy::plainId(const QString &desktopId)
{
    return desktopId.endsWith(QStringLiteral(".desktop")) ? desktopId.chopped(8) : desktopId;
}

QStringList ChooserPolicy::listFiles(const QString &configHome, const QStringList &configDirs, const QString &dataHome, const QStringList &dataDirs)
{
    QStringList files;
    const auto add = [&files](const QString &dir) {
        if (!dir.isEmpty()) {
            files << dir + QStringLiteral("/kde-mimeapps.list") << dir + QStringLiteral("/mimeapps.list");
        }
    };
    add(configHome);
    for (const QString &dir : configDirs) {
        add(dir);
    }
    add(dataHome + QStringLiteral("/applications"));
    for (const QString &dir : dataDirs) {
        add(dir + QStringLiteral("/applications"));
    }
    return files;
}

QString ChooserPolicy::defaultFromFile(const QString &path, const QString &contentType, const std::function<bool(const QString &)> &exists)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    bool inDefaults = false;
    const QString key = contentType + QLatin1Char('=');
    const auto lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'));
    for (const QString &raw : lines) {
        const QString line = raw.trimmed();
        if (line.startsWith(QLatin1Char('['))) {
            inDefaults = line == QStringLiteral("[Default Applications]");
            continue;
        }
        if (!inDefaults || !line.startsWith(key)) {
            continue;
        }
        const QStringList ids = line.mid(key.size()).split(QLatin1Char(';'), Qt::SkipEmptyParts);
        for (const QString &id : ids) {
            const QString plain = plainId(id.trimmed());
            if (!plain.isEmpty() && exists(plain)) {
                return plain;
            }
        }
    }
    return {};
}

QString ChooserPolicy::defaultFor(const QStringList &files, const QString &contentType, const std::function<bool(const QString &)> &exists)
{
    if (contentType.isEmpty()) {
        return {};
    }
    for (const QString &path : files) {
        const QString id = defaultFromFile(path, contentType, exists);
        if (!id.isEmpty()) {
            return id;
        }
    }
    return {};
}

QString ChooserPolicy::immediateChoice(const QStringList &choices, const QString &defaultId, const QString &ownPrefix)
{
    // The portal's own list of handlers can be empty (it finds applications
    // through its environment's menu files, which our session does not
    // have), so the default of ours counts whether or not it is listed.
    Q_UNUSED(choices)
    const QString plain = plainId(defaultId);
    return !plain.isEmpty() && plain.startsWith(ownPrefix) ? plain : QString();
}

bool ChooserPolicy::isInternalTool(const QString &desktopId)
{
    static const QSet<QString> tools{
        QStringLiteral("btop"),
        QStringLiteral("btrfs-assistant"),
        QStringLiteral("btrfs-assistant-launcher"),
        QStringLiteral("org.kde.drkonqi.coredump.gui"),
        QStringLiteral("org.kde.plasma-systemmonitor"),
        QStringLiteral("org.kde.kinfocenter"),
        QStringLiteral("nm-connection-editor"),
    };
    return tools.contains(plainId(desktopId));
}

QString ChooserPolicy::contentTypeOfUri(const QString &contentType, const QString &uri)
{
    if (!contentType.isEmpty()) {
        return contentType;
    }
    const QUrl url(uri);
    if (url.isValid() && !url.scheme().isEmpty() && !url.isLocalFile()) {
        return QStringLiteral("x-scheme-handler/") + url.scheme();
    }
    return {};
}
