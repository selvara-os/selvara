/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "keylabels.h"

#include <linux/input-event-codes.h>
#include <xkbcommon/xkbcommon-keysyms.h>

#include <memory>

namespace KeyLabels
{
namespace
{
// XKB keycodes are evdev codes plus 8.
constexpr int Offset = 8;

QString deadKey(xkb_keysym_t sym)
{
    switch (sym) {
    case XKB_KEY_dead_grave:
        return QStringLiteral("`");
    case XKB_KEY_dead_acute:
        return QStringLiteral("\u00b4");
    case XKB_KEY_dead_circumflex:
        return QStringLiteral("^");
    case XKB_KEY_dead_tilde:
        return QStringLiteral("~");
    case XKB_KEY_dead_diaeresis:
        return QStringLiteral("\u00a8");
    case XKB_KEY_dead_cedilla:
        return QStringLiteral("\u00b8");
    case XKB_KEY_dead_abovering:
        return QStringLiteral("\u00b0");
    case XKB_KEY_dead_macron:
        return QStringLiteral("\u00af");
    case XKB_KEY_dead_caron:
        return QStringLiteral("\u02c7");
    case XKB_KEY_dead_breve:
        return QStringLiteral("\u02d8");
    case XKB_KEY_dead_ogonek:
        return QStringLiteral("\u02db");
    case XKB_KEY_dead_doubleacute:
        return QStringLiteral("\u02dd");
    case XKB_KEY_dead_abovedot:
        return QStringLiteral("\u02d9");
    default:
        return {};
    }
}
}

QString text(xkb_keymap *keymap, int group, int code, bool shift, bool altGr)
{
    if (!keymap) {
        return {};
    }
    const std::unique_ptr<xkb_state, decltype(&xkb_state_unref)> state(xkb_state_new(keymap), &xkb_state_unref);
    xkb_mod_mask_t mods = 0;
    const auto add = [&](const char *name) {
        const xkb_mod_index_t index = xkb_keymap_mod_get_index(keymap, name);
        if (index != XKB_MOD_INVALID) {
            mods |= 1u << index;
        }
    };
    if (shift) {
        add(XKB_MOD_NAME_SHIFT);
    }
    if (altGr) {
        add("Mod5");
    }
    xkb_state_update_mask(state.get(), mods, 0, 0, 0, 0, group);
    const xkb_keysym_t sym = xkb_state_key_get_one_sym(state.get(), code + Offset);
    const QString dead = deadKey(sym);
    if (!dead.isEmpty()) {
        return dead;
    }
    char buffer[16] = {};
    xkb_state_key_get_utf8(state.get(), code + Offset, buffer, sizeof(buffer));
    const QString result = QString::fromUtf8(buffer);
    if (!result.isEmpty() && result.at(0).isPrint()) {
        return result;
    }
    return shift || altGr ? text(keymap, group, code, false, false) : QString();
}

xkb_keysym_t keysym(xkb_keymap *keymap, int group, int code)
{
    if (!keymap) {
        return XKB_KEY_NoSymbol;
    }
    const xkb_keysym_t *syms = nullptr;
    const xkb_layout_index_t layouts = xkb_keymap_num_layouts_for_key(keymap, code + Offset);
    if (layouts == 0) {
        return XKB_KEY_NoSymbol;
    }
    const int count = xkb_keymap_key_get_syms_by_level(keymap, code + Offset, group < int(layouts) ? group : 0, 0, &syms);
    return count > 0 ? syms[0] : XKB_KEY_NoSymbol;
}

bool hasAltGr(xkb_keymap *keymap, int group)
{
    return keysym(keymap, group, KEY_RIGHTALT) == XKB_KEY_ISO_Level3_Shift;
}

bool hasIsoKey(xkb_keymap *keymap, int group)
{
    const QString iso = text(keymap, group, KEY_102ND, false, false);
    return !iso.isEmpty() && iso != text(keymap, group, KEY_COMMA, true, false);
}
}
