/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "artworkaccent.h"

#include <QImageReader>
#include <QPointer>
#include <QThreadPool>

#include <array>
#include <cmath>

namespace
{
// The picture is read at most this large: enough for a colour, cheap.
constexpr int sampleSize = 48;
// Hues in buckets of 15 degrees.
constexpr int hueBuckets = 24;
// A pixel counts as coloured from these, in HSV.
constexpr qreal pixelSaturation = 0.22;
constexpr qreal pixelValue = 0.16;
// Coloured pixels must cover this share of the picture.
constexpr qreal colouredShare = 0.03;
// What a colour of the cover that is too dull or too dark is brought to, and
// how pale it may become on the way.
constexpr float livelySaturation = 0.5F;
constexpr float palestLightness = 0.74F;
// Below this the cover is grey: no hue of it would be true.
constexpr float greySaturation = 0.12F;

qreal channel(qreal c)
{
    return c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
}
}

ArtworkAccent::ArtworkAccent(QObject *parent)
    : QObject(parent)
{
}

QUrl ArtworkAccent::source() const
{
    return m_source;
}

void ArtworkAccent::setSource(const QUrl &source)
{
    if (m_source == source) {
        return;
    }
    m_source = source;
    Q_EMIT sourceChanged();
    const quint64 generation = ++m_generation;
    if (!source.isLocalFile()) {
        setResult(std::nullopt);
        return;
    }
    const QString path = source.toLocalFile();
    QPointer<ArtworkAccent> self(this);
    QThreadPool::globalInstance()->start([self, path, generation] {
        const std::optional<QColor> color = fromFile(path);
        if (!self) {
            return;
        }
        QMetaObject::invokeMethod(
            self.data(),
            [self, color, generation] {
                if (self && generation == self->m_generation) {
                    self->setResult(color);
                }
            },
            Qt::QueuedConnection);
    });
}

void ArtworkAccent::setResult(const std::optional<QColor> &color)
{
    const QColor value = color.value_or(QColor());
    if (m_found == color.has_value() && m_color == value) {
        return;
    }
    m_found = color.has_value();
    m_color = value;
    Q_EMIT colorChanged();
}

QColor ArtworkAccent::color() const
{
    return m_color;
}

bool ArtworkAccent::found() const
{
    return m_found;
}

qreal ArtworkAccent::contrastOnBlack(const QColor &color)
{
    const qreal luminance = 0.2126 * channel(color.redF()) + 0.7152 * channel(color.greenF()) + 0.0722 * channel(color.blueF());
    return (luminance + 0.05) / 0.05;
}

bool ArtworkAccent::usable(const QColor &color)
{
    return color.isValid() && color.hslSaturationF() >= minimumChroma && contrastOnBlack(color) >= minimumContrast;
}

std::optional<QColor> ArtworkAccent::dominantColor(const QImage &picture)
{
    if (picture.isNull()) {
        return std::nullopt;
    }
    const QImage image = picture.convertToFormat(QImage::Format_ARGB32);
    struct Bucket {
        qreal weight = 0;
        qreal red = 0;
        qreal green = 0;
        qreal blue = 0;
    };
    std::array<Bucket, hueBuckets> buckets{};
    qint64 opaque = 0;
    qint64 coloured = 0;
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            const QRgb rgb = line[x];
            if (qAlpha(rgb) < 128) {
                continue;
            }
            ++opaque;
            const QColor pixel = QColor::fromRgb(rgb);
            const qreal saturation = pixel.hsvSaturationF();
            const qreal value = pixel.valueF();
            if (saturation < pixelSaturation || value < pixelValue) {
                continue;
            }
            ++coloured;
            const int hue = std::max(0, pixel.hsvHue());
            Bucket &bucket = buckets[(hue * hueBuckets / 360) % hueBuckets];
            // Vivid pixels count far more than dull ones, so a small bright
            // subject beats a large murky ground, and the middle of the
            // cover, where its subject is, more than the edges.
            const qreal dx = (x + 0.5) / image.width() - 0.5;
            const qreal dy = (y + 0.5) / image.height() - 0.5;
            const qreal weight = saturation * saturation * value * (1.0 - 0.8 * (dx * dx + dy * dy));
            bucket.weight += weight;
            bucket.red += weight * pixel.redF();
            bucket.green += weight * pixel.greenF();
            bucket.blue += weight * pixel.blueF();
        }
    }
    if (opaque == 0 || qreal(coloured) / opaque < colouredShare) {
        return std::nullopt;
    }
    // The strongest hue, with half of each neighbour, so a hue on a
    // bucket's edge is not split in two.
    int best = 0;
    qreal bestWeight = -1;
    for (int i = 0; i < hueBuckets; ++i) {
        const qreal weight = buckets[i].weight + 0.5 * (buckets[(i + 1) % hueBuckets].weight + buckets[(i + hueBuckets - 1) % hueBuckets].weight);
        if (weight > bestWeight) {
            bestWeight = weight;
            best = i;
        }
    }
    const Bucket &bucket = buckets[best];
    if (bucket.weight <= 0) {
        return std::nullopt;
    }
    const QColor color = QColor::fromRgbF(float(bucket.red / bucket.weight), float(bucket.green / bucket.weight), float(bucket.blue / bucket.weight));
    return lifted(color);
}

std::optional<QColor> ArtworkAccent::lifted(const QColor &color)
{
    if (!color.isValid() || color.hslSaturationF() < greySaturation) {
        return std::nullopt;
    }
    // The hue stays the cover's; the colour is made lively and light enough
    // to be seen, rather than given up for another.
    const float hue = std::max(0.0F, color.hslHueF());
    const float saturation = std::max(color.hslSaturationF(), livelySaturation);
    float lightness = std::max(color.lightnessF(), 0.5F);
    QColor result = QColor::fromHslF(hue, saturation, std::min(lightness, palestLightness));
    while (!usable(result) && lightness < palestLightness) {
        lightness += 0.02F;
        result = QColor::fromHslF(hue, saturation, std::min(lightness, palestLightness));
    }
    if (!usable(result)) {
        return std::nullopt;
    }
    return result.toRgb();
}

std::optional<QColor> ArtworkAccent::fromFile(const QString &path)
{
    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize size = reader.size();
    if (size.isValid() && (size.width() > sampleSize || size.height() > sampleSize)) {
        reader.setScaledSize(size.scaled(sampleSize, sampleSize, Qt::KeepAspectRatio));
    }
    return dominantColor(reader.read());
}
