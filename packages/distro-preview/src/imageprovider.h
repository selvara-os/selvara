// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <QQuickImageProvider>

class PreviewBackend;

// image://preview/page/<page>/<revision> and image://preview/image/<revision>:
// PDF pages drawn at the size asked for, and the edited image (ADR-0262).
class PreviewImageProvider : public QQuickImageProvider
{
public:
    explicit PreviewImageProvider(PreviewBackend *backend);
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
    PreviewBackend *m_backend;
};
