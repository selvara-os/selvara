/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// Which key events a tap on the on-screen keyboard produces. A modifier is
// never held on its own: it is only pressed around the key it applies to,
// and every batch releases all it pressed. No key can therefore stay down
// when the keyboard hides, quits or crashes.

#pragma once

#include <QList>

#include <array>

namespace KeyLogic
{
enum Modifier {
    Shift,
    Control,
    Alt,
    AltGr,
    Meta,
    ModifierCount,
};

enum class State {
    Off,
    // For the next key only.
    Latched,
    // Until tapped again.
    Locked,
};

struct Event {
    int code = 0;
    bool pressed = false;
    bool operator==(const Event &) const = default;
};

// The evdev code of a modifier's key.
int modifierCode(Modifier modifier);

class Modifiers
{
public:
    State state(Modifier modifier) const;
    bool active(Modifier modifier) const;
    // Off, latched, locked, off.
    void tap(Modifier modifier);
    void reset();

    // One complete tap of a key with the active modifiers around it.
    QList<Event> stroke(int code) const;
    // Latched modifiers are used up by a key; true when one was.
    bool consume();

private:
    std::array<State, ModifierCount> m_states{};
};
}
