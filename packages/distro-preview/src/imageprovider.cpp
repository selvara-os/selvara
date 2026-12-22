// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "imageprovider.h"
#include "previewbackend.h"

PreviewImageProvider::PreviewImageProvider(PreviewBackend *backend)
    : QQuickImageProvider(QQuickImageProvider::Image, QQuickImageProvider::ForceAsynchronousImageLoading)
    , m_backend(backend)
{
}

QImage PreviewImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const QStringList parts = id.split(QLatin1Char('/'));
    QImage image;
    if (parts.value(0) == QLatin1String("page")) {
        const int width = requestedSize.width() > 0 ? requestedSize.width() : 1200;
        image = m_backend->renderPage(parts.value(1).toInt(), width);
    } else if (parts.value(0) == QLatin1String("image")) {
        image = m_backend->currentImage();
        if (requestedSize.isValid() && !requestedSize.isEmpty() && (image.width() > requestedSize.width() || image.height() > requestedSize.height())) {
            image = image.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        }
    }
    if (size) {
        *size = image.size();
    }
    return image;
}
