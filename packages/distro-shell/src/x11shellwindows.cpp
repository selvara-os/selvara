/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "x11shellwindows.h"

#include <KX11Extras>
#include <LayerShellQt/Window>

#include <QGuiApplication>
#include <QQuickWindow>
#include <QScreen>
#include <QWindow>
#include <qpa/qplatformwindow_p.h>

#include <xcb/shape.h>
#include <xcb/xcb.h>

#include <cmath>
#include <vector>

using namespace Qt::StringLiterals;

namespace
{
using XcbWindow = QNativeInterface::Private::QXcbWindow;

xcb_connection_t *connection()
{
    auto x11 = qGuiApp->nativeInterface<QNativeInterface::QX11Application>();
    return x11 ? x11->connection() : nullptr;
}

// The area a surface is placed in: the whole screen for surfaces that
// reserve space themselves or ignore it (exclusion zone not 0), the screen
// minus the top bar and dock otherwise, as layer-shell does.
QRect areaFor(QWindow *window, LayerShellQt::Window *layer)
{
    QScreen *screen = window->screen() ? window->screen() : QGuiApplication::primaryScreen();
    if (!screen) {
        return {};
    }
    return layer->exclusionZone() == 0 ? screen->availableGeometry() : screen->geometry();
}

XcbWindow::WindowTypes typeFor(LayerShellQt::Window *layer)
{
    const QString scope = layer->scope();
    if (layer->layer() == LayerShellQt::Window::LayerBackground || scope == u"desktop"_s) {
        return XcbWindow::Desktop;
    }
    if (scope == u"dock"_s) {
        return XcbWindow::Dock;
    }
    if (scope == u"notification"_s) {
        return XcbWindow::Notification;
    }
    // Popups, menus, dialogs and the start-up curtain: above every other
    // window and able to take the keyboard.
    return XcbWindow::Utility;
}
}

bool X11ShellWindows::isActive()
{
    return QGuiApplication::platformName() == u"xcb"_s;
}

X11ShellWindows::X11ShellWindows(QObject *parent)
    : QObject(parent)
{
    qGuiApp->installEventFilter(this);
}

bool X11ShellWindows::eventFilter(QObject *watched, QEvent *event)
{
    // The show event comes before the window is mapped: the window type
    // and states are in place when KWin first sees it.
    if (event->type() == QEvent::Expose) {
        auto window = qobject_cast<QWindow *>(watched);
        if (window && window->isExposed() && m_focusOnExpose.remove(window)) {
            takeKeyboard(window);
        }
    }
    if (event->type() == QEvent::Show) {
        auto window = qobject_cast<QWindow *>(watched);
        // A Window declared inside another one in QML (the popups' click
        // catcher) is made a child window of it by Qt Quick; on X11 that is
        // an embedded, uncomposited child drawn black. Every shell surface
        // is a window of its own.
        if (window && window->parent() && qobject_cast<QQuickWindow *>(window)) {
            window->setParent(nullptr);
        }
        if (window && !window->parent()) {
            prepare(window);
        }
    }
    return QObject::eventFilter(watched, event);
}

void X11ShellWindows::prepare(QWindow *window)
{
    LayerShellQt::Window *layer = LayerShellQt::Window::get(window);
    if (!layer) {
        return;
    }
    const bool firstTime = !m_prepared.contains(window);
    if (firstTime) {
        m_prepared.insert(window);
        connect(window, &QObject::destroyed, this, [this, window] {
            m_prepared.remove(window);
            m_focusOnExpose.remove(window);
        });
        const auto replace = [window] {
            place(window);
        };
        connect(window, &QWindow::widthChanged, window, replace);
        connect(window, &QWindow::heightChanged, window, replace);
        connect(window, &QWindow::screenChanged, window, replace);
        connect(layer, &LayerShellQt::Window::anchorsChanged, window, replace);
        connect(layer, &LayerShellQt::Window::marginsChanged, window, replace);
        connect(layer, &LayerShellQt::Window::exclusionZoneChanged, window, replace);
        connect(layer, &LayerShellQt::Window::exclusiveEdgeChanged, window, replace);
        if (QScreen *screen = window->screen()) {
            connect(screen, &QScreen::geometryChanged, window, replace);
            connect(screen, &QScreen::availableGeometryChanged, window, replace);
        }
    }

    const XcbWindow::WindowTypes type = typeFor(layer);
    const bool takesKeyboard = layer->keyboardInteractivity() != LayerShellQt::Window::KeyboardInteractivityNone;
    // Popups, menus, the launcher, Search, dialogs, notifications, the
    // Activity Island and the start-up curtain bypass the window manager
    // (override-redirect, like every toolkit's popup menus): the shell
    // places them itself, above everything and over the top bar as on
    // Wayland. Managed, KWin kept them out of the space the panels reserve,
    // and in the dev VM they stopped drawing after their first frame.
    const bool unmanaged = type == XcbWindow::Utility || type == XcbWindow::Notification;
    // No Qt::WindowStaysOnTopHint: with it Qt writes its own
    // _NET_WM_STATE when it maps the window and drops the states set here;
    // keep-above is one of those states instead.
    Qt::WindowFlags flags = Qt::Window | Qt::FramelessWindowHint | Qt::NoDropShadowWindowHint;
    if (unmanaged) {
        flags |= Qt::X11BypassWindowManagerHint;
    }
    if (!takesKeyboard) {
        flags |= Qt::WindowDoesNotAcceptFocus;
    }
    if (window->flags() != flags) {
        window->setFlags(flags);
    }
    if (!unmanaged) {
        if (auto xcb = window->nativeInterface<XcbWindow>()) {
            xcb->setWindowType(type);
        }
        KX11Extras::setState(window->winId(),
                             NET::SkipTaskbar | NET::SkipPager | NET::SkipSwitcher | (type == XcbWindow::Utility ? NET::KeepAbove : NET::States()));
        KX11Extras::setOnAllDesktops(window->winId(), true);
    }
    place(window);

    // Exclusive keyboard (popups, Search, the launcher): the window takes
    // the keyboard as soon as it is on screen (see the expose event).
    if (layer->keyboardInteractivity() == LayerShellQt::Window::KeyboardInteractivityExclusive) {
        m_focusOnExpose.insert(window);
    }
}

void X11ShellWindows::takeKeyboard(QWindow *window)
{
    window->requestActivate();
    if (window->flags() & Qt::X11BypassWindowManagerHint) {
        if (xcb_connection_t *xcb = connection()) {
            xcb_set_input_focus(xcb, XCB_INPUT_FOCUS_PARENT, window->winId(), XCB_CURRENT_TIME);
            xcb_flush(xcb);
        }
    } else {
        KX11Extras::forceActiveWindow(window->winId());
    }
}

void X11ShellWindows::place(QWindow *window)
{
    if (!isActive() || !window) {
        return;
    }
    LayerShellQt::Window *layer = LayerShellQt::Window::get(window);
    if (!layer) {
        return;
    }
    const QRect area = areaFor(window, layer);
    if (area.isEmpty()) {
        return;
    }
    const auto anchors = layer->anchors();
    const QMargins margins = layer->margins();
    const bool left = anchors & LayerShellQt::Window::AnchorLeft;
    const bool right = anchors & LayerShellQt::Window::AnchorRight;
    const bool top = anchors & LayerShellQt::Window::AnchorTop;
    const bool bottom = anchors & LayerShellQt::Window::AnchorBottom;

    int width = window->width();
    int height = window->height();
    if (left && right) {
        width = area.width() - margins.left() - margins.right();
    }
    if (top && bottom) {
        height = area.height() - margins.top() - margins.bottom();
    }
    const int x = left ? area.left() + margins.left()
        : right    ? area.right() + 1 - width - margins.right()
                   : area.left() + (area.width() - width) / 2;
    const int y = top ? area.top() + margins.top()
        : bottom      ? area.bottom() + 1 - height - margins.bottom()
                      : area.top() + (area.height() - height) / 2;
    const QRect geometry(x, y, width, height);
    if (window->geometry() != geometry) {
        window->setGeometry(geometry);
    }
    applyStrut(window);
}

// An exclusion zone along one edge reserves that much of the screen, as
// _NET_WM_STRUT_PARTIAL in physical pixels of the whole X screen.
void X11ShellWindows::applyStrut(QWindow *window)
{
    LayerShellQt::Window *layer = LayerShellQt::Window::get(window);
    if (!layer || !window->handle()) {
        return;
    }
    const qreal ratio = window->devicePixelRatio();
    const int zone = std::lround(std::max(0, int(layer->exclusionZone())) * ratio);
    const auto anchors = layer->anchors();
    const QRect geometry(QPoint(std::lround(window->x() * ratio), std::lround(window->y() * ratio)),
                         QSize(std::lround(window->width() * ratio), std::lround(window->height() * ratio)));
    const QScreen *screen = window->screen();
    const QRect screenGeometry = screen ? screen->geometry() : QRect();
    const int screenBottom = std::lround((screenGeometry.y() + screenGeometry.height()) * ratio);
    const int virtualHeight = screen ? std::lround(screen->virtualSize().height() * ratio) : screenBottom;

    const int screenRight = std::lround((screenGeometry.x() + screenGeometry.width()) * ratio);
    const int virtualWidth = screen ? std::lround(screen->virtualSize().width() * ratio) : screenRight;

    // The edge the zone is along: the one named (a side dock is anchored
    // to its side and the bottom), otherwise the one anchored edge of a bar
    // that spans the screen.
    const auto named = layer->exclusiveEdge();
    const bool alongTop = named == LayerShellQt::Window::AnchorTop
        || (named == LayerShellQt::Window::AnchorNone && (anchors & LayerShellQt::Window::AnchorTop) && !(anchors & LayerShellQt::Window::AnchorBottom));
    const bool alongBottom = named == LayerShellQt::Window::AnchorBottom
        || (named == LayerShellQt::Window::AnchorNone && (anchors & LayerShellQt::Window::AnchorBottom) && !(anchors & LayerShellQt::Window::AnchorTop));
    int topWidth = 0, bottomWidth = 0, leftWidth = 0, rightWidth = 0;
    if (zone > 0 && named == LayerShellQt::Window::AnchorLeft) {
        leftWidth = std::lround(screenGeometry.x() * ratio) + zone;
    } else if (zone > 0 && named == LayerShellQt::Window::AnchorRight) {
        rightWidth = virtualWidth - screenRight + zone;
    } else if (zone > 0 && alongTop) {
        topWidth = std::lround(screenGeometry.y() * ratio) + zone;
    } else if (zone > 0 && alongBottom) {
        bottomWidth = virtualHeight - screenBottom + zone;
    }
    KX11Extras::setExtendedStrut(window->winId(),
                                 leftWidth, leftWidth > 0 ? geometry.top() : 0, leftWidth > 0 ? geometry.bottom() : 0,
                                 rightWidth, rightWidth > 0 ? geometry.top() : 0, rightWidth > 0 ? geometry.bottom() : 0,
                                 topWidth, geometry.left(), topWidth > 0 ? geometry.right() : 0,
                                 bottomWidth, geometry.left(), bottomWidth > 0 ? geometry.right() : 0);
}

void X11ShellWindows::setInputRegion(QWindow *window, const QRegion &region)
{
    xcb_connection_t *xcb = connection();
    if (!xcb || !window) {
        return;
    }
    const qreal ratio = window->devicePixelRatio();
    std::vector<xcb_rectangle_t> rectangles;
    for (const QRect &rect : region) {
        rectangles.push_back({int16_t(std::lround(rect.x() * ratio)), int16_t(std::lround(rect.y() * ratio)),
                              uint16_t(std::lround(rect.width() * ratio)), uint16_t(std::lround(rect.height() * ratio))});
    }
    xcb_shape_rectangles(xcb, XCB_SHAPE_SO_SET, XCB_SHAPE_SK_INPUT, XCB_CLIP_ORDERING_UNSORTED, window->winId(), 0, 0,
                         uint32_t(rectangles.size()), rectangles.data());
    xcb_flush(xcb);
}
