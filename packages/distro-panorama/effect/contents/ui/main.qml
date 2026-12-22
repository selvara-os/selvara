/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kwin as KWinComponents
import org.@DISTRO_ID@.panorama

// Panorama (ADR-0417 item 1): the windows of the current desktop side by
// side and the strip of desktops on top. A KWin scene effect in QML
// (KWin 6.3.6 src/scripting/scriptedquicksceneeffect.h): while it is
// visible KWin draws one PanoramaScreen per screen instead of the desktop.
//
// One value, progress, drives every element: 0 is the desktop as it is,
// 1 is Panorama open. A touchpad swipe moves it with the fingers; the
// shortcut and the end of a swipe move it on the glide spring, carrying
// the speed of the fingers. With animations off (Minimal) it jumps.
KWinComponents.SceneEffect {
    id: panorama

    readonly property Theme theme: Theme {}

    property real progress: 0
    property real velocity: 0
    property real target: 0
    // "open" or "close" while fingers move it, "" otherwise.
    property string gesture: ""
    property real gestureStart: 0
    property double lastGestureTime: 0
    readonly property bool instant: PanoramaSettings.level === PanoramaSettings.Minimal
    readonly property bool reduced: PanoramaSettings.level === PanoramaSettings.Reduced
    readonly property bool opened: target === 1

    function open() {
        if (target === 1 && gesture === "") {
            return;
        }
        PanoramaSettings.refresh();
        visible = true;
        settle(1);
    }

    function close() {
        settle(0);
    }

    function toggle() {
        if (opened) {
            close();
        } else {
            open();
        }
    }

    function settle(to) {
        gesture = "";
        target = to;
        if (instant) {
            velocity = 0;
            progress = to;
            finish();
            return;
        }
        spring.running = true;
    }

    function finish() {
        if (target === 0 && progress <= 0.001) {
            progress = 0;
            velocity = 0;
            visible = false;
        }
    }

    // Follows the fingers: value is how far the swipe has gone, 0 to 1.
    function follow(direction, value) {
        if (gesture === "") {
            if (direction === "up" && target === 0) {
                gesture = "open";
            } else if (direction === "down" && target === 1) {
                gesture = "close";
            } else {
                return;
            }
            spring.running = false;
            gestureStart = progress;
            lastGestureTime = Date.now();
            PanoramaSettings.refresh();
            visible = true;
        }
        if (instant) {
            // No motion with animations off: the swipe opens or closes
            // Panorama when it ends.
            return;
        }
        const next = gesture === "open"
            ? Math.max(gestureStart, value)
            : Math.min(gestureStart, 1 - value);
        const now = Date.now();
        const elapsed = Math.max(1, now - lastGestureTime) / 1000;
        velocity = (next - progress) / elapsed;
        lastGestureTime = now;
        progress = next;
    }

    function release(direction, completed) {
        if ((direction === "up" && gesture !== "open") || (direction === "down" && gesture !== "close")) {
            return;
        }
        if (gesture === "open") {
            settle(completed ? 1 : 0);
        } else {
            settle(completed ? 0 : 1);
        }
    }

    visible: false
    delegate: PanoramaScreen {
        effect: panorama
        theme: panorama.theme
    }

    // The glide spring (docs/beta1-spec.md 7.1), unit mass: stiffness from
    // the response, damping from the damping ratio. Reduced halves the
    // response, the way KWin's own animations run at half length then.
    FrameAnimation {
        id: spring
        running: false
        onTriggered: {
            const response = panorama.theme.panoramaResponse * (panorama.reduced ? 0.5 : 1);
            const stiffness = Math.pow(2 * Math.PI / response, 2);
            const damping = 4 * Math.PI * panorama.theme.glideDamping / response;
            let remaining = Math.min(frameTime, 0.05);
            let x = panorama.progress;
            let v = panorama.velocity;
            while (remaining > 0) {
                const step = Math.min(remaining, 0.004);
                v += (-stiffness * (x - panorama.target) - damping * v) * step;
                x += v * step;
                remaining -= step;
            }
            if (Math.abs(x - panorama.target) < 0.0005 && Math.abs(v) < 0.01) {
                x = panorama.target;
                v = 0;
                running = false;
            }
            panorama.velocity = v;
            panorama.progress = x;
            if (!running) {
                panorama.finish();
            }
        }
    }

    // KWin's ElectricBorder number (0 top, 1 top right, 2 right, 3 bottom
    // right, 4 bottom, 5 bottom left, 6 left, 7 top left, 9 none) as the
    // handler's own value: the two are not the same numbers.
    function cornerEdge(border) {
        const edges = [KWinComponents.ScreenEdgeHandler.TopEdge,
                       KWinComponents.ScreenEdgeHandler.TopRightEdge,
                       KWinComponents.ScreenEdgeHandler.RightEdge,
                       KWinComponents.ScreenEdgeHandler.BottomRightEdge,
                       KWinComponents.ScreenEdgeHandler.BottomEdge,
                       KWinComponents.ScreenEdgeHandler.BottomLeftEdge,
                       KWinComponents.ScreenEdgeHandler.LeftEdge,
                       KWinComponents.ScreenEdgeHandler.TopLeftEdge];
        return border >= 0 && border < edges.length ? edges[border] : KWinComponents.ScreenEdgeHandler.NoEdge;
    }

    // The hot corner: top left unless Settings > Dock chose another or
    // none (kwinrc [Effect-@DISTRO_ID@_panorama] BorderActivate, read by
    // PanoramaSettings when the effect is loaded: the effect's own
    // configuration object gave no corner in the VM test, and the handler
    // does not move to another corner while loaded, so Settings > Dock
    // loads the effect again after a change).
    KWinComponents.ScreenEdgeHandler {
        id: corner
        enabled: true
        edge: panorama.cornerEdge(PanoramaSettings.hotCorner)
        onActivated: panorama.toggle()
    }

    KWinComponents.ShortcutHandler {
        name: "Panorama"
        text: i18ndc("@DISTRO_ID@-panorama", "@action global shortcut", "Open or close Panorama")
        sequence: "Meta+W"
        onActivated: panorama.toggle()
    }

    // Three fingers up open it (ADR-0417 item 1), four as well, where
    // KWin's own overview was (docs/beta1-spec.md 7.3); down closes it.
    KWinComponents.SwipeGestureHandler {
        direction: KWinComponents.SwipeGestureHandler.Direction.Up
        fingerCount: 3
        onProgressChanged: panorama.follow("up", progress)
        onActivated: panorama.release("up", true)
        onCancelled: panorama.release("up", false)
    }
    KWinComponents.SwipeGestureHandler {
        direction: KWinComponents.SwipeGestureHandler.Direction.Up
        fingerCount: 4
        onProgressChanged: panorama.follow("up", progress)
        onActivated: panorama.release("up", true)
        onCancelled: panorama.release("up", false)
    }
    KWinComponents.SwipeGestureHandler {
        direction: KWinComponents.SwipeGestureHandler.Direction.Down
        fingerCount: 3
        onProgressChanged: panorama.follow("down", progress)
        onActivated: panorama.release("down", true)
        onCancelled: panorama.release("down", false)
    }
    KWinComponents.SwipeGestureHandler {
        direction: KWinComponents.SwipeGestureHandler.Direction.Down
        fingerCount: 4
        onProgressChanged: panorama.follow("down", progress)
        onActivated: panorama.release("down", true)
        onCancelled: panorama.release("down", false)
    }

    // Moves a desktop to another place in the row. KWin 6.3.6 has no call
    // that reorders desktops (src/virtualdesktops.h), so a desktop with the
    // same name is made at the new place, the windows of the old one move
    // to it, and the old one is removed. The desktop's identifier changes.
    function moveDesktop(from, to) {
        const desktops = KWinComponents.Workspace.desktops;
        if (from === to || from < 0 || to < 0 || from >= desktops.length || to >= desktops.length) {
            return;
        }
        const old = desktops[from];
        const wasCurrent = KWinComponents.Workspace.currentDesktop === old;
        const all = KWinComponents.Workspace.windows;
        const windows = [];
        for (let i = 0; i < all.length; ++i) {
            if (all[i].desktops.indexOf(old) !== -1) {
                windows.push(all[i]);
            }
        }
        KWinComponents.Workspace.createDesktop(to > from ? to + 1 : to, old.name);
        const created = KWinComponents.Workspace.desktops[to > from ? to + 1 : to];
        if (!created || created === old) {
            return;
        }
        for (const w of windows) {
            w.desktops = w.desktops.map(d => d === old ? created : d);
        }
        if (wasCurrent) {
            KWinComponents.Workspace.currentDesktop = created;
        }
        KWinComponents.Workspace.removeDesktop(old);
    }
}
