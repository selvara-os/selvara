/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The two Wayland objects the keyboard needs on Qt's connection: KWin's
// fake input, which types, and a wl_keyboard of its own, which receives the
// compositor's keymap (no focus is needed for that).

#pragma once

#include "keylogic.h"

#include <QObject>

#include <xkbcommon/xkbcommon.h>

struct org_kde_kwin_fake_input;
struct wl_display;
struct wl_keyboard;
struct wl_registry;
struct wl_seat;

class Compositor : public QObject
{
    Q_OBJECT

public:
    explicit Compositor(QObject *parent = nullptr);
    ~Compositor() override;

    // Whether KWin granted the typing interface to this program.
    bool canType() const;
    void send(const QList<KeyLogic::Event> &events);
    xkb_keymap *keymap() const;

    // Called by the Wayland listeners.
    void bind(wl_registry *registry, uint32_t name, const char *interface, uint32_t version);
    void seatCapabilities(uint32_t capabilities);
    void readKeymap(uint32_t format, int fd, uint32_t size);

Q_SIGNALS:
    void keymapChanged();

private:
    wl_display *m_display = nullptr;
    wl_registry *m_registry = nullptr;
    wl_seat *m_seat = nullptr;
    wl_keyboard *m_keyboard = nullptr;
    org_kde_kwin_fake_input *m_input = nullptr;
    xkb_context *m_context = nullptr;
    xkb_keymap *m_keymap = nullptr;
};
