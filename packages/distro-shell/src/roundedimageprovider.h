/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QQuickImageProvider>

// "image://rounded/<radius>/<shown size>/<percent-encoded path>": a picture
// cut to a square, centred, with rounded corners, for covers (the media card
// of the Control Center, ADR-0948). The radius and the size are in the screen
// pixels the picture is shown at; the image comes back at the size the Image
// asks for (sourceSize), with the corners scaled to it. The corners are drawn
// on the CPU, once, so they are round also without graphics acceleration,
// where a mask effect is not available, and a plain clip does not round an
// Image. Use it from an Image with asynchronous: true. A picture that cannot
// be read gives an error, which the Image reports as such.
class RoundedImageProvider : public QQuickImageProvider
{
public:
    RoundedImageProvider();

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // The id for a picture file shown at shownSize pixels with this radius.
    static QString idFor(const QString &path, int radius, int shownSize);

    // The picture at path as a square of side pixels with rounded corners
    // (radius, in pixels of that square). Empty when it cannot be read.
    // Safe on any thread.
    static QImage rounded(const QString &path, int side, qreal radius);
};
