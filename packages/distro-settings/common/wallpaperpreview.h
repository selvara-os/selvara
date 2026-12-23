// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QDir>
#include <QFileInfo>
#include <QRegularExpression>
#include <QString>
#include <QUrl>

#include <limits>

// The smallest image of a wallpaper package variant, or the file itself.
inline QUrl smallImage(const QString &wallpaper, bool dark)
{
    using namespace Qt::StringLiterals;
    if (QFileInfo(wallpaper).isFile()) {
        return QUrl::fromLocalFile(wallpaper);
    }
    static const QRegularExpression sizeName(u"^(\\d+)x(\\d+)\\.(png|jpg|jpeg|webp)$"_s);
    for (const QString &variant : dark ? QStringList{u"images_dark"_s, u"images"_s} : QStringList{u"images"_s}) {
        const QString directory = wallpaper + u"/contents/"_s + variant;
        QString best;
        qint64 bestArea = std::numeric_limits<qint64>::max();
        const auto entries = QDir(directory).entryList(QDir::Files, QDir::Name);
        for (const QString &entry : entries) {
            const auto match = sizeName.match(entry);
            const qint64 area = match.hasMatch() ? match.captured(1).toLongLong() * match.captured(2).toLongLong() : 0;
            if (match.hasMatch() && area < bestArea) {
                bestArea = area;
                best = directory + u'/' + entry;
            }
        }
        if (!best.isEmpty()) {
            return QUrl::fromLocalFile(best);
        }
    }
    return {};
}
