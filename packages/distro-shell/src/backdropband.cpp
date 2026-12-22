/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "backdropband.h"

#include "blurredimageprovider.h"

#include <QCoreApplication>
#include <QImage>
#include <QPointer>
#include <QThreadPool>

#include <algorithm>
#include <cmath>
#include <vector>

namespace
{
double linear(int channel)
{
    const double c = channel / 255.0;
    return c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
}
}

QUrl BackdropBand::source() const
{
    return m_source;
}

void BackdropBand::setSource(const QUrl &source)
{
    if (source != m_source) {
        m_source = source;
        Q_EMIT inputChanged();
        measure();
    }
}

int BackdropBand::radius() const
{
    return m_radius;
}

void BackdropBand::setRadius(int radius)
{
    if (radius != m_radius) {
        m_radius = radius;
        Q_EMIT inputChanged();
        measure();
    }
}

qreal BackdropBand::band() const
{
    return m_band;
}

void BackdropBand::setBand(qreal band)
{
    if (!qFuzzyCompare(band, m_band)) {
        m_band = band;
        Q_EMIT inputChanged();
        measure();
    }
}

qreal BackdropBand::darkest() const
{
    return m_darkest;
}

qreal BackdropBand::brightest() const
{
    return m_brightest;
}

bool BackdropBand::ready() const
{
    return m_ready;
}

void BackdropBand::measure()
{
    if (!m_source.isLocalFile()) {
        return;
    }
    const int generation = ++m_generation;
    const QString path = m_source.toLocalFile();
    const int radius = m_radius;
    const qreal band = m_band;
    QPointer<BackdropBand> self(this);
    QThreadPool::globalInstance()->start([self, generation, path, radius, band] {
        const QImage image = BlurredImageProvider::blurred(path, QSize(), radius);
        if (image.isNull()) {
            return;
        }
        const int rows = std::max(1, int(std::ceil(image.height() * band)));
        std::vector<double> values;
        values.reserve(size_t(rows) * size_t(image.width()));
        for (int y = 0; y < rows; ++y) {
            const auto line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
            for (int x = 0; x < image.width(); ++x) {
                const QRgb pixel = qUnpremultiply(line[x]);
                values.push_back(0.2126 * linear(qRed(pixel)) + 0.7152 * linear(qGreen(pixel)) + 0.0722 * linear(qBlue(pixel)));
            }
        }
        std::sort(values.begin(), values.end());
        const double darkest = values[size_t(values.size() * 0.05)];
        const double brightest = values[std::min(values.size() - 1, size_t(values.size() * 0.95))];
        // Back on the main thread, where the application object lives.
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [self, generation, darkest, brightest] {
                if (!self || generation != self->m_generation) {
                    return;
                }
                self->m_darkest = darkest;
                self->m_brightest = brightest;
                self->m_ready = true;
                Q_EMIT self->measured();
            },
            Qt::QueuedConnection);
    });
}
