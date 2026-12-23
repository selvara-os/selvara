/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "compositor.h"

#include <KLocalizedString>

#include <QGuiApplication>

#include <sys/mman.h>
#include <unistd.h>

#include <algorithm>
#include <cstring>

#include <wayland-client.h>

#include "wayland-fake-input-client-protocol.h"

namespace
{
void global(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    static_cast<Compositor *>(data)->bind(registry, name, interface, version);
}
void globalRemove(void *, wl_registry *, uint32_t)
{
}
const wl_registry_listener registryListener = {global, globalRemove};

void capabilities(void *data, wl_seat *, uint32_t value)
{
    static_cast<Compositor *>(data)->seatCapabilities(value);
}
void seatName(void *, wl_seat *, const char *)
{
}
const wl_seat_listener seatListener = {capabilities, seatName};

void keymap(void *data, wl_keyboard *, uint32_t format, int32_t fd, uint32_t size)
{
    static_cast<Compositor *>(data)->readKeymap(format, fd, size);
}
// The keyboard never has the focus: these are never of interest.
void enter(void *, wl_keyboard *, uint32_t, wl_surface *, wl_array *)
{
}
void leave(void *, wl_keyboard *, uint32_t, wl_surface *)
{
}
void key(void *, wl_keyboard *, uint32_t, uint32_t, uint32_t, uint32_t)
{
}
void modifiers(void *, wl_keyboard *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t)
{
}
void repeatInfo(void *, wl_keyboard *, int32_t, int32_t)
{
}
const wl_keyboard_listener keyboardListener = {keymap, enter, leave, key, modifiers, repeatInfo};
}

Compositor::Compositor(QObject *parent)
    : QObject(parent)
    , m_context(xkb_context_new(XKB_CONTEXT_NO_FLAGS))
{
    const auto *wayland = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>();
    if (!wayland) {
        return;
    }
    m_display = wayland->display();
    m_registry = wl_display_get_registry(m_display);
    wl_registry_add_listener(m_registry, &registryListener, this);
    // Globals, then the seat's capabilities, then the keymap.
    wl_display_roundtrip(m_display);
    if (m_input) {
        const QByteArray application = QByteArrayLiteral("@DISTRO_ID@-keyboard");
        const QByteArray reason = i18nc("@info why the program may type", "Type with the on-screen keyboard").toUtf8();
        org_kde_kwin_fake_input_authenticate(m_input, application.constData(), reason.constData());
    }
    wl_display_roundtrip(m_display);
    wl_display_roundtrip(m_display);
}

Compositor::~Compositor()
{
    if (m_input) {
        if (org_kde_kwin_fake_input_get_version(m_input) >= ORG_KDE_KWIN_FAKE_INPUT_DESTROY_SINCE_VERSION) {
            org_kde_kwin_fake_input_destroy(m_input);
        }
        wl_display_flush(m_display);
    }
    xkb_keymap_unref(m_keymap);
    xkb_context_unref(m_context);
}

void Compositor::bind(wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    if (std::strcmp(interface, org_kde_kwin_fake_input_interface.name) == 0
        && version >= ORG_KDE_KWIN_FAKE_INPUT_KEYBOARD_KEY_SINCE_VERSION) {
        m_input = static_cast<org_kde_kwin_fake_input *>(
            wl_registry_bind(registry, name, &org_kde_kwin_fake_input_interface, std::min(version, 5u)));
    } else if (std::strcmp(interface, wl_seat_interface.name) == 0 && !m_seat) {
        m_seat = static_cast<wl_seat *>(wl_registry_bind(registry, name, &wl_seat_interface, std::min(version, 5u)));
        wl_seat_add_listener(m_seat, &seatListener, this);
    }
}

void Compositor::seatCapabilities(uint32_t value)
{
    if ((value & WL_SEAT_CAPABILITY_KEYBOARD) && !m_keyboard) {
        m_keyboard = wl_seat_get_keyboard(m_seat);
        wl_keyboard_add_listener(m_keyboard, &keyboardListener, this);
        wl_display_flush(m_display);
    }
}

void Compositor::readKeymap(uint32_t format, int fd, uint32_t size)
{
    if (format == WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1 && size > 0) {
        void *map = mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0);
        if (map != MAP_FAILED) {
            const char *source = static_cast<const char *>(map);
            xkb_keymap *next = xkb_keymap_new_from_buffer(m_context, source, strnlen(source, size),
                                                          XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
            munmap(map, size);
            if (next) {
                xkb_keymap_unref(m_keymap);
                m_keymap = next;
                Q_EMIT keymapChanged();
            }
        }
    }
    close(fd);
}

bool Compositor::canType() const
{
    return m_input != nullptr;
}

void Compositor::send(const QList<KeyLogic::Event> &events)
{
    if (!m_input) {
        return;
    }
    for (const KeyLogic::Event &event : events) {
        org_kde_kwin_fake_input_keyboard_key(m_input, event.code,
                                             event.pressed ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED);
    }
    wl_display_flush(m_display);
}

xkb_keymap *Compositor::keymap() const
{
    return m_keymap;
}
