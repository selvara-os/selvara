/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "layershellwindow.h"

#include <LayerShellQt/Window>

#include <QGuiApplication>
#include <QtMath>
#include <QRegion>
#include <qpa/qplatformnativeinterface.h>

#include <wayland-client.h>

void LayerShellWindow::attach(QWindow *window)
{
    if (!window) {
        return;
    }
    m_window = window;
    m_layer = LayerShellQt::Window::get(window);
    m_layer->setScope(QStringLiteral("utility"));
    m_layer->setLayer(LayerShellQt::Window::LayerOverlay);
    m_layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorLeft));
    m_layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
    m_layer->setExclusiveZone(-1);
    m_layer->setMargins(QMargins(0, 0, 0, 0));
}

void LayerShellWindow::setInputRect(const QRectF &rect)
{
    if (!m_window) {
        return;
    }
    // An empty region would let every click through; while the panel has
    // no size yet (before the first look) the window is not shown anyway.
    m_window->setMask(QRegion(rect.toAlignedRect()));
}

void LayerShellWindow::setBox(int x, int y, int width, int height)
{
    if (!m_window || !m_layer) {
        return;
    }
    m_layer->setMargins(QMargins(x, y, 0, 0));
    m_window->resize(width, height);
}

void LayerShellWindow::setOpaqueRect(const QRectF &rect)
{
    if (!m_window || !m_window->handle()) {
        return;
    }
    auto native = QGuiApplication::platformNativeInterface();
    auto surface = static_cast<wl_surface *>(native ? native->nativeResourceForWindow("surface", m_window) : nullptr);
    auto compositor = static_cast<wl_compositor *>(native ? native->nativeResourceForIntegration("compositor") : nullptr);
    if (!surface || !compositor) {
        return;
    }
    const QRect whole = rect.toAlignedRect().isEmpty() ? QRect() : QRect(qCeil(rect.x()), qCeil(rect.y()), qFloor(rect.width()), qFloor(rect.height()));
    if (whole == m_opaque) {
        return;
    }
    m_opaque = whole;
    if (whole.isEmpty()) {
        wl_surface_set_opaque_region(surface, nullptr);
    } else {
        wl_region *region = wl_compositor_create_region(compositor);
        wl_region_add(region, whole.x(), whole.y(), whole.width(), whole.height());
        wl_surface_set_opaque_region(surface, region);
        wl_region_destroy(region);
    }
    // Applied with the next frame the window draws.
}
