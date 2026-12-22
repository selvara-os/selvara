/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// The scale of something that answers the pointer: it gives way under a
// press and may lift under the pointer, on the micro spring. Put value on
// the picture, never on the item that takes the pointer, so the hit area
// stays where it is.
//
//     Give { id: give; pressed: tap.pressed; hovered: hover.hovered; lift: Motion.iconLift }
//     scale: give.value
QtObject {
    id: give

    property bool pressed: false
    property bool hovered: false
    property real press: Motion.pressGive
    property real lift: 1
    property real value: !Tokens.motion.enabled || Motion.reduced ? 1 : pressed ? press : hovered ? lift : 1
    Spring on value {
        preset: Motion.micro
    }
}
