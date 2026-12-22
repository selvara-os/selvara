// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "windowblur.h"

#include <KWindowEffects>

#include <QRegion>

QWindow *WindowBlur::window() const
{
    return m_window;
}

void WindowBlur::setWindow(QWindow *window)
{
    if (m_window == window) {
        return;
    }
    if (m_window) {
        disconnect(m_window, nullptr, this, nullptr);
    }
    m_window = window;
    if (m_window) {
        // The surface exists once the window is shown.
        connect(m_window, &QWindow::visibleChanged, this, &WindowBlur::apply);
    }
    Q_EMIT windowChanged();
    apply();
}

QRectF WindowBlur::area() const
{
    return m_area;
}

void WindowBlur::setArea(const QRectF &area)
{
    if (m_area == area) {
        return;
    }
    m_area = area;
    Q_EMIT areaChanged();
    apply();
}

QList<QRectF> WindowBlur::areas() const
{
    return m_areas;
}

void WindowBlur::setAreas(const QList<QRectF> &areas)
{
    if (m_areas == areas) {
        return;
    }
    m_areas = areas;
    Q_EMIT areasChanged();
    apply();
}

bool WindowBlur::active() const
{
    return m_active;
}

void WindowBlur::setActive(bool active)
{
    if (m_active == active) {
        return;
    }
    m_active = active;
    Q_EMIT activeChanged();
    apply();
}

void WindowBlur::apply()
{
    if (!m_window || !m_window->isVisible()) {
        return;
    }
    QRegion region;
    if (!m_area.isEmpty()) {
        region += m_area.toAlignedRect();
    }
    for (const QRectF &part : std::as_const(m_areas)) {
        if (!part.isEmpty()) {
            region += part.toAlignedRect();
        }
    }
    const bool on = m_active && !region.isEmpty();
    KWindowEffects::enableBlurBehind(m_window, on, on ? region : QRegion());
}
