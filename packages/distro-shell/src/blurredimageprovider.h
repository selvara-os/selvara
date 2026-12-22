/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QQuickImageProvider>

// "image://blurred/<radius>/<percent-encoded path>": a picture blurred once
// on the CPU, small, for surfaces that show the wallpaper behind them (the
// full-screen launcher and the strip of the dock under it, the top bar).
// The radius is in screen pixels. The image comes back at an eighth of the
// screen's size, already blurred, and the Image scales it up smoothly, so a
// frame costs one texture and no blur shader: also without graphics
// acceleration (ADR-0172, ADR-0176). Use it from an Image with
// asynchronous: true, so the work runs on Qt's image thread.
class BlurredImageProvider : public QQuickImageProvider
{
public:
    BlurredImageProvider();

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // The id for an image file and a blur radius.
    static QString idFor(const QString &path, int radius);

    // The picture at path, reduced to an eighth of size (or of its own
    // size), blurred by radius screen pixels. Safe on any thread.
    static QImage blurred(const QString &path, const QSize &size, int radius);
};
