// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// Where a popup of the taskbar stands, for the bar on any of the four edges
// of the screen. Plain numbers in and out, in screen coordinates.
//
// bar:    { edge: "bottom" | "top" | "left" | "right",
//           depth: from the screen's edge to the inner side of the bar,
//           gap: between the bar and a popup,
//           start, end: the bar's two ends along its edge }
// screen: { width, height, margin: the least room to the screen's sides }
//
// trigger is the centre of the button the popup was opened from, along the
// axis asked about; NaN when it was opened from the keyboard.
.pragma library

function isVertical(edge) {
    return edge === "left" || edge === "right";
}

function clamp(value, low, high) {
    return Math.max(low, Math.min(value, Math.max(low, high)));
}

// Along the bar's edge: kept between the bar's ends, or inside the screen's
// sides when it is longer than the bar.
function along(bar, wanted, length, screenLength, margin) {
    if (length > bar.end - bar.start)
        return clamp(wanted, Math.min(margin, screenLength - length), screenLength - length - margin);
    return clamp(clamp(wanted, bar.start, bar.end - length), 0, screenLength - length);
}

// Whether a popup beside an upright bar keeps its bottom where it is when its
// height changes: opened from the lower half of the screen or the keyboard.
function nearEnd(trigger, screenLength) {
    return isNaN(trigger) || trigger > screenLength / 2;
}

function panelX(bar, screen, triggerX, width) {
    if (bar.edge === "left")
        return bar.depth + bar.gap;
    if (bar.edge === "right")
        return screen.width - bar.depth - bar.gap - width;
    // Centred on the button; without one at the end, where the status
    // items are.
    return along(bar, isNaN(triggerX) ? bar.end - width : triggerX - width / 2, width, screen.width, screen.margin);
}

function panelY(bar, screen, triggerY, triggerHeight, height) {
    if (bar.edge === "bottom")
        return screen.height - bar.depth - bar.gap - height;
    if (bar.edge === "top")
        return bar.depth + bar.gap;
    // Beside an upright bar the popup lines up with its button: tops in
    // the upper half of the screen, bottoms in the lower half, so a popup
    // whose height changes keeps the side next to its button.
    let wanted = bar.end - height;
    if (!isNaN(triggerY))
        wanted = nearEnd(triggerY, screen.height) ? triggerY + triggerHeight / 2 - height : triggerY - triggerHeight / 2;
    return along(bar, wanted, height, screen.height, screen.margin);
}

// The place at the start of the bar, beside the logo.
function startX(bar, screen, width) {
    if (isVertical(bar.edge))
        return panelX(bar, screen, NaN, width);
    return along(bar, bar.start, width, screen.width, screen.margin);
}

function startY(bar, screen, height) {
    if (isVertical(bar.edge))
        return along(bar, bar.start, height, screen.height, screen.margin);
    return panelY(bar, screen, NaN, 0, height);
}

// Whether the popup hangs from its bottom side, which a change of its height
// keeps still.
function hangsFromBottom(bar, screen, triggerY) {
    if (bar.edge === "bottom")
        return true;
    if (bar.edge === "top")
        return false;
    return nearEnd(triggerY, screen.height);
}
