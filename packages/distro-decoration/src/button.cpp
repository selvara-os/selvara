// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "button.h"
#include "decoration.h"

#include <KDecoration3/DecoratedWindow>

#include <QPainter>

#include <algorithm>
#include <cmath>

#include <QPainterPath>

namespace Selvara
{

namespace
{
// A button the window does not allow, and a button held down.
constexpr qreal s_disabledOpacity = 0.4;
constexpr qreal s_pressedOpacity = 0.6;

QColor mix(const QColor &from, const QColor &to, qreal t)
{
    t = std::clamp(t, 0.0, 1.0);
    return QColor::fromRgbF(from.redF() + (to.redF() - from.redF()) * t,
                            from.greenF() + (to.greenF() - from.greenF()) * t,
                            from.blueF() + (to.blueF() - from.blueF()) * t,
                            from.alphaF() + (to.alphaF() - from.alphaF()) * t);
}

// The circles and classic styles, drawn in device pixels so that the
// shape is the same on every pixel at every scale. Circles are a disc of
// 12 logical pixels in the button colour with the symbol in dark ink
// appearing as the decoration lights up; classic is the bare symbol.
QImage drawStyled(Theme::ButtonStyle style, Theme::Symbol symbol, qreal scale, const QColor &fill, const QColor &ink, qreal glyph)
{
    const bool circles = style == Theme::ButtonStyle::Circles;
    const int box = circles ? std::max(8, qRound(12 * scale)) : std::max(8, qRound(10 * scale));
    QImage image(box, box, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing, true);
    const qreal c = box / 2.0;
    if (circles) {
        p.setPen(Qt::NoPen);
        p.setBrush(fill);
        p.drawEllipse(QRectF(0, 0, box, box));
    }
    QColor strokeColor = circles ? ink : fill;
    if (circles) {
        strokeColor.setAlphaF(strokeColor.alphaF() * glyph);
    }
    if (strokeColor.alpha() > 0) {
        const qreal stroke = std::max(1.0, std::round(1.4 * scale));
        // Half of the stroke width keeps odd and even strokes on the grid.
        const qreal reach = (circles ? 0.22 : 0.4) * box;
        QPen pen(strokeColor, stroke, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
        p.setPen(pen);
        p.setBrush(Qt::NoBrush);
        const qreal snap = std::fmod(stroke, 2.0) < 1.5 && qRound(stroke) % 2 == 1 ? 0.5 : 0.0;
        const qreal cx = std::floor(c) + snap;
        const qreal cy = std::floor(c) + snap;
        switch (symbol) {
        case Theme::Symbol::Close: {
            const qreal r = reach * 0.8;
            p.drawLine(QPointF(cx - r, cy - r), QPointF(cx + r, cy + r));
            p.drawLine(QPointF(cx - r, cy + r), QPointF(cx + r, cy - r));
            break;
        }
        case Theme::Symbol::Minimize:
            p.setRenderHint(QPainter::Antialiasing, false);
            p.setPen(QPen(strokeColor, stroke, Qt::SolidLine, Qt::FlatCap));
            p.drawLine(QPointF(std::round(cx - reach), cy), QPointF(std::round(cx + reach), cy));
            break;
        case Theme::Symbol::Maximize: {
            p.setRenderHint(QPainter::Antialiasing, false);
            p.setPen(QPen(strokeColor, stroke, Qt::SolidLine, Qt::FlatCap, Qt::MiterJoin));
            const qreal r = std::round(reach * 0.85);
            p.drawRect(QRectF(cx - r, cy - r, 2 * r, 2 * r));
            break;
        }
        case Theme::Symbol::Restore: {
            p.setRenderHint(QPainter::Antialiasing, false);
            p.setPen(QPen(strokeColor, stroke, Qt::SolidLine, Qt::FlatCap, Qt::MiterJoin));
            const qreal r = std::round(reach * 0.7);
            const qreal o = std::max(1.0, std::round(reach * 0.35));
            p.drawRect(QRectF(cx - r - o / 2, cy - r + o / 2, 2 * r - o, 2 * r - o));
            p.drawLine(QPointF(cx - r + o / 2 + o, cy - r + o / 2), QPointF(cx - r + o / 2 + o, cy - r - o / 2));
            p.drawLine(QPointF(cx - r + o / 2 + o, cy - r - o / 2), QPointF(cx + r + o / 2, cy - r - o / 2));
            p.drawLine(QPointF(cx + r + o / 2, cy - r - o / 2), QPointF(cx + r + o / 2, cy + r - o / 2));
            p.drawLine(QPointF(cx + r + o / 2, cy + r - o / 2), QPointF(cx + r - o / 2, cy + r - o / 2));
            break;
        }
        }
    }
    p.end();
    return image;
}
}

Button *Button::create(KDecoration3::DecorationButtonType type, KDecoration3::Decoration *decoration, QObject *parent)
{
    auto *deco = qobject_cast<Decoration *>(decoration);
    if (!deco) {
        return nullptr;
    }
    switch (type) {
    case KDecoration3::DecorationButtonType::Close:
    case KDecoration3::DecorationButtonType::Minimize:
    case KDecoration3::DecorationButtonType::Maximize:
    // The application's menus, after the window buttons, in the taskbar
    // layout (docs/design/taskbar-layout: app menus live in the window
    // title bar). KDecoration shows it only while the window has menus
    // and keeps it checked while they are open.
    case KDecoration3::DecorationButtonType::ApplicationMenu:
        return new Button(type, deco, parent);
    default:
        // The window controls and the application menu are the only
        // buttons of this decoration (docs/beta1-signature-features.md 3).
        return nullptr;
    }
}

Button::Button(KDecoration3::DecorationButtonType type, Decoration *decoration, QObject *parent)
    : KDecoration3::DecorationButton(type, decoration, parent)
{
    const QSizeF size(decoration->theme().buttonWidth(), decoration->theme().titleHeight());
    setGeometry(QRectF(QPointF(0, 0), size));
}

QPointF Button::symbolPosition(const QRectF &cell, const QSize &symbolPixels, qreal scale)
{
    const qreal x = std::round(cell.center().x() * scale - symbolPixels.width() / 2.0);
    const qreal y = std::round(cell.center().y() * scale - symbolPixels.height() / 2.0);
    return QPointF(x / scale, y / scale);
}

QColor Button::color() const
{
    const auto *deco = static_cast<const Decoration *>(decoration());
    const Colors &c = deco->colors();
    const bool active = deco->window()->isActive();
    const QColor rest = active ? c.text : c.textInactive;
    QColor lit;
    switch (type()) {
    case KDecoration3::DecorationButtonType::Close:
        lit = c.close;
        break;
    case KDecoration3::DecorationButtonType::Minimize:
        lit = c.minimize;
        break;
    default:
        lit = c.maximize;
        break;
    }
    QColor color = isEnabled() ? mix(rest, lit, deco->lit()) : rest;
    if (!isEnabled()) {
        color.setAlphaF(color.alphaF() * s_disabledOpacity);
    } else if (isPressed()) {
        color.setAlphaF(color.alphaF() * s_pressedOpacity);
    }
    return color;
}

void Button::paint(QPainter *painter, const QRectF &repaintArea)
{
    if (!isVisible() || !geometry().intersects(repaintArea)) {
        return;
    }
    auto *deco = static_cast<Decoration *>(decoration());
    const qreal scale = deco->scale();
    if (type() == KDecoration3::DecorationButtonType::ApplicationMenu) {
        paintMenu(painter, scale);
        return;
    }
    Theme::Symbol symbol = Theme::Symbol::Close;
    switch (type()) {
    case KDecoration3::DecorationButtonType::Minimize:
        symbol = Theme::Symbol::Minimize;
        break;
    case KDecoration3::DecorationButtonType::Maximize:
        symbol = isChecked() ? Theme::Symbol::Restore : Theme::Symbol::Maximize;
        break;
    default:
        break;
    }
    const Theme::ButtonStyle style = deco->theme().buttonStyle();
    if (style != Theme::ButtonStyle::Dots) {
        paintStyled(painter, style, symbol, scale);
        return;
    }
    const QImage mask = deco->theme().mask(symbol, scale);
    const QColor tint = color();

    // The mask filled with the colour, kept until the colour, the symbol
    // or the scale changes: at rest nothing is drawn again.
    if (tint != m_tintColor || mask.cacheKey() != m_tintMask || scale != m_tintScale || m_tinted.isNull()) {
        QImage plain = mask;
        plain.setDevicePixelRatio(1);
        m_tinted = QImage(plain.size(), QImage::Format_ARGB32_Premultiplied);
        m_tinted.fill(Qt::transparent);
        QPainter p(&m_tinted);
        p.fillRect(m_tinted.rect(), tint);
        p.setCompositionMode(QPainter::CompositionMode_DestinationIn);
        p.drawImage(0, 0, plain);
        p.end();
        m_tinted.setDevicePixelRatio(scale);
        m_tintColor = tint;
        m_tintMask = mask.cacheKey();
        m_tintScale = scale;
    }

    painter->save();
    // One pixel of the picture on one pixel of the screen: no smoothing.
    painter->setRenderHint(QPainter::SmoothPixmapTransform, false);
    painter->drawImage(symbolPosition(geometry(), mask.size(), scale), m_tinted);
    painter->restore();
}

void Button::paintMenu(QPainter *painter, qreal scale)
{
    auto *deco = static_cast<Decoration *>(decoration());
    const Colors &c = deco->colors();
    const bool active = deco->window()->isActive();
    QColor ink = active ? c.text : c.textInactive;
    const QRectF cell = geometry();

    painter->save();
    painter->setRenderHint(QPainter::Antialiasing, true);
    // A soft ground under the pointer, a stronger one pressed or while the
    // menus are open, as the taskbar's buttons have.
    if (isHovered() || isPressed() || isChecked()) {
        QColor ground = ink;
        ground.setAlphaF(isPressed() || isChecked() ? 0.18 : 0.10);
        const qreal side = std::min(cell.width(), cell.height()) - 6;
        const QRectF box(cell.center().x() - side / 2, cell.center().y() - side / 2, side, side);
        painter->setPen(Qt::NoPen);
        painter->setBrush(ground);
        painter->drawRoundedRect(box, 5, 5);
    }
    // Three lines of the menu, 10 logical pixels wide, on whole device
    // pixels.
    const qreal stroke = std::max(1.0, std::round(1.4 * scale)) / scale;
    const qreal width = std::round(10 * scale) / scale;
    const qreal gap = std::round(3 * scale) / scale;
    const qreal left = std::round((cell.center().x() - width / 2) * scale) / scale;
    const qreal middle = std::round(cell.center().y() * scale) / scale + (qRound(stroke * scale) % 2 ? 0.5 / scale : 0);
    painter->setPen(QPen(ink, stroke, Qt::SolidLine, Qt::RoundCap));
    for (int line = -1; line <= 1; ++line) {
        const qreal y = middle + line * gap;
        painter->drawLine(QPointF(left, y), QPointF(left + width, y));
    }
    painter->restore();
}

void Button::paintStyled(QPainter *painter, Theme::ButtonStyle st, Theme::Symbol sym, qreal scale)
{
    auto *deco = static_cast<Decoration *>(decoration());
    const Colors &c = deco->colors();
    const bool active = deco->window()->isActive();
    QColor fill;
    QColor ink = QColor(0, 0, 0, 200);
    qreal glyph = deco->lit();
    if (st == Theme::ButtonStyle::Circles) {
        QColor lit;
        switch (type()) {
        case KDecoration3::DecorationButtonType::Close:
            lit = c.close;
            break;
        case KDecoration3::DecorationButtonType::Minimize:
            lit = c.minimize;
            break;
        default:
            lit = c.maximize;
            break;
        }
        // Coloured while the window is active, grey while it is not.
        fill = active && isEnabled() ? lit : mix(c.textInactive, c.header, 0.5);
        if (!isEnabled()) {
            fill.setAlphaF(fill.alphaF() * s_disabledOpacity);
            glyph = 0;
        }
    } else {
        fill = color();
        glyph = 1;
    }
    if (isPressed()) {
        fill.setAlphaF(fill.alphaF() * s_pressedOpacity);
    }
    const QImage image = drawStyled(st, sym, scale, fill, ink, glyph);
    painter->save();
    painter->setRenderHint(QPainter::SmoothPixmapTransform, false);
    QImage drawn = image;
    drawn.setDevicePixelRatio(scale);
    painter->drawImage(symbolPosition(geometry(), image.size(), scale), drawn);
    painter->restore();
}

} // namespace Selvara
