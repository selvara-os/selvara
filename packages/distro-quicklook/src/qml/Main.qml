// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import org.@DISTRO_ID@.design
import org.@DISTRO_ID@.quicklook

// Quick Look as a program, for the desktop: the panel (LookPanel) on one
// transparent layer-shell surface. Files shows the same panel inside its own
// window instead.
//
// Item 12: the surface stays ready between two looks (Quick Look keeps
// running), and the panel is an item inside it, so no surface is resized
// during the animation or between two files: the surface covers the largest
// place the panel can take and the icon, set before the window is shown.
// Only the panel takes clicks (the input region follows it).
Window {
    id: window

    // The selected icon, in the screen's coordinates.
    readonly property rect origin: lookService.origin
    // The surface covers only where the panel travels (the icon, the
    // panel's place and its shadow), in screen coordinates: a surface over
    // the whole screen made KWin draw the whole screen on every frame.
    property rect box: Qt.rect(0, 0, Screen.width, Screen.height)
    function cover(rects) {
        let x0 = Screen.width, y0 = Screen.height, x1 = 0, y1 = 0;
        for (const r of rects) {
            if (r.width <= 0 || r.height <= 0)
                continue;
            x0 = Math.min(x0, r.x); y0 = Math.min(y0, r.y);
            x1 = Math.max(x1, r.x + r.width); y1 = Math.max(y1, r.y + r.height);
        }
        x0 = Math.max(0, Math.floor(x0 - panel.shadowRoom)); y0 = Math.max(0, Math.floor(y0 - panel.shadowRoom));
        x1 = Math.min(Screen.width, Math.ceil(x1 + panel.shadowRoom)); y1 = Math.min(Screen.height, Math.ceil(y1 + panel.shadowRoom));
        const r = Qt.rect(x0, y0, Math.max(1, x1 - x0), Math.max(1, y1 - y0));
        if (r.x !== box.x || r.y !== box.y || r.width !== box.width || r.height !== box.height) {
            box = r;
            panelLayer.setBox(r.x, r.y, r.width, r.height);
        }
    }

    width: box.width
    height: box.height
    visible: false
    flags: Qt.Window | Qt.FramelessWindowHint
    color: "transparent"
    title: quickLook.name

    function look() {
        warmEnd.stop();
        warmHide.stop();
        // The panel sets the surface's place and size first (through
        // travels), while the window is still hidden: a mapped surface that
        // is resized in the first frames of the motion stalls them.
        panel.look();
        visible = true;
        window.requestActivate();
    }
    // Drawn once while nobody sees it (a tiny transparent surface that
    // takes no input), so shaders are built and the software surround is
    // made before the first look.
    property bool warmed: false
    function warmUp() {
        if (warmed || visible)
            return;
        warmed = true;
        cover([Qt.rect(0, 0, 1, 1)]);
        panelLayer.setInputRect(Qt.rect(0, 0, 0, 0));
        visible = true;
        warmEnd.restart();
    }
    Timer {
        id: warmEnd
        interval: 300
        onTriggered: {
            panel.makeChromeImage();
            warmHide.restart();
        }
    }
    Timer {
        id: warmHide
        interval: 400
        onTriggered: window.visible = false
    }
    onFrameSwapped: panel.frameDrawn()

    Connections {
        target: lookService
        function onShowRequested() { window.look() }
        function onCloseRequested() { panel.dismiss() }
        function onWarmUpRequested() { window.warmUp() }
    }
    Component.onCompleted: {
        // The layer surface is set up before the window is first mapped,
        // so the compositor places it over the whole screen.
        panelLayer.attach(window)
    }
    // Only the panel takes the pointer; the rest of the screen stays usable.
    // The panel's own place, not the drawn one: the region is not sent
    // to the compositor again on every frame of the grow animation.
    readonly property rect inputRect: Qt.rect(Math.floor(panel.panelX - box.x), Math.floor(panel.panelY - box.y), Math.ceil(panel.panelW), Math.ceil(panel.panelH))
    onInputRectChanged: panelLayer.setInputRect(inputRect)
    // The part of the panel KWin can treat as opaque: what is drawn now,
    // without the rounded corners, while the panel is fully opaque (no
    // glass blur, not fading in or out).
    readonly property rect opaqueRect: {
        if (Tokens.glass.blur || panel.closing || panel.cardP < 0.999 || !visible)
            return Qt.rect(0, 0, 0, 0);
        const r = panel.reshape < 1 ? panel.drawnRestRect() : panel.drawnRect;
        const inset = Tokens.radius.panel;
        return Qt.rect(r.x - box.x + inset, r.y - box.y + inset, Math.max(0, r.width - inset * 2), Math.max(0, r.height - inset * 2));
    }
    onOpaqueRectChanged: panelLayer.setOpaqueRect(opaqueRect)

    Shortcut { sequences: ["Space", "Escape"]; enabled: window.visible; onActivated: panel.fullscreen ? panel.fullscreen = false : panel.dismiss() }
    Shortcut { sequence: "F11"; enabled: window.visible; onActivated: panel.fullscreen = !panel.fullscreen }
    Shortcut { sequence: "Ctrl+0"; onActivated: panel.resetZoom() }
    Shortcut { sequence: "Left"; enabled: window.visible && !panel.closing; onActivated: panel.step(false) }
    Shortcut { sequence: "Right"; enabled: window.visible && !panel.closing; onActivated: panel.step(true) }
    Shortcut { sequence: "Up"; enabled: lookService.vertical && window.visible && !panel.closing; onActivated: panel.step(false) }
    Shortcut { sequence: "Down"; enabled: lookService.vertical && window.visible && !panel.closing; onActivated: panel.step(true) }

    WindowBlur {
        window: window
        // The compositor rebuilds its blur whenever this region changes size,
        // so it is set once the panel rests and not while it moves.
        area: Qt.rect(panel.blurArea.x - window.box.x, panel.blurArea.y - window.box.y, panel.blurArea.width, panel.blurArea.height)
        active: Tokens.glass.blur && panel.blurReady && window.visible
    }

    LookPanel {
        id: panel
        anchors.fill: parent
        backend: quickLook
        areaWidth: Screen.width
        areaHeight: Screen.height
        offsetX: window.box.x
        offsetY: window.box.y
        origin: window.origin.width > 0 && window.origin.height > 0
                ? Qt.rect(window.origin.x - Screen.virtualX, window.origin.y - Screen.virtualY, window.origin.width, window.origin.height)
                : Qt.rect(0, 0, 0, 0)
        vertical: lookService.vertical
        onTravels: rects => window.cover(rects)
        // The window is hidden, not closed, when the panel has gone: the
        // next look shows it again at once.
        onFinished: {
            window.visible = false;
            lookService.notifyClosed();
        }
        onFirstFrame: lookService.notifyShown()
        onFramesMeasured: (animation, intervals) => lookService.reportFrames(animation, intervals)
    }
}
