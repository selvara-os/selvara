/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "glassarea.h"
#include "x11shellwindows.h"

#include "wayland-blur-client-protocol.h"
#include "wayland-contrast-client-protocol.h"

#include <KWindowEffects>

#include <QGuiApplication>
#include <QHash>
#include <QMutex>
#include <QQuickWindow>
#include <QSet>
#include <qpa/qplatformnativeinterface.h>

#include <wayland-client.h>

#include <cmath>
#include <cstring>

// Why not KWindowEffects: it sends a new blur object from the GUI thread
// while Qt Quick's render thread may commit the surface at the same time.
// When the commit falls between the object's creation and its region,
// KWin takes a blur object without a region, which it reads as "blur the
// whole surface", and keeps it until the next change: the dock surface
// (a quarter of the screen) flickered blurred while the pointer moved over
// the dock (ADR-0210). Here every request is sent during the scene graph's
// synchronization, when the GUI thread waits and the render thread has not
// committed the frame yet, so the region always arrives complete and with
// the frame it was computed for.
//
// Two rules keep every request on a live object (Nightly 2, P0-7):
// - Nothing Qt owns is cached. The wl_surface and the wl_compositor are
//   asked from Qt at the moment of each request. A hidden window has
//   destroyed its surface, and a request naming it is a protocol error
//   that ends the shell ("invalid arguments for
//   org_kde_kwin_blur_manager.unset").
// - When KWin restarts, Qt reconnects (QT_WAYLAND_RECONNECT, set by
//   startplasma) on a new wl_display and destroys its old globals, among
//   them the wl_compositor: a cached pointer to it crashed the render
//   thread in wl_proxy_marshal_flags. Everything bound here belongs to
//   one connection and is dropped, never touched again, once Qt's display
//   changes; Qt never frees the old wl_display, so its address cannot
//   come back for the new one.

namespace
{
// The blur and contrast managers, bound on a private event queue of one
// Wayland connection.
struct Globals {
    wl_display *display = nullptr;
    wl_event_queue *queue = nullptr;
    org_kde_kwin_blur_manager *blur = nullptr;
    org_kde_kwin_contrast_manager *contrast = nullptr;
};

void onGlobal(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    auto globals = static_cast<Globals *>(data);
    if (std::strcmp(interface, org_kde_kwin_blur_manager_interface.name) == 0) {
        globals->blur = static_cast<org_kde_kwin_blur_manager *>(wl_registry_bind(registry, name, &org_kde_kwin_blur_manager_interface, 1));
    } else if (std::strcmp(interface, org_kde_kwin_contrast_manager_interface.name) == 0) {
        globals->contrast = static_cast<org_kde_kwin_contrast_manager *>(
            wl_registry_bind(registry, name, &org_kde_kwin_contrast_manager_interface, std::min<uint32_t>(version, 1)));
    }
}

void onGlobalRemove(void *, wl_registry *, uint32_t)
{
}

const wl_registry_listener registryListener = {onGlobal, onGlobalRemove};

QNativeInterface::QWaylandApplication *waylandApplication()
{
    return X11ShellWindows::isActive() ? nullptr : qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>();
}

// Qt's wl_compositor right now: Qt replaces it when it reconnects.
wl_compositor *compositor()
{
    auto wayland = waylandApplication();
    return wayland ? wayland->compositor() : nullptr;
}

// The window's wl_surface right now, or null while it has none (hidden,
// or being recreated after a reconnection).
wl_surface *surfaceOf(QWindow *window)
{
    if (X11ShellWindows::isActive() || !window || !window->handle()) {
        return nullptr;
    }
    auto native = QGuiApplication::platformNativeInterface();
    return native ? static_cast<wl_surface *>(native->nativeResourceForWindow("surface", window)) : nullptr;
}

void forgetObjects();

// The managers of the current connection, bound on first use and again
// after Qt reconnected. Called with the mutex held.
const Globals &globals()
{
    static Globals state;
    auto wayland = waylandApplication();
    wl_display *display = wayland ? wayland->display() : nullptr;
    if (display == state.display) {
        return state;
    }
    // A new connection: what was bound on the old one is left alone. Its
    // proxies stay allocated with Qt's abandoned wl_display, so leaking
    // them is safe, and destroying them would write to a dead socket.
    state = Globals();
    state.display = display;
    forgetObjects();
    if (!display) {
        return state;
    }
    state.queue = wl_display_create_queue(display);
    auto wrapper = static_cast<wl_display *>(wl_proxy_create_wrapper(display));
    wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(wrapper), state.queue);
    wl_registry *registry = wl_display_get_registry(wrapper);
    wl_proxy_wrapper_destroy(wrapper);
    wl_registry_add_listener(registry, &registryListener, &state);
    wl_display_roundtrip_queue(display, state.queue);
    wl_registry_destroy(registry);
    return state;
}

// The smallest side of a blur region: sixteen pixels survive the four
// halvings of the strongest blur.
constexpr int minimumBlurSide = 16;

// A rounded rectangle as a region: whole rows, with the corner rows inset
// along the circle. The region never reaches outside the shape: the inset
// rounds towards the centre, so no row of the blur (and of the contrast
// behind it) shows past the rounded corner, where the surface is
// transparent and the blur would draw a square.
QRegion roundedRegion(const QRect &rect, int radius)
{
    radius = std::min({radius, rect.width() / 2, rect.height() / 2});
    if (radius <= 0) {
        return QRegion(rect);
    }
    QRegion region(rect.adjusted(0, radius, 0, -radius));
    for (int row = 0; row < radius; ++row) {
        const double dy = radius - row - 0.5;
        const int inset = radius - int(std::floor(std::sqrt(double(radius) * radius - dy * dy)));
        region += QRect(rect.left() + inset, rect.top() + row, rect.width() - 2 * inset, 1);
        region += QRect(rect.left() + inset, rect.bottom() - row, rect.width() - 2 * inset, 1);
    }
    return region;
}

// What one window has asked KWin for. The surface is kept only to tell
// when the window got a new one; requests always name the surface Qt
// gives at that moment.
struct WindowState {
    QSet<GlassArea *> areas;
    QMetaObject::Connection syncConnection;
    QMetaObject::Connection hideConnection;
    wl_surface *surface = nullptr;
    org_kde_kwin_blur *blur = nullptr;
    org_kde_kwin_contrast *contrast = nullptr;
    QRegion applied;
};

QMutex mutex;

QHash<QQuickWindow *, WindowState> &windows()
{
    static QHash<QQuickWindow *, WindowState> states;
    return states;
}

// The connection changed: every object of every window belonged to the
// old one.
void forgetObjects()
{
    for (WindowState &state : windows()) {
        state.surface = nullptr;
        state.blur = nullptr;
        state.contrast = nullptr;
        state.applied = QRegion();
    }
}

void releaseObjects(WindowState &state)
{
    if (state.blur) {
        org_kde_kwin_blur_release(state.blur);
        state.blur = nullptr;
    }
    if (state.contrast) {
        org_kde_kwin_contrast_release(state.contrast);
        state.contrast = nullptr;
    }
}

wl_region *createRegion(wl_compositor *compositor, const QRegion &region)
{
    wl_region *result = wl_compositor_create_region(compositor);
    for (const QRect &rect : region) {
        wl_region_add(result, rect.x(), rect.y(), rect.width(), rect.height());
    }
    return result;
}

// X11 (ADR-0219): the region is a window property that KWin reads when it
// changes; no commit can come between, so KWindowEffects serves, from the
// GUI thread after each animation step.
void synchronizeX11(QQuickWindow *window)
{
    QMutexLocker lock(&mutex);
    auto it = windows().find(window);
    if (it == windows().end()) {
        return;
    }
    QRegion region;
    for (const GlassArea *area : std::as_const(it->areas)) {
        region += area->region();
    }
    region &= QRect(0, 0, window->width(), window->height());
    if (region == it->applied) {
        return;
    }
    it->applied = region;
    const bool enable = !region.isEmpty();
    KWindowEffects::enableBlurBehind(window, enable, region);
    KWindowEffects::enableBackgroundContrast(window, enable, 1.0, 1.0, 1.6, region);
}

// Runs while the window's scene is synchronized: on the render thread with
// the GUI thread waiting, or on the GUI thread with the basic render loop.
void synchronize(QQuickWindow *window)
{
    QMutexLocker lock(&mutex);
    auto it = windows().find(window);
    if (it == windows().end()) {
        return;
    }
    const Globals &bound = globals();
    WindowState &state = *it;
    wl_compositor *wlCompositor = compositor();
    if (!bound.blur || !wlCompositor) {
        return;
    }

    wl_surface *surface = surfaceOf(window);
    if (surface != state.surface) {
        // A window shown again has a new surface; the objects of the old one
        // are gone with it.
        releaseObjects(state);
        state.surface = surface;
        state.applied = QRegion();
    }
    if (!surface) {
        return;
    }

    QRegion region;
    for (const GlassArea *area : std::as_const(state.areas)) {
        region += area->region();
    }
    // Only what lies on the surface: a region outside it (a panel sliding
    // out of its window) makes KWin's blur ask for an offscreen buffer of no
    // size (Nightly 4, item 71).
    region &= QRect(0, 0, window->width(), window->height());
    // KWin 6.3.6 halves the size of the region once for every blur pass,
    // without a lower bound: a sliver a few pixels high or wide (a panel
    // almost out of its window) makes it allocate textures of no size,
    // which fails with GL errors and a missing blur (F54). Nothing of a
    // sliver that thin shows, so it is not asked for.
    const QRect bounds = region.boundingRect();
    if (bounds.width() < minimumBlurSide || bounds.height() < minimumBlurSide) {
        region = QRegion();
    }
    if (region == state.applied && (state.blur || region.isEmpty())) {
        return;
    }
    state.applied = region;
    releaseObjects(state);

    if (region.isEmpty()) {
        org_kde_kwin_blur_manager_unset(bound.blur, surface);
        if (bound.contrast) {
            org_kde_kwin_contrast_manager_unset(bound.contrast, surface);
        }
        return;
    }

    wl_region *wlRegion = createRegion(wlCompositor, region);
    state.blur = org_kde_kwin_blur_manager_create(bound.blur, surface);
    org_kde_kwin_blur_set_region(state.blur, wlRegion);
    org_kde_kwin_blur_commit(state.blur);
    if (bound.contrast) {
        // A light boost of saturation keeps the colours behind lively, as on
        // macOS; contrast and intensity stay neutral.
        state.contrast = org_kde_kwin_contrast_manager_create(bound.contrast, surface);
        org_kde_kwin_contrast_set_region(state.contrast, wlRegion);
        org_kde_kwin_contrast_set_contrast(state.contrast, wl_fixed_from_double(1.0));
        org_kde_kwin_contrast_set_intensity(state.contrast, wl_fixed_from_double(1.0));
        org_kde_kwin_contrast_set_saturation(state.contrast, wl_fixed_from_double(1.6));
        org_kde_kwin_contrast_commit(state.contrast);
    }
    wl_region_destroy(wlRegion);
}
}

GlassArea::GlassArea(QQuickItem *parent)
    : QQuickItem(parent)
{
}

GlassArea::~GlassArea()
{
    attach(nullptr);
}

qreal GlassArea::radius() const
{
    return m_radius;
}

void GlassArea::setRadius(qreal radius)
{
    if (qFuzzyCompare(radius, m_radius)) {
        return;
    }
    m_radius = radius;
    Q_EMIT radiusChanged();
    if (m_window) {
        m_window->update();
    }
}

bool GlassArea::active() const
{
    return m_active;
}

void GlassArea::setActive(bool active)
{
    if (active == m_active) {
        return;
    }
    m_active = active;
    Q_EMIT activeChanged();
    if (m_window) {
        m_window->update();
    }
}

QRectF GlassArea::span() const
{
    return m_span;
}

void GlassArea::setSpan(const QRectF &span)
{
    if (span == m_span) {
        return;
    }
    m_span = span;
    Q_EMIT spanChanged();
    if (m_window) {
        m_window->update();
    }
}

void GlassArea::itemChange(ItemChange change, const ItemChangeData &value)
{
    if (change == ItemSceneChange) {
        attach(value.window);
    } else if (change == ItemVisibleHasChanged && m_window) {
        m_window->update();
    }
    QQuickItem::itemChange(change, value);
}

void GlassArea::attach(QQuickWindow *window)
{
    if (m_window == window) {
        return;
    }
    QMutexLocker lock(&mutex);
    const Globals &bound = globals();
    if (m_window) {
        QQuickWindow *old = m_window;
        auto it = windows().find(old);
        if (it != windows().end()) {
            it->areas.remove(this);
            if (it->areas.isEmpty()) {
                QObject::disconnect(it->syncConnection);
                QObject::disconnect(it->hideConnection);
                if (X11ShellWindows::isActive()) {
                    KWindowEffects::enableBlurBehind(old, false);
                    KWindowEffects::enableBackgroundContrast(old, false);
                }
                releaseObjects(*it);
                // Only the surface the window still has: a popup closed
                // before its content goes has destroyed the one blurred.
                wl_surface *surface = surfaceOf(old);
                if (surface && surface == it->surface && !it->applied.isEmpty()) {
                    if (bound.blur) {
                        org_kde_kwin_blur_manager_unset(bound.blur, surface);
                    }
                    if (bound.contrast) {
                        org_kde_kwin_contrast_manager_unset(bound.contrast, surface);
                    }
                }
                windows().erase(it);
            }
            old->update();
        }
    }
    m_window = window;
    if (window) {
        WindowState &state = windows()[window];
        if (state.areas.isEmpty() && X11ShellWindows::isActive()) {
            state.syncConnection = QObject::connect(window, &QQuickWindow::afterAnimating, window, [window] {
                synchronizeX11(window);
            });
        } else if (state.areas.isEmpty()) {
            state.syncConnection = QObject::connect(
                window,
                &QQuickWindow::beforeSynchronizing,
                window,
                [window] {
                    synchronize(window);
                },
                Qt::DirectConnection);
            // Hidden, the window destroys its surface: forget it at once,
            // so that nothing names it again, even if the next surface
            // happens to get the same address.
            state.hideConnection = QObject::connect(window, &QWindow::visibleChanged, window, [window](bool visible) {
                if (visible) {
                    return;
                }
                QMutexLocker lock(&mutex);
                globals();
                auto it = windows().find(window);
                if (it != windows().end()) {
                    releaseObjects(*it);
                    it->surface = nullptr;
                    it->applied = QRegion();
                }
            });
        }
        state.areas.insert(this);
        window->update();
    }
}

QRegion GlassArea::region() const
{
    if (!m_active || !isVisible() || width() <= 0 || height() <= 0) {
        return {};
    }
    qreal opacity = 1;
    for (const QQuickItem *item = this; item; item = item->parentItem()) {
        opacity *= item->opacity();
    }
    // A surface fading out stops blurring before it is gone: the blur
    // cannot fade with it, and behind a faint panel it stands out as an
    // empty box.
    if (opacity < 0.3) {
        return {};
    }
    const QRectF scene = mapRectToScene(QRectF(0, 0, width(), height()));
    // Inside the shape, never outside: the rectangle rounds inwards, and the
    // radius follows a scale of the parents (a panel opening grows).
    const QRect inner(QPoint(int(std::ceil(scene.left())), int(std::ceil(scene.top()))),
                      QPoint(int(std::floor(scene.right())) - 1, int(std::floor(scene.bottom())) - 1));
    const qreal ratio = scene.width() / width();
    const int radius = int(std::lround(m_radius * ratio));
    // A steady or moving panel usually changes neither its rounded size
    // nor radius. Reuse its local outline rather than rebuilding every row.
    if (inner.size() != m_cachedRegionSize || radius != m_cachedRegionRadius) {
        m_cachedRegionSize = inner.size();
        m_cachedRegionRadius = radius;
        m_cachedLocalRegion = roundedRegion(QRect(QPoint(), inner.size()), radius);
    }
    QRegion result = m_cachedLocalRegion.translated(inner.topLeft());
    if (!m_span.isEmpty() && !result.isEmpty()) {
        const QRect span = m_span.toAlignedRect();
        result += QRect(span.topLeft(), QSize(1, 1));
        result += QRect(span.bottomRight(), QSize(1, 1));
    }
    return result;
}
