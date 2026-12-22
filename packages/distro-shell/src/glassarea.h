/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QPointer>
#include <QQuickItem>
#include <QRegion>

// An area of a shell surface that KWin blurs and colour-corrects behind
// (Selvara Glass, ADR-0134). The areas of one window are joined into one
// region, with rounded corners, and sent to KWin through the
// org_kde_kwin_blur and org_kde_kwin_contrast protocols. The region is
// computed and sent while the window's scene is synchronized, when the
// render thread cannot commit the surface in between, so KWin always gets
// the region together with the frame it belongs to (ADR-0210).
class GlassArea : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(qreal radius READ radius WRITE setRadius NOTIFY radiusChanged)
    // Off when transparency is reduced or blur is not wanted at this
    // animation level; the area then asks for nothing.
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    // Set while the area changes its size on every frame: a rectangle in
    // window coordinates that holds all the sizes on the way. The region's
    // bounding box is then kept at it, by one pixel in two of its corners,
    // so KWin keeps the textures it blurs with (ADR-0911).
    Q_PROPERTY(QRectF span READ span WRITE setSpan NOTIFY spanChanged)

public:
    explicit GlassArea(QQuickItem *parent = nullptr);
    ~GlassArea() override;

    qreal radius() const;
    void setRadius(qreal radius);
    bool active() const;
    void setActive(bool active);

    QRectF span() const;
    void setSpan(const QRectF &span);

    // The area's part of the window's region, in window coordinates.
    QRegion region() const;

Q_SIGNALS:
    void radiusChanged();
    void activeChanged();
    void spanChanged();

protected:
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    void attach(QQuickWindow *window);

    QPointer<QQuickWindow> m_window;
    qreal m_radius = 0;
    bool m_active = true;
    QRectF m_span;
    mutable QSize m_cachedRegionSize;
    mutable int m_cachedRegionRadius = 0;
    mutable QRegion m_cachedLocalRegion;
};
