// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include <KDecoration3/DecorationButton>

#include "theme.h"

#include <QColor>
#include <QImage>

namespace Selvara
{

class Decoration;

/**
 * Close, minimise or maximise as a dot-matrix symbol. The dots have the
 * colour of the title at rest and move to the button's own colour while
 * the decoration is lit; the symbol always sits on whole device pixels.
 */
class Button : public KDecoration3::DecorationButton
{
    Q_OBJECT
public:
    static Button *create(KDecoration3::DecorationButtonType type, KDecoration3::Decoration *decoration, QObject *parent);

    void paint(QPainter *painter, const QRectF &repaintArea) override;

    /**
     * Where the symbol's top left corner goes, in logical pixels, so that
     * it falls on a whole device pixel: the centre of @p cell in device
     * pixels, less half the symbol, rounded, back in logical pixels.
     */
    static QPointF symbolPosition(const QRectF &cell, const QSize &symbolPixels, qreal scale);

private:
    Button(KDecoration3::DecorationButtonType type, Decoration *decoration, QObject *parent);
    QColor color() const;
    void paintStyled(QPainter *painter, Theme::ButtonStyle style, Theme::Symbol symbol, qreal scale);
    // The application menu button: three lines in the title's colour.
    void paintMenu(QPainter *painter, qreal scale);

    QColor m_tintColor;
    qreal m_tintScale = 0;
    QImage m_tinted;
    qint64 m_tintMask = 0;
};

} // namespace Selvara
