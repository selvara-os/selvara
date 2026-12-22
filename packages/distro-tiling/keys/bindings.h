/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// Hyprland's default keys (its example configuration), on the actions of
// tiled windows. Settings > Keyboard Shortcuts lists the same keys.

#pragma once

#include <QKeyCombination>
#include <QList>
#include <QString>

#include <xkbcommon/xkbcommon.h>

struct Binding {
    QString component;
    QString action;
    QList<QKeyCombination> keys;
};

// What Shift and a digit key type on layout (xkb layout and variant), or 0.
inline char32_t shiftedDigit(const QByteArray &layout, const QByteArray &variant, int index)
{
    char32_t out = 0;
    xkb_context *context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    const xkb_rule_names names{nullptr, nullptr, layout.constData(), variant.constData(), nullptr};
    xkb_keymap *keymap = context ? xkb_keymap_new_from_names(context, &names, XKB_KEYMAP_COMPILE_NO_FLAGS) : nullptr;
    if (keymap) {
        const xkb_keysym_t *symbols = nullptr;
        // Keycodes 10 to 19 are the keys 1 to 0 of the top row.
        if (xkb_keymap_key_get_syms_by_level(keymap, 10 + index, 0, 1, &symbols) == 1) {
            out = xkb_keysym_to_utf32(symbols[0]);
        }
        xkb_keymap_unref(keymap);
    }
    xkb_context_unref(context);
    return out;
}

inline QList<Binding> hyprlandBindings(const QByteArray &layout = "us", const QByteArray &variant = {})
{
    using namespace Qt::StringLiterals;
    const Qt::KeyboardModifiers meta = Qt::MetaModifier;
    const Qt::KeyboardModifiers shift = Qt::MetaModifier | Qt::ShiftModifier;
    const Qt::KeyboardModifiers ctrl = Qt::MetaModifier | Qt::ControlModifier;
    const Qt::KeyboardModifiers alt = Qt::MetaModifier | Qt::AltModifier;
    QList<Binding> out;
    auto add = [&out](const QString &name, const QList<QKeyCombination> &keys) {
        out.append(Binding{u"kwin"_s, u"@DISTRO_ID@-tiling-"_s + name, keys});
    };
    const std::pair<const char *, Qt::Key> arrows[] = {{"left", Qt::Key_Left}, {"right", Qt::Key_Right}, {"up", Qt::Key_Up}, {"down", Qt::Key_Down}};
    for (const auto &[side, key] : arrows) {
        add(u"focus-"_s + QLatin1StringView(side), {QKeyCombination(meta, key)});
        add(u"move-"_s + QLatin1StringView(side), {QKeyCombination(shift, key)});
    }
    add(u"narrower"_s, {QKeyCombination(ctrl, Qt::Key_Left)});
    add(u"wider"_s, {QKeyCombination(ctrl, Qt::Key_Right)});
    add(u"shorter"_s, {QKeyCombination(ctrl, Qt::Key_Up)});
    add(u"taller"_s, {QKeyCombination(ctrl, Qt::Key_Down)});
    add(u"float"_s, {QKeyCombination(meta, Qt::Key_V)});
    add(u"split"_s, {QKeyCombination(meta, Qt::Key_J)});
    add(u"fullscreen"_s, {QKeyCombination(meta, Qt::Key_F)});
    add(u"monocle"_s, {QKeyCombination(alt, Qt::Key_F)});
    // Meta+Q closes the window in front, Meta+Enter opens a terminal (owner,
    // 12 December); the keypad's Enter does the same.
    add(u"close"_s, {QKeyCombination(meta, Qt::Key_Q)});
    add(u"terminal"_s, {QKeyCombination(meta, Qt::Key_Return), QKeyCombination(meta, Qt::Key_Enter)});
    add(u"files"_s, {QKeyCombination(meta, Qt::Key_E)});
    add(u"scratchpad"_s, {QKeyCombination(meta, Qt::Key_S)});
    add(u"to-scratchpad"_s, {QKeyCombination(shift, Qt::Key_S)});
    // KWin 6.3.6 reports Shift and a digit as Meta with the symbol the two
    // keys type, Shift used up, so that symbol of the keyboard layout is
    // given next to Meta+Shift+digit.
    const Qt::Key digits[] = {Qt::Key_1, Qt::Key_2, Qt::Key_3, Qt::Key_4, Qt::Key_5, Qt::Key_6, Qt::Key_7, Qt::Key_8, Qt::Key_9, Qt::Key_0};
    for (int i = 0; i < 10; ++i) {
        add(u"desktop-"_s + QString::number(i + 1), {QKeyCombination(meta, digits[i])});
        add(u"send-"_s + QString::number(i + 1), {QKeyCombination(shift, digits[i])});
        const char32_t symbol = shiftedDigit(layout, variant, i);
        if (symbol > 0x20 && symbol < 0x10000 && !QChar(char16_t(symbol)).isDigit()) {
            out.last().keys.append(QKeyCombination(meta, Qt::Key(QChar(char16_t(symbol)).toUpper().unicode())));
        }
    }
    out.append(Binding{u"@DISTRO_ID@-shell"_s, u"spotlight"_s, {QKeyCombination(meta, Qt::Key_R)}});
    return out;
}
