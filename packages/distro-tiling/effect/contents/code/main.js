/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// Tile motion (ADR-0795): while tiled windows are on, a window that
// changes place or size without the pointer glides from where it was to
// its new tile instead of jumping. Loaded only while the option is on
// (Settings and the Control Center load and unload it with the tiling
// script). The duration follows KWin's animation speed, which the
// animation level of @DISTRO_NAME@ sets (kdeglobals [KDE]
// AnimationDurationFactor: Full 1, Reduced 0.5, Minimal 0, ADR-0137):
// with Minimal the window moves at once.
//
// Same mechanism as KWin 6.3.6's own maximize effect
// (src/plugins/maximize/package/contents/code/main.js): the new frame is
// drawn scaled from the old size and shifted from the old place.

"use strict";

class TileMotionEffect {
    constructor() {
        effect.configChanged.connect(this.loadConfig.bind(this));
        effects.windowAdded.connect(this.manage.bind(this));
        for (const window of effects.stackingOrder) {
            this.manage(window);
        }
        this.loadConfig();
    }

    loadConfig() {
        this.duration = animationTime(220);
    }

    manage(window) {
        window.windowFrameGeometryChanged.connect(this.onFrameGeometryChanged.bind(this));
        // Maximize and full screen have their own animations.
        window.windowMaximizedStateAboutToChange.connect(w => { w.tileMotionSkip = true; });
        window.windowFullScreenChanged.connect(w => { w.tileMotionSkip = true; });
    }

    onFrameGeometryChanged(window, oldGeometry) {
        if (window.tileMotionSkip) {
            delete window.tileMotionSkip;
            return;
        }
        if (this.duration <= 0 || !window.visible || !window.normalWindow || !window.managed
            || window.move || window.resize || window.fullScreen || window.minimized) {
            return;
        }
        const newGeometry = window.geometry;
        if (oldGeometry.width <= 0 || oldGeometry.height <= 0) {
            return;
        }
        const moved = Math.abs(oldGeometry.x - newGeometry.x) + Math.abs(oldGeometry.y - newGeometry.y);
        const resized = Math.abs(oldGeometry.width - newGeometry.width) + Math.abs(oldGeometry.height - newGeometry.height);
        if (moved + resized < 2) {
            return;
        }
        if (window.tileMotion) {
            cancel(window.tileMotion);
            delete window.tileMotion;
        }
        window.tileMotion = animate({
            window: window,
            duration: this.duration,
            animations: [{
                type: Effect.Size,
                to: { value1: newGeometry.width, value2: newGeometry.height },
                from: { value1: oldGeometry.width, value2: oldGeometry.height },
                curve: QEasingCurve.OutCubic
            }, {
                type: Effect.Translation,
                to: { value1: 0, value2: 0 },
                from: {
                    value1: oldGeometry.x - newGeometry.x - (newGeometry.width / 2 - oldGeometry.width / 2),
                    value2: oldGeometry.y - newGeometry.y - (newGeometry.height / 2 - oldGeometry.height / 2)
                },
                curve: QEasingCurve.OutCubic
            }]
        });
    }
}

new TileMotionEffect();
