/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QPointer>
#include <QRectF>
#include <QWindow>

namespace LayerShellQt
{
class Window;
}

// Makes the Quick Look window a layer-shell surface on the overlay layer,
// placed by its margins: on Wayland a toplevel cannot be placed by x/y, and
// the panel has to grow out of the icon where it really is (item 12). The
// surface covers where the panel travels; the panel moves inside it and only
// its rectangle takes input.
class LayerShellWindow : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    // Called once the QML window exists.
    Q_INVOKABLE void attach(QWindow *window);
    // The panel's rectangle in the window: the only part that takes input.
    Q_INVOKABLE void setInputRect(const QRectF &rect);
    // The surface's place and size on the screen, in logical pixels.
    Q_INVOKABLE void setBox(int x, int y, int width, int height);
    // The part of the window that is drawn fully opaque (the panel without
    // its rounded corners), or an empty rectangle: KWin then does not draw
    // what lies under it, the largest cost of a frame with software
    // rendering.
    Q_INVOKABLE void setOpaqueRect(const QRectF &rect);

private:
    QPointer<QWindow> m_window;
    QRect m_opaque;
    LayerShellQt::Window *m_layer = nullptr;
};
