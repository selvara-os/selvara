/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "keylogic.h"

#include <linux/input-event-codes.h>

namespace KeyLogic
{
int modifierCode(Modifier modifier)
{
    switch (modifier) {
    case Shift:
        return KEY_LEFTSHIFT;
    case Control:
        return KEY_LEFTCTRL;
    case Alt:
        return KEY_LEFTALT;
    case AltGr:
        return KEY_RIGHTALT;
    case Meta:
        return KEY_LEFTMETA;
    case ModifierCount:
        break;
    }
    return 0;
}

State Modifiers::state(Modifier modifier) const
{
    return m_states.at(modifier);
}

bool Modifiers::active(Modifier modifier) const
{
    return state(modifier) != State::Off;
}

void Modifiers::tap(Modifier modifier)
{
    State &value = m_states.at(modifier);
    value = value == State::Off ? State::Latched : value == State::Latched ? State::Locked : State::Off;
}

void Modifiers::reset()
{
    m_states.fill(State::Off);
}

QList<Event> Modifiers::stroke(int code) const
{
    QList<Event> events;
    QList<int> held;
    for (int i = 0; i < ModifierCount; ++i) {
        if (active(Modifier(i))) {
            held.append(modifierCode(Modifier(i)));
            events.append({held.constLast(), true});
        }
    }
    events.append({code, true});
    events.append({code, false});
    for (auto it = held.crbegin(); it != held.crend(); ++it) {
        events.append({*it, false});
    }
    return events;
}

bool Modifiers::consume()
{
    bool used = false;
    for (State &value : m_states) {
        if (value == State::Latched) {
            value = State::Off;
            used = true;
        }
    }
    return used;
}
}
