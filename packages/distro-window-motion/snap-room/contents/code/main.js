// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Snapping gives a window a place; an application with a larger minimum
// size (a music player in the bottom quarter) stays larger and hung out of
// the free area, under the floating taskbar. Such a window is moved back
// inside, over its neighbour's place rather than under the bar.

"use strict";

// How often one window is moved back before it is left alone: a window that
// is put out again and again must not be fought.
const attempts = 3;

function keepInside(window) {
    if (!window || !window.normalWindow || window.fullScreen || window.move || window.resize || window.minimized) {
        return;
    }
    if (window.tile === null) {
        window.snapRoomMoves = 0;
        return;
    }
    const area = workspace.clientArea(KWin.MaximizeArea, window);
    const frame = window.frameGeometry;
    let x = frame.x;
    let y = frame.y;
    if (frame.width <= area.width) {
        x = Math.min(Math.max(x, area.x), area.x + area.width - frame.width);
    }
    if (frame.height <= area.height) {
        y = Math.min(Math.max(y, area.y), area.y + area.height - frame.height);
    }
    // A pixel of rounding is no overhang.
    if (Math.abs(x - frame.x) <= 1 && Math.abs(y - frame.y) <= 1) {
        return;
    }
    if ((window.snapRoomMoves || 0) >= attempts) {
        return;
    }
    window.snapRoomMoves = (window.snapRoomMoves || 0) + 1;
    window.frameGeometry = { x: x, y: y, width: frame.width, height: frame.height };
}

function watch(window) {
    window.frameGeometryChanged.connect(() => keepInside(window));
    window.interactiveMoveResizeFinished.connect(() => keepInside(window));
    window.tileChanged.connect(() => {
        window.snapRoomMoves = 0;
        keepInside(window);
    });
}

workspace.windowList().forEach(watch);
workspace.windowAdded.connect(watch);
