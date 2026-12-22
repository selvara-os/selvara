/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QColor>
#include <QImage>
#include <QObject>
#include <QUrl>

#include <optional>

// The accent of the Island's track bar: the dominant colour of the
// artwork, computed here on a worker thread from a small copy of the local
// file (ADR-0492 point 2, ADR-0500). A colour that is too grey, or too
// dark to stand out against the Island's black, is not used: `found` is
// false and the bar takes Selvara green.
class ArtworkAccent : public QObject
{
    Q_OBJECT
    // A local file (file: URL); anything else is never read.
    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QColor color READ color NOTIFY colorChanged)
    Q_PROPERTY(bool found READ found NOTIFY colorChanged)

public:
    explicit ArtworkAccent(QObject *parent = nullptr);

    QUrl source() const;
    void setSource(const QUrl &source);
    QColor color() const;
    bool found() const;

    // The picture's dominant hue as a colour that passes both checks; none
    // for a grey picture.
    static std::optional<QColor> dominantColor(const QImage &image);
    // A colour of the picture made to pass them, keeping its hue.
    static std::optional<QColor> lifted(const QColor &color);
    // The checks alone: chroma (HSL saturation) at least minimumChroma and
    // contrast against black at least minimumContrast.
    static bool usable(const QColor &color);
    // WCAG 2.1 contrast ratio of a colour against black.
    static qreal contrastOnBlack(const QColor &color);
    // Reads the file at a small size, then dominantColor().
    static std::optional<QColor> fromFile(const QString &path);

    // 3:1, WCAG 1.4.11 for a part of a control that is not text.
    static constexpr qreal minimumContrast = 3.0;
    static constexpr qreal minimumChroma = 0.3;

Q_SIGNALS:
    void sourceChanged();
    void colorChanged();

private:
    void setResult(const std::optional<QColor> &color);

    QUrl m_source;
    QColor m_color;
    bool m_found = false;
    // Results for an older source are dropped.
    quint64 m_generation = 0;
};
