/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "shellsurface.h"
#include "x11shellwindows.h"

#include <malloc.h>

#include <LayerShellQt/Window>

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QStandardPaths>
#include <QMouseEvent>
#include <QGuiApplication>
#include <QPointer>
#include <QQmlEngine>
#include <QtQml>
#include <QQuickWindow>
#include <QTimer>
#include <QMargins>
#include <QRegion>
#include <QWindow>

using namespace Qt::StringLiterals;

namespace
{
// Memory a popup's content leaves behind once every popup is closed: the
// components the engine keeps compiled for reuse, the script heap and the
// allocator's free pages. Done after a quiet period, so a popup that is
// opened again right away keeps its warm state and no animation waits for it.
constexpr int idleReleaseMs = 20000;
int visiblePopups = 0;

QPointer<QQmlEngine> popupEngine;

void releaseWhenIdle(QQuickWindow *window)
{
    static QTimer *timer = [] {
        auto *created = new QTimer(qApp);
        created->setSingleShot(true);
        created->setInterval(idleReleaseMs);
        QObject::connect(created, &QTimer::timeout, created, [] {
            if (visiblePopups > 0) {
                return;
            }
            if (popupEngine) {
                popupEngine->trimComponentCache();
                popupEngine->collectGarbage();
            }
            malloc_trim(0);
        });
        return created;
    }();
    if (auto found = qmlEngine(window)) {
        popupEngine = found;
    }
    if (visiblePopups > 0) {
        timer->stop();
    } else {
        timer->start();
    }
}

bool traceEnabled()
{
    static const bool enabled = qEnvironmentVariableIntValue("@DISTRO_ID@_SURFACE_TRACE") != 0;
    return enabled;
}

// The first start of the shell in a login leaves a mark in the user's
// runtime directory, named after the login session: logind gives every
// login its own XDG_SESSION_ID, which the session's start imports into the
// environment of the user's services. Without one, the mark lasts as long
// as the runtime directory, which logind removes when the user's last
// session ends. TODO(verify): XDG_SESSION_ID in the shell service's
// environment (systemctl --user show-environment in the test machine).
bool claimLoginStart()
{
    const QString runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (runtime.isEmpty()) {
        return true;
    }
    const QString session = qEnvironmentVariable("XDG_SESSION_ID");
    const QString name = session.isEmpty() ? u"@DISTRO_ID@-shell-login"_s : u"@DISTRO_ID@-shell-login-"_s + session;
    QFile mark(QDir(runtime).filePath(name));
    // Created only when it did not exist: the first start of the login.
    return mark.open(QIODevice::WriteOnly | QIODevice::NewOnly);
}

QElapsedTimer &traceClock()
{
    static QElapsedTimer clock;
    if (!clock.isValid()) {
        clock.start();
    }
    return clock;
}
}

bool ShellSurface::tracing() const
{
    return traceEnabled();
}

bool ShellSurface::loginStart() const
{
    static const bool first = claimLoginStart();
    return first;
}

void ShellSurface::trace(const QString &line)
{
    if (traceEnabled()) {
        fprintf(stderr, "trace %9.2f %s\n", traceClock().nsecsElapsed() / 1e6, qPrintable(line));
    }
}

void ShellSurface::traceWindow(QQuickWindow *window, const QString &name)
{
    if (!traceEnabled() || !window) {
        return;
    }
    connect(window, &QQuickWindow::frameSwapped, this, [this, name] {
        trace(name + QStringLiteral(" swapped"));
    });
    connect(window, &QWindow::visibleChanged, this, [this, name](bool visible) {
        trace(name + QStringLiteral(" window visible=") + (visible ? QStringLiteral("true") : QStringLiteral("false")));
    });
    connect(window, &QWindow::heightChanged, this, [this, name, window] {
        trace(name + QStringLiteral(" window size=%1x%2").arg(window->width()).arg(window->height()));
    });
    connect(window, &QWindow::widthChanged, this, [this, name, window] {
        trace(name + QStringLiteral(" window size=%1x%2").arg(window->width()).arg(window->height()));
    });
}

void ShellSurface::setLayerPosition(QWindow *window, int x, int y)
{
    if (auto layer = window ? LayerShellQt::Window::get(window) : nullptr) {
        layer->setMargins(QMargins(x, y, 0, 0));
    }
    X11ShellWindows::place(window);
}

void ShellSurface::setLayerMargins(QWindow *window, int left, int top, int right, int bottom)
{
    if (auto layer = window ? LayerShellQt::Window::get(window) : nullptr) {
        layer->setMargins(QMargins(left, top, right, bottom));
    }
}

void ShellSurface::setEdge(QWindow *window, const QString &edge)
{
    auto layer = window ? LayerShellQt::Window::get(window) : nullptr;
    if (!layer) {
        return;
    }
    using Anchor = LayerShellQt::Window::Anchor;
    // Anchored to the edge and the two beside it. The exclusion zone is then
    // along that edge, which is named all the same. The compositor checks the
    // named edge against the anchors at every commit, and a frame may be
    // committed between two of these requests: the edge is cleared first, so
    // every state in between is valid.
    const Anchor side = edge == u"top"_s ? Anchor::AnchorTop : edge == u"left"_s ? Anchor::AnchorLeft
        : edge == u"right"_s ? Anchor::AnchorRight : Anchor::AnchorBottom;
    const bool upright = side == Anchor::AnchorLeft || side == Anchor::AnchorRight;
    layer->setExclusiveEdge(Anchor::AnchorNone);
    layer->setAnchors(LayerShellQt::Window::Anchors(side)
                      | (upright ? LayerShellQt::Window::Anchors(Anchor::AnchorTop) | Anchor::AnchorBottom
                                 : LayerShellQt::Window::Anchors(Anchor::AnchorLeft) | Anchor::AnchorRight));
    layer->setExclusiveEdge(side);
    X11ShellWindows::place(window);
}

void ShellSurface::setInputRegion(QWindow *window, const QRect &rect)
{
    // On X11 a window mask also clips what is drawn: the input shape
    // alone is set instead (ADR-0219).
    if (X11ShellWindows::isActive()) {
        X11ShellWindows::setInputRegion(window, QRegion(rect));
        return;
    }
    if (window) {
        // Qt reads an empty mask as no mask at all and lets the whole
        // surface take input (QWaylandWindow::updateInputRegion, Qt 6.8):
        // an invisible Activity Island then caught every click over the top
        // middle of the screen, over a full-screen window and after it left
        // full screen (Nightly 2, P0-6). No input is a region outside the
        // surface, which the compositor clips to nothing.
        window->setMask(rect.isEmpty() ? QRegion(-1, -1, 1, 1) : QRegion(rect));
    }
    if (traceEnabled()) {
        trace(QStringLiteral("input region %1,%2 %3x%4 of %5").arg(rect.x()).arg(rect.y()).arg(rect.width()).arg(rect.height()).arg(window ? window->title() : QString()));
    }
}

void ShellSurface::releaseWhenHidden(QWindow *window)
{
    if (auto quickWindow = qobject_cast<QQuickWindow *>(window)) {
        // A closed popup gives back its scene graph and, by default, its
        // graphics context too. Measurement switch of Nightly 3 Block 2
        // item 8 (tests/perf/night-block2.sh, PERF_SHELL_ENV): with
        // @DISTRO_ID@_POPUP_KEEP_GRAPHICS=1 the context stays, so the next
        // open does not create one (the spotlight-open and control-open
        // first frames); the scene graph is released either way.
        static const bool keepGraphics = qEnvironmentVariableIntValue("@DISTRO_ID@_POPUP_KEEP_GRAPHICS") == 1;
        quickWindow->setPersistentGraphics(keepGraphics);
        quickWindow->setPersistentSceneGraph(false);
        // The allocator keeps freed memory for reuse; once the popup's
        // resources are gone, give the unused pages back to the system.
        QObject::connect(quickWindow, &QWindow::visibleChanged, quickWindow, [quickWindow](bool visible) {
            visiblePopups = qMax(0, visiblePopups + (visible ? 1 : -1));
            if (!visible) {
                QTimer::singleShot(1000, quickWindow, [] {
                    malloc_trim(0);
                });
            }
            releaseWhenIdle(quickWindow);
        });
    }
}

QWindow *PointerWatcher::window() const
{
    return m_window;
}

void PointerWatcher::setWindow(QWindow *window)
{
    if (m_window == window) {
        return;
    }
    if (m_window) {
        m_window->removeEventFilter(this);
    }
    m_window = window;
    if (m_window) {
        m_window->installEventFilter(this);
    }
    setInside(false);
    Q_EMIT windowChanged();
}

bool PointerWatcher::inside() const
{
    return m_inside;
}

QPointF PointerWatcher::position() const
{
    return m_position;
}

void PointerWatcher::setInside(bool inside)
{
    if (m_inside != inside) {
        m_inside = inside;
        Q_EMIT insideChanged();
    }
}

bool PointerWatcher::eventFilter(QObject *, QEvent *event)
{
    switch (event->type()) {
    case QEvent::Enter:
        setInside(true);
        break;
    case QEvent::Leave:
    case QEvent::Hide:
        setInside(false);
        break;
    case QEvent::MouseMove:
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonRelease: {
        const QPointF position = static_cast<QMouseEvent *>(event)->position();
        if (position != m_position) {
            m_position = position;
            Q_EMIT positionChanged();
        }
        setInside(true);
        break;
    }
    default:
        break;
    }
    return false;
}
