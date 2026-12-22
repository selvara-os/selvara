/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "roundedimageprovider.h"

#include <QImageReader>
#include <QPainter>
#include <QPainterPath>
#include <QUrl>

#include <algorithm>

namespace
{
// The side of the picture when the Image does not say.
constexpr int defaultSide = 128;
}

RoundedImageProvider::RoundedImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QString RoundedImageProvider::idFor(const QString &path, int radius, int shownSize)
{
    return QString::number(radius) + QLatin1Char('/') + QString::number(shownSize) + QLatin1Char('/') + QString::fromLatin1(QUrl::toPercentEncoding(path));
}

QImage RoundedImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const QStringList parts = id.split(QLatin1Char('/'));
    if (parts.size() < 3) {
        return {};
    }
    bool radiusOk = false;
    bool shownOk = false;
    const int radius = parts.at(0).toInt(&radiusOk);
    const int shown = parts.at(1).toInt(&shownOk);
    if (!radiusOk || !shownOk || shown < 1) {
        return {};
    }
    const QString path = QUrl::fromPercentEncoding(parts.mid(2).join(QLatin1Char('/')).toLatin1());
    const int side = requestedSize.width() > 0 ? requestedSize.width() : defaultSide;
    const QImage image = rounded(path, side, qreal(radius) * side / shown);
    if (size && !image.isNull()) {
        *size = image.size();
    }
    return image;
}

QImage RoundedImageProvider::rounded(const QString &path, int side, qreal radius)
{
    if (side < 1) {
        return {};
    }
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize own = reader.size();
    if (own.isValid()) {
        // Decoded at the size that covers the square: the cut is made below.
        reader.setScaledSize(own.scaled(QSize(side, side), Qt::KeepAspectRatioByExpanding));
    }
    const QImage source = reader.read();
    if (source.isNull()) {
        return {};
    }
    QImage result(side, side, QImage::Format_ARGB32_Premultiplied);
    result.fill(Qt::transparent);
    QPainter painter(&result);
    painter.setRenderHints(QPainter::Antialiasing | QPainter::SmoothPixmapTransform);
    QPainterPath shape;
    shape.addRoundedRect(QRectF(0, 0, side, side), radius, radius);
    painter.setClipPath(shape);
    const QSize covered = source.size().scaled(QSize(side, side), Qt::KeepAspectRatioByExpanding);
    painter.drawImage(QRectF((side - covered.width()) / 2.0, (side - covered.height()) / 2.0, covered.width(), covered.height()), source);
    return result;
}
