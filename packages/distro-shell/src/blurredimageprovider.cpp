/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "blurredimageprovider.h"

#include <QImageReader>
#include <QUrl>

#include <algorithm>

namespace
{
// The picture is reduced to this fraction of its size before blurring.
constexpr int kReduction = 8;

// One pass of a box blur along rows (horizontal) or columns, on
// premultiplied ARGB32; three passes approximate a Gaussian blur.
void boxBlur(QImage &image, int radius, bool horizontal)
{
    if (radius < 1) {
        return;
    }
    const int width = image.width();
    const int height = image.height();
    const int lines = horizontal ? height : width;
    const int length = horizontal ? width : height;
    QList<QRgb> line(length);
    for (int l = 0; l < lines; ++l) {
        auto pixel = [&](int i) -> QRgb & {
            return horizontal ? reinterpret_cast<QRgb *>(image.scanLine(l))[i] : reinterpret_cast<QRgb *>(image.scanLine(i))[l];
        };
        for (int i = 0; i < length; ++i) {
            line[i] = pixel(i);
        }
        int sum[4] = {0, 0, 0, 0};
        const int window = radius * 2 + 1;
        auto add = [&](QRgb value, int sign) {
            sum[0] += sign * qAlpha(value);
            sum[1] += sign * qRed(value);
            sum[2] += sign * qGreen(value);
            sum[3] += sign * qBlue(value);
        };
        for (int i = -radius; i <= radius; ++i) {
            add(line[std::clamp(i, 0, length - 1)], 1);
        }
        for (int i = 0; i < length; ++i) {
            pixel(i) = qRgba(sum[1] / window, sum[2] / window, sum[3] / window, sum[0] / window);
            add(line[std::clamp(i - radius, 0, length - 1)], -1);
            add(line[std::clamp(i + radius + 1, 0, length - 1)], 1);
        }
    }
}
}

BlurredImageProvider::BlurredImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QString BlurredImageProvider::idFor(const QString &path, int radius)
{
    return QString::number(radius) + QLatin1Char('/') + QString::fromLatin1(QUrl::toPercentEncoding(path));
}

QImage BlurredImageProvider::blurred(const QString &path, const QSize &size, int radius)
{
    QImageReader reader(path);
    reader.setAutoTransform(true);
    QSize target = reader.size();
    if (size.isValid()) {
        target = target.scaled(size, Qt::KeepAspectRatioByExpanding);
    }
    target = QSize(std::max(1, target.width() / kReduction), std::max(1, target.height() / kReduction));
    reader.setScaledSize(target);
    QImage image = reader.read().convertToFormat(QImage::Format_ARGB32_Premultiplied);
    if (image.isNull()) {
        return {};
    }
    const int small = radius / kReduction;
    for (int pass = 0; pass < 3 && small > 0; ++pass) {
        boxBlur(image, small, true);
        boxBlur(image, small, false);
    }
    return image;
}

QImage BlurredImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const int radius = id.section(QLatin1Char('/'), 0, 0).toInt();
    const QString path = QUrl::fromPercentEncoding(id.section(QLatin1Char('/'), 1).toLatin1());
    const QImage image = blurred(path, requestedSize, radius);
    if (size) {
        *size = image.size();
    }
    return image;
}
