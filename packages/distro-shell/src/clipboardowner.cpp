/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "clipboardowner.h"

#include "wayland-wlr-data-control-unstable-v1-client-protocol.h"

#include <QGuiApplication>
#include <QThreadPool>

#include <qpa/qplatformnativeinterface.h>

#include <wayland-client.h>

#include <cerrno>
#include <cstring>
#include <memory>
#include <unistd.h>

namespace
{
struct Source {
    zwlr_data_control_source_v1 *source = nullptr;
    QList<ClipboardOwner::Format> formats;
};

struct State {
    wl_display *display = nullptr;
    zwlr_data_control_manager_v1 *manager = nullptr;
    zwlr_data_control_device_v1 *device = nullptr;
    wl_seat *seat = nullptr;
    // The offer this process made and has not lost.
    Source *current = nullptr;
};

State state;

void onGlobal(void *, wl_registry *registry, uint32_t name, const char *interface, uint32_t)
{
    if (std::strcmp(interface, zwlr_data_control_manager_v1_interface.name) == 0 && !state.manager) {
        state.manager = static_cast<zwlr_data_control_manager_v1 *>(wl_registry_bind(registry, name, &zwlr_data_control_manager_v1_interface, 1));
    }
}
void onGlobalRemove(void *, wl_registry *, uint32_t)
{
}
const wl_registry_listener registryListener = {onGlobal, onGlobalRemove};

// The device receives offers of other applications: they are not used here.
void onDataOffer(void *, zwlr_data_control_device_v1 *, zwlr_data_control_offer_v1 *offer)
{
    zwlr_data_control_offer_v1_destroy(offer);
}
void onSelection(void *, zwlr_data_control_device_v1 *, zwlr_data_control_offer_v1 *)
{
}
void onFinished(void *, zwlr_data_control_device_v1 *)
{
}
void onPrimarySelection(void *, zwlr_data_control_device_v1 *, zwlr_data_control_offer_v1 *)
{
}
const zwlr_data_control_device_v1_listener deviceListener = {onDataOffer, onSelection, onFinished, onPrimarySelection};

void onSend(void *data, zwlr_data_control_source_v1 *, const char *mime, int32_t fd)
{
    const auto *source = static_cast<Source *>(data);
    QByteArray bytes;
    for (const auto &format : source->formats) {
        if (format.mime == QString::fromUtf8(mime)) {
            bytes = format.data;
            break;
        }
    }
    // A large picture must not block the shell if the reader is slow.
    QThreadPool::globalInstance()->start([bytes, fd] {
        qsizetype written = 0;
        while (written < bytes.size()) {
            const ssize_t count = ::write(fd, bytes.constData() + written, size_t(bytes.size() - written));
            if (count < 0) {
                if (errno == EINTR) {
                    continue;
                }
                break;
            }
            written += count;
        }
        ::close(fd);
    });
}

void onCancelled(void *data, zwlr_data_control_source_v1 *proxy)
{
    auto *source = static_cast<Source *>(data);
    if (state.current == source) {
        state.current = nullptr;
    }
    zwlr_data_control_source_v1_destroy(proxy);
    delete source;
}
const zwlr_data_control_source_v1_listener sourceListener = {onSend, onCancelled};

bool connectToCompositor()
{
    auto *wayland = qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr;
    if (!wayland || !wayland->display() || !wayland->seat()) {
        return false;
    }
    // Qt replaces its display when the session restarts the compositor.
    if (state.display != wayland->display() || state.seat != wayland->seat()) {
        state = State();
        state.display = wayland->display();
        state.seat = wayland->seat();
    }
    if (state.device) {
        return true;
    }
    wl_registry *registry = wl_display_get_registry(state.display);
    wl_registry_add_listener(registry, &registryListener, nullptr);
    wl_display_roundtrip(state.display);
    wl_registry_destroy(registry);
    if (!state.manager) {
        return false;
    }
    state.device = zwlr_data_control_manager_v1_get_data_device(state.manager, state.seat);
    zwlr_data_control_device_v1_add_listener(state.device, &deviceListener, nullptr);
    return true;
}
}

namespace ClipboardOwner
{
bool offer(const QList<Format> &formats)
{
    if (!connectToCompositor()) {
        return false;
    }
    auto *source = new Source;
    source->formats = formats;
    source->source = zwlr_data_control_manager_v1_create_data_source(state.manager);
    zwlr_data_control_source_v1_add_listener(source->source, &sourceListener, source);
    for (const Format &format : formats) {
        zwlr_data_control_source_v1_offer(source->source, format.mime.toUtf8().constData());
    }
    // The previous source of ours is cancelled by the compositor.
    state.current = source;
    zwlr_data_control_device_v1_set_selection(state.device, source->source);
    wl_display_flush(state.display);
    return true;
}

bool active()
{
    return state.current != nullptr;
}

QByteArray data(const QString &mime)
{
    if (state.current) {
        for (const auto &format : std::as_const(state.current->formats)) {
            if (format.mime == mime) {
                return format.data;
            }
        }
    }
    return {};
}

void clear()
{
    if (state.current && state.device) {
        zwlr_data_control_device_v1_set_selection(state.device, nullptr);
        wl_display_flush(state.display);
    }
}
}
