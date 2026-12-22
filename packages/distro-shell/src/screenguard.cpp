/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "screenguard.h"

#include <QCloseEvent>
#include <QDateTime>
#include <QDebug>
#include <QGuiApplication>
#include <QPlatformSurfaceEvent>
#include <QQuickWindow>
#include <QtWaylandClient/private/qwaylanddisplay_p.h>
#include <QtWaylandClient/private/qwaylandwindow_p.h>
#include <QMetaObject>
#include <QMetaProperty>

#include <private/qquickscreen_p.h>
#include <qpa/qplatformscreen.h>

namespace
{
// A trace of what the guard does and of the events of the windows it keeps,
// for hunting the order of events at an output change: on with
// @DISTRO_ID@_SURFACE_TRACE=1 in the shell's environment.
bool tracing()
{
    static const bool on = qEnvironmentVariableIsSet("@DISTRO_ID@_SURFACE_TRACE");
    return on;
}
void trace(const QString &line)
{
    if (tracing()) {
        qInfo().noquote() << "screenguard" << QDateTime::currentMSecsSinceEpoch() % 100000 << line;
    }
}
QString describe(const QWindow *window)
{
    QString target;
    if (window->metaObject()->indexOfProperty("targetScreen") >= 0) {
        if (QScreen *wanted = ScreenGuard::screenOfObject(qvariant_cast<QObject *>(window->property("targetScreen")))) {
            target = wanted->name();
        } else {
            target = QStringLiteral("none");
        }
    }
    return QStringLiteral("%1(%2) visible=%3 handle=%4 screen=%5 target=%6 %7x%8").arg(QString::fromLatin1(window->metaObject()->className()), window->title(),
        window->isVisible() ? QStringLiteral("1") : QStringLiteral("0"), window->handle() ? QStringLiteral("1") : QStringLiteral("0"),
        window->screen() ? window->screen()->name() : QStringLiteral("none"), target).arg(window->width()).arg(window->height());
}

// A window the compositor closes more than this often within one episode is
// left alone: something other than a missing output is closing it.
constexpr int maxAttempts = 5;
// Qt delivers the removal of an output, the moving of the windows and the
// close events in an order of its own; reopening waits until they are done,
// so a window that is going away with its screen is not brought back.
constexpr int settleMilliseconds = 250;
// How long after an output went a close still counts as the compositor's.
constexpr int removalWindowMilliseconds = 5000;
}

ScreenGuard::ScreenGuard(QObject *parent)
    : QObject(parent)
{
    m_reopen.setSingleShot(true);
    m_reopen.setInterval(settleMilliseconds);
    connect(&m_reopen, &QTimer::timeout, this, &ScreenGuard::reopen);

    connect(qGuiApp, &QGuiApplication::screenAdded, this, &ScreenGuard::refresh);
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, [this]() {
        m_sinceRemoval.start();
        refresh();
    });
    qGuiApp->installEventFilter(this);

    // The first list, with no signal.
    const auto all = QGuiApplication::screens();
    for (QScreen *screen : all) {
        if (!isPlaceholder(screen)) {
            m_screens.append(screen);
        }
    }
    m_available = !m_screens.isEmpty();
}

QVariantList ScreenGuard::screens() const
{
    QVariantList list;
    list.reserve(m_screens.size());
    for (QScreen *screen : m_screens) {
        list.append(QVariant::fromValue(info(screen)));
    }
    return list;
}

QObject *ScreenGuard::primary() const
{
    return m_screens.isEmpty() ? nullptr : info(m_screens.constFirst());
}

QObject *ScreenGuard::info(QScreen *screen) const
{
    QObject *&entry = m_infos[screen];
    if (!entry) {
        entry = new QQuickScreenInfo(const_cast<ScreenGuard *>(this), screen);
    }
    return entry;
}

QScreen *ScreenGuard::screenOf(QObject *object)
{
    if (auto *screenInfo = qobject_cast<QQuickScreenInfo *>(object)) {
        return screenInfo->wrappedScreen();
    }
    return qobject_cast<QScreen *>(object);
}

bool ScreenGuard::available() const
{
    return m_available;
}

bool ScreenGuard::isPlaceholder(const QScreen *screen)
{
    return screen && screen->handle() && screen->handle()->isPlaceholder();
}

void ScreenGuard::refresh()
{
    QList<QScreen *> real;
    const auto all = QGuiApplication::screens();
    for (QScreen *screen : all) {
        if (!isPlaceholder(screen)) {
            real.append(screen);
        }
    }
    const bool listChanged = real != m_screens;
    trace(QStringLiteral("refresh: %1 real screens, changed=%2").arg(real.size()).arg(listChanged));
    if (listChanged) {
        // The shell's windows go before their screens change. A window that
        // is given another screen while it exists is made again by Qt, and
        // that platform window draws before it has the layer-shell role (the
        // compositor then ends the connection). A destroyed window takes
        // its new screen as a plain property, and is made again by
        // showKept() in the order of the start: create, role, show.
        for (const auto &window : std::as_const(m_kept)) {
            if (window) {
                trace(QStringLiteral("destroy %1").arg(describe(window)));
                // Qt sends the show event before the platform window is
                // shown (QWindowPrivate::setVisible). A scene graph that is
                // still alive renders at once, and attaches a buffer to the
                // surface before the layer-shell role is made and
                // configured (a protocol error that ends the connection).
                // With nothing kept, the next show starts as the first one
                // did: the role first, the first frame after the configure.
                if (auto *quickWindow = qobject_cast<QQuickWindow *>(window.data())) {
                    quickWindow->setPersistentSceneGraph(false);
                    quickWindow->setPersistentGraphics(false);
                }
                window->setVisible(false);
                window->destroy();
            }
        }
        for (auto it = m_infos.begin(); it != m_infos.end();) {
            if (!real.contains(it.key())) {
                // The screen is gone: so is its Screen object, after the
                // bindings that read it have been told.
                it.value()->deleteLater();
                it = m_infos.erase(it);
            } else {
                ++it;
            }
        }
        m_screens = real;
        Q_EMIT screensChanged();
    }
    const bool available = !m_screens.isEmpty();
    if (available != m_available) {
        m_available = available;
        Q_EMIT availableChanged();
    }
    if (available) {
        if (listChanged) {
            // At once, in this call: the bindings of the windows have just
            // given them their new screens, which makes Qt create their
            // platform windows with an update request that is still waiting
            // from before. Shown here, the layer-shell role is made before
            // that request is served; shown later, the request draws a frame
            // first and the compositor ends the connection (the buffer comes
            // before the first configure).
            showKept();
        }
        if (!m_closed.isEmpty()) {
            reopenSoon();
        }
    }
}

void ScreenGuard::showKept()
{
    if (!m_available) {
        return;
    }
    for (const auto &window : std::as_const(m_kept)) {
        if (!window || window->isVisible()) {
            continue;
        }
        QScreen *target = nullptr;
        if (window->metaObject()->indexOfProperty("targetScreen") >= 0) {
            const QVariant wanted = window->property("targetScreen");
            target = screenOf(qvariant_cast<QObject *>(wanted));
            if (!target || !m_screens.contains(target)) {
                trace(QStringLiteral("skip %1: target %2 (%3)").arg(describe(window), target ? target->name() : QStringLiteral("none"), QString::fromLatin1(wanted.typeName())));
                if (m_screens.size() != 1) {
                    // Its screen is gone; it goes away with its panel.
                    continue;
                }
                // With one output every window belongs on it, whatever its
                // binding says after the last output was gone and back.
                target = m_screens.constFirst();
            }
        } else {
            target = m_screens.constFirst();
        }
        // Qt picks the screen of a new platform window from the window's
        // position when the position is outside the screen it was given
        // (QWindowPrivate::screenForGeometry). The windows are made at the
        // origin of the first screen; on a screen that starts further right
        // or lower they would be put back on that first screen.
        window->setPosition(target->geometry().topLeft());
        if (window->screen() != target) {
            window->setScreen(target);
        }
        trace(QStringLiteral("show %1 on %2").arg(describe(window), target->name()));
        window->setVisible(true);
        if (auto *quickWindow = qobject_cast<QQuickWindow *>(window.data())) {
            // Back to the normal: the scene graph stays while the window is
            // hidden for a moment.
            quickWindow->setPersistentSceneGraph(true);
            quickWindow->setPersistentGraphics(true);
        }
    }
}

void ScreenGuard::keep(QWindow *window)
{
    if (window && !m_kept.contains(window)) {
        m_kept.append(window);
    }
    trackWindow(window);
    learnLayerShell(window);
}

void ScreenGuard::keepRole(QWindow *window)
{
    if (window && !m_roleOnly.contains(window)) {
        m_roleOnly.append(window);
    }
    trackWindow(window);
    learnLayerShell(window);
}

void ScreenGuard::trackWindow(QWindow *window)
{
    if (!window || m_registered.contains(window)) {
        return;
    }
    m_registered.insert(window);
    connect(window, &QObject::destroyed, this, [this, window]() {
        forgetWindow(window);
    });
}

void ScreenGuard::forgetWindow(const QWindow *window)
{
    m_registered.remove(window);

    const auto removeWindow = [window](auto &windows) {
        for (auto it = windows.begin(); it != windows.end();) {
            if (!*it || it->data() == window) {
                it = windows.erase(it);
            } else {
                ++it;
            }
        }
    };
    removeWindow(m_kept);
    removeWindow(m_roleOnly);

    for (auto it = m_closed.begin(); it != m_closed.end();) {
        if (!it->window || it->window.data() == window) {
            it = m_closed.erase(it);
        } else {
            ++it;
        }
    }
    m_history.remove(window);
}

bool ScreenGuard::hasRole(const QWindow *window) const
{
    for (const auto &kept : m_kept) {
        if (kept == window) {
            return true;
        }
    }
    for (const auto &kept : m_roleOnly) {
        if (kept == window) {
            return true;
        }
    }
    return false;
}

void ScreenGuard::learnLayerShell(QWindow *window)
{
    if (m_layerShell || !window) {
        return;
    }
    auto *waylandWindow = dynamic_cast<QtWaylandClient::QWaylandWindow *>(window->handle());
    if (!waylandWindow || !waylandWindow->shellIntegration()) {
        return;
    }
    // The layer-shell one is the one that is not the display's own.
    if (waylandWindow->shellIntegration() != waylandWindow->display()->shellIntegration()) {
        m_layerShell = waylandWindow->shellIntegration();
    }
}

bool ScreenGuard::eventFilter(QObject *watched, QEvent *event)
{
    if (tracing()) {
        const auto type = event->type();
        if (type == QEvent::PlatformSurface || type == QEvent::Show || type == QEvent::Hide || type == QEvent::Close || type == QEvent::Expose) {
            if (auto *traced = qobject_cast<QWindow *>(watched)) {
                if (hasRole(traced)) {
                    trace(QStringLiteral("event %1 %2").arg(int(type)).arg(describe(traced)));
                }
            }
        }
    }
    if (event->type() == QEvent::PlatformSurface && m_layerShell) {
        auto *window = qobject_cast<QWindow *>(watched);
        auto *surfaceEvent = static_cast<QPlatformSurfaceEvent *>(event);
        if (window && surfaceEvent->surfaceEventType() == QPlatformSurfaceEvent::SurfaceCreated && hasRole(window)) {
            if (auto *waylandWindow = dynamic_cast<QtWaylandClient::QWaylandWindow *>(window->handle())) {
                if (waylandWindow->shellIntegration() != m_layerShell) {
                    waylandWindow->setShellIntegration(m_layerShell);
                }
            }
        }
    }
    // Only the close the compositor asked for: LayerShellQt closes the
    // window when its layer surface is dismissed. A hide the shell asks for
    // itself sends no close event.
    if (event->type() == QEvent::Close && event->spontaneous() && m_sinceRemoval.isValid()
        && m_sinceRemoval.elapsed() < removalWindowMilliseconds) {
        auto *window = qobject_cast<QWindow *>(watched);
        if (window && m_kept.contains(window)) {
            bool known = false;
            for (Closed &closed : m_closed) {
                if (closed.window == window) {
                    known = true;
                    break;
                }
            }
            if (!known) {
                Closed closed;
                closed.window = window;
                // Closed again soon after being opened again: part of the same run.
                const History history = m_history.value(window);
                const qint64 now = QDateTime::currentMSecsSinceEpoch();
                closed.attempts = now - history.last < 2000 ? history.streak : 0;
                m_closed.append(closed);
            }
            if (m_available) {
                reopenSoon();
            }
        }
    }
    return QObject::eventFilter(watched, event);
}

void ScreenGuard::reopenSoon()
{
    m_reopen.start();
}

void ScreenGuard::reopen()
{
    if (!m_available) {
        return;
    }
    showKept();
    QList<Closed> keep;
    for (Closed &closed : m_closed) {
        QWindow *window = closed.window;
        if (!window) {
            continue;
        }
        // The screen the window was made for, which its own QML says
        // (targetScreen). One whose output is gone has none left: it goes
        // away with its output and is not brought back here.
        QScreen *target = nullptr;
        if (window->metaObject()->indexOfProperty("targetScreen") >= 0) {
            target = screenOf(qvariant_cast<QObject *>(window->property("targetScreen")));
            if (!target || !m_screens.contains(target)) {
                continue;
            }
        } else {
            target = m_screens.constFirst();
        }
        if (++closed.attempts > maxAttempts) {
            continue;
        }
        if (window->screen() != target) {
            window->setScreen(target);
        }
        window->setVisible(true);
        m_history[window] = {QDateTime::currentMSecsSinceEpoch(), closed.attempts};
        // A window that is still not visible is tried again on the next
        // change; one that is, is done.
        if (!window->isVisible()) {
            keep.append(closed);
        }
    }
    m_closed = keep;
}
