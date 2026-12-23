/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// What the keys show, read from the compositor's own XKB keymap, so that
// they match the layout, variant and options in use.

#pragma once

#include <QString>

#include <xkbcommon/xkbcommon.h>

namespace KeyLabels
{
// The character a key types at a level; empty when it types none. Dead
// keys show their accent. A level without a symbol shows the plain one.
QString text(xkb_keymap *keymap, int group, int code, bool shift, bool altGr);
// The keysym of a key without modifiers.
xkb_keysym_t keysym(xkb_keymap *keymap, int group, int code);
// Whether the layout has a third level on the right Alt key.
bool hasAltGr(xkb_keymap *keymap, int group);
// Whether the extra key of ISO keyboards types something that no other
// key offers in the same way.
bool hasIsoKey(xkb_keymap *keymap, int group);
}
