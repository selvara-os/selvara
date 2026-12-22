/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// The wheel and the two-finger swipe over a dock icon, as the amount to
// scroll and which kind of device made it (Whisper, ADR-0475): for a wheel
// the angle in units of 120 to the notch, for a touchpad the pixels. Up is
// positive, as the user's own scroll direction setting turns it (the
// event's inverted flag is not undone). AppAudio turns it into steps.
WheelHandler {
    // A touchpad gives pixels; a wheel, or a touchpad that gives only
    // angles, counts as a wheel.
    signal scrolled(bool touchpad, real delta)

    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    orientation: Qt.Vertical
    onWheel: event => {
        const touchpad = event.device.type === PointerDevice.TouchPad && event.pixelDelta.y !== 0;
        scrolled(touchpad, touchpad ? event.pixelDelta.y : event.angleDelta.y);
    }
}
