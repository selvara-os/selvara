/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

.pragma library

// A stopped stream keeps a short visual tail, while resumed playback cancels
// the pending clear. `stopTimer` and `startTimer` describe the QML Timer side.
function playbackChanged(playing, taskRunning, shown, timerRunning) {
    if (playing) {
        return {shown: true, stopTimer: true, startTimer: false};
    }
    if (!taskRunning) {
        return {shown: false, stopTimer: true, startTimer: false};
    }
    if (shown && !timerRunning) {
        return {shown: true, stopTimer: false, startTimer: true};
    }
    return {shown: shown, stopTimer: false, startTimer: false};
}

function expired() {
    return false;
}
