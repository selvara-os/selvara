/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// Wrong passwords on the login and lock screens (ADR-0217): after 5 the
// field waits 1 minute, after 5 more 5 minutes, after 5 more the screen
// asks to restart the computer. PAM's pam_faillock (ADR-0352) pauses for 1
// minute after 5 wrong passwords within a minute, so it never holds the
// user back longer than these waits and needs nothing shown of its own.
Item {
    id: lockout

    property int failures: 0
    // Seconds left before the field takes a password again.
    property int remaining: 0
    readonly property bool locked: remaining > 0 || needsRestart
    readonly property bool needsRestart: failures >= 15

    function failed() {
        failures += 1;
        if (failures === 5) {
            remaining = 60;
        } else if (failures === 10) {
            remaining = 300;
        }
    }

    function reset() {
        failures = 0;
        remaining = 0;
    }

    // "m:ss" for the countdown.
    function clock() {
        const seconds = remaining % 60;
        return Math.floor(remaining / 60) + ":" + (seconds < 10 ? "0" : "") + seconds;
    }

    Timer {
        interval: 1000
        repeat: true
        running: lockout.remaining > 0
        onTriggered: lockout.remaining -= 1
    }
}
