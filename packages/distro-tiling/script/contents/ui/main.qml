/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kwin

import "layout.js" as Layout

// Tiled windows (ADR-0795): an option, off by default, that arranges the
// windows of each screen and desktop side by side with a gap, the way
// Hyprland does, driven from the keyboard. A KWin declarative script
// (KWin 6.3.6 src/scripting/scripting.cpp): KWin 6.3.6 has no automatic
// tiling, and its own Tile objects are one layout per screen shared by
// every desktop and saved over the user's tile editor layout, so the
// layout here is our own tree (layout.js) and windows are placed through
// Window.frameGeometry.
//
// Settings and the Control Center turn it on and off through kwinrc
// [Script-@DISTRO_ID@_tiling] Enabled followed by KWin's reconfigure,
// which emits Options.configChanged. The shortcuts are KWin's global
// shortcuts (component "kwin"), listed and changed in Settings >
// Keyboard Shortcuts; their names are the keys of kglobalshortcutsrc.
Item {
    id: tiling

    // The gap between tiles and around them: Tokens.size.panelGap of
    // org.@DISTRO_ID@.design (8), the gap of the floating panels, so tiles
    // stand apart like the rest of the desktop. The design module is not
    // loaded inside KWin, so the value is mirrored here.
    readonly property int gap: 8
    // Hyprland's dwindle with smart gaps: a window alone fills the screen
    // (layout.js windowRects).
    // One press of a resize key moves the edge by this part of the split.
    readonly property real resizeStep: 0.05

    // Whether the option is on (kwinrc [Script-@DISTRO_ID@_tiling] Enabled).
    property bool tilingOn: false

    // tree key ("<output name>|<desktop id>") -> {tree, output, desktop}
    property var trees: ({})
    // window key -> {window, tree key, geometry before tiling}
    property var tiled: ({})
    // window key -> true for windows the user floated
    property var floating: ({})
    // window key -> geometry before tiling, kept while a window is out of
    // the layout for a moment (moved to another screen or desktop,
    // minimized), so that turning tiling off puts it back where it was
    // before it was ever tiled, on its first screen.
    property var restoreOf: ({})
    // window key -> true once its signals are connected
    property var watched: ({})
    // window key -> geometry when the user started dragging or resizing it
    property var pointerStart: ({})
    // tree key -> key of the tiled window focused last there; a new window
    // splits it (when it is added it may already be the active one).
    property var lastFocused: ({})
    // tree key -> true while that layout shows one window at a time.
    property var monocle: ({})
    // window key -> {window, shown}: the scratchpad.
    property var scratch: ({})
    // Desktops this script added for a numbered key.
    property var madeDesktops: []
    // window key -> times its tile was set again after it moved by itself.
    property var insisted: ({})
    // True while this script moves windows, so their own change signals
    // are not taken for the user's.
    property bool placing: false

    function keyOf(window) {
        return String(window.internalId);
    }

    function treeKeyOf(window) {
        if (!window.output || window.desktops.length !== 1) {
            return "";
        }
        return window.output.name + "|" + window.desktops[0].id;
    }

    function treeFor(window) {
        const key = treeKeyOf(window);
        if (key === "") {
            return null;
        }
        if (trees[key] === undefined) {
            trees[key] = { tree: Layout.createTree(), output: window.output, desktop: window.desktops[0] };
        }
        return trees[key];
    }

    function areaOf(entry) {
        const r = Workspace.clientArea(KWin.MaximizeArea, entry.output, entry.desktop);
        return { x: r.x, y: r.y, width: r.width, height: r.height };
    }

    // Normal application windows that can be moved and resized. Dialogs,
    // windows on every desktop, full screen and minimized windows float.
    function eligible(window) {
        return window && window.normalWindow && window.managed && !window.deleted && !window.specialWindow
            && !window.transient && !window.modal && !window.popupWindow && !window.skipTaskbar
            && window.resizeable && window.moveable && !window.fullScreen && !window.minimized
            && !window.onAllDesktops && window.desktops.length === 1 && window.output !== null;
    }

    // The smallest sizes of the windows (Window.minSize, KWin 6.3.6).
    function minsOf(entry, extra) {
        const mins = new Map();
        const add = (key, window) => {
            const m = window.minSize;
            if (m !== undefined && m !== null) {
                mins.set(key, { width: Math.ceil(m.width), height: Math.ceil(m.height) });
            }
        };
        Layout.keys(entry.tree).forEach(key => {
            if (tiled[key] !== undefined) {
                add(key, tiled[key].window);
            }
        });
        if (extra) {
            add(keyOf(extra), extra);
        }
        return mins;
    }

    function rectsOf(treeKey) {
        const entry = trees[treeKey];
        return Layout.windowRects(entry.tree, areaOf(entry), gap, { mins: minsOf(entry), monocle: monocle[treeKey] === true });
    }

    function relayout(treeKey) {
        const entry = trees[treeKey];
        if (entry === undefined) {
            return;
        }
        const rects = rectsOf(treeKey);
        placing = true;
        rects.forEach((r, key) => {
            const record = tiled[key];
            if (record === undefined) {
                return;
            }
            const window = record.window;
            // A maximized or full screen window keeps its place until it
            // is restored; then it comes back into its tile.
            if (window.fullScreen || window.maximizeMode !== 0) {
                return;
            }
            const g = window.frameGeometry;
            record.rect = r;
            insisted[key] = 0;
            if (!window.move && !window.resize && (g.x !== r.x || g.y !== r.y || g.width !== r.width || g.height !== r.height)) {
                window.frameGeometry = Qt.rect(r.x, r.y, r.width, r.height);
            }
        });
        placing = false;
    }

    // Drops the layouts of screens that went away; their windows join the
    // layout of the screen KWin moved them to.
    function pruneTrees() {
        const names = Workspace.screens.map(s => s.name);
        for (const treeKey in trees) {
            if (names.indexOf(treeKey.split("|")[0]) >= 0) {
                trees[treeKey].output = Workspace.screens[names.indexOf(treeKey.split("|")[0])];
                continue;
            }
            const orphans = Layout.keys(trees[treeKey].tree).map(key => tiled[key].window);
            orphans.forEach(window => delete tiled[keyOf(window)]);
            delete trees[treeKey];
            orphans.forEach(window => manage(window));
        }
    }

    function relayoutAll() {
        for (const treeKey in trees) {
            relayout(treeKey);
        }
    }

    // Puts a window into the layout of its screen and desktop, next to
    // the active window when that one is in the same layout.
    function manage(window, beside) {
        if (!tilingOn || !eligible(window)) {
            return;
        }
        const key = keyOf(window);
        if (floating[key] || tiled[key] !== undefined) {
            return;
        }
        const entry = treeFor(window);
        if (entry === null) {
            return;
        }
        const active = Workspace.activeWindow;
        const treeKey = treeKeyOf(window);
        let target = beside !== undefined ? beside : null;
        if (target === null && active && active !== window && treeKeyOf(active) === treeKey && tiled[keyOf(active)] !== undefined) {
            target = keyOf(active);
        }
        if (target === null && lastFocused[treeKey] !== undefined) {
            target = lastFocused[treeKey];
        }
        const g = window.frameGeometry;
        const restore = restoreOf[key] !== undefined ? restoreOf[key] : Qt.rect(g.x, g.y, g.width, g.height);
        delete restoreOf[key];
        tiled[key] = { window: window, treeKey: treeKeyOf(window), restore: restore };
        Layout.insert(entry.tree, key, target, areaOf(entry), gap);
        // A window whose smallest size leaves no room for the others
        // floats above them instead of overlapping tiles.
        if (!Layout.fits(entry.tree, areaOf(entry), gap, minsOf(entry, window))) {
            Layout.remove(entry.tree, key);
            delete tiled[key];
            floating[key] = true;
            return;
        }
        if (active === window) {
            lastFocused[treeKey] = key;
        }
        relayout(treeKey);
    }

    // Takes a window out of the layout; the others fill its place.
    function unmanage(window, key) {
        const record = tiled[key];
        if (record === undefined) {
            return null;
        }
        const entry = trees[record.treeKey];
        if (entry !== undefined) {
            Layout.remove(entry.tree, key);
        }
        delete tiled[key];
        restoreOf[key] = record.restore;
        if (lastFocused[record.treeKey] === key) {
            delete lastFocused[record.treeKey];
        }
        if (entry !== undefined) {
            relayout(record.treeKey);
        }
        return record;
    }

    // The window changed screen or desktop on its own or by the user.
    function rehome(window, beside) {
        const key = keyOf(window);
        if (scratch[key] !== undefined) {
            return;
        }
        const record = tiled[key];
        if (record !== undefined && record.treeKey === treeKeyOf(window) && eligible(window)) {
            return;
        }
        if (record !== undefined) {
            unmanage(window, key);
        }
        manage(window, beside);
    }

    function watch(window) {
        const key = keyOf(window);
        if (watched[key]) {
            return;
        }
        watched[key] = true;
        if (window.dock) {
            window.frameGeometryChanged.connect(() => relayoutSoon.restart());
        }
        // Some applications set their own size shortly after opening. The
        // tile is set again a few times and then left alone, so an
        // application that insists never makes a loop.
        window.frameGeometryChanged.connect(() => {
            const record = tiled[key];
            if (!tilingOn || placing || record === undefined || record.rect === undefined || window.move || window.resize
                || window.fullScreen || window.maximizeMode !== 0 || insisted[key] >= 3) {
                return;
            }
            const g = window.frameGeometry;
            const r = record.rect;
            if (Math.abs(g.x - r.x) > 1 || Math.abs(g.y - r.y) > 1 || Math.abs(g.width - r.width) > 1 || Math.abs(g.height - r.height) > 1) {
                insisted[key] += 1;
                placing = true;
                window.frameGeometry = Qt.rect(r.x, r.y, r.width, r.height);
                placing = false;
            }
        });
        window.minimizedChanged.connect(() => {
            if (!tilingOn) {
                return;
            }
            if (window.minimized) {
                unmanage(window, key);
            } else {
                manage(window);
            }
        });
        window.desktopsChanged.connect(() => {
            if (tilingOn && !placing) {
                rehome(window);
            }
        });
        window.outputChanged.connect(() => {
            if (tilingOn && !placing) {
                rehome(window);
            }
        });
        window.fullScreenChanged.connect(() => {
            if (!tilingOn) {
                return;
            }
            const record = tiled[key];
            if (record !== undefined) {
                if (!window.fullScreen) {
                    relayout(record.treeKey);
                }
            } else if (!window.fullScreen) {
                manage(window);
            }
        });
        window.maximizedChanged.connect(() => {
            const record = tiled[key];
            if (tilingOn && record !== undefined && window.maximizeMode === 0) {
                relayout(record.treeKey);
            }
        });
        window.interactiveMoveResizeStarted.connect(() => {
            const g = window.frameGeometry;
            pointerStart[key] = Qt.rect(g.x, g.y, g.width, g.height);
        });
        window.interactiveMoveResizeFinished.connect(() => finishPointerChange(window, key));
    }

    // The user dragged or resized a tiled window with the pointer: a drag
    // onto another tile swaps the two windows, a resize moves the edges it
    // shares with its neighbours, anything else puts it back in its tile.
    function finishPointerChange(window, key) {
        const record = tiled[key];
        if (!tilingOn || record === undefined) {
            return;
        }
        const start = pointerStart[key];
        delete pointerStart[key];
        const g = window.frameGeometry;
        const resized = start !== undefined && (Math.abs(start.width - g.width) > 1 || Math.abs(start.height - g.height) > 1);
        if (record.treeKey !== treeKeyOf(window)) {
            const at = Workspace.cursorPos;
            const there = treeKeyOf(window);
            rehome(window, trees[there] !== undefined ? Layout.keyAt(rectsOf(there), at.x, at.y, key) : null);
            return;
        }
        const entry = trees[record.treeKey];
        if (resized) {
            Layout.resizeTo(entry.tree, key, { x: g.x, y: g.y, width: g.width, height: g.height }, areaOf(entry), gap);
            relayout(record.treeKey);
            return;
        }
        const cursor = Workspace.cursorPos;
        const rects = rectsOf(record.treeKey);
        const other = Layout.keyAt(rects, cursor.x, cursor.y, key);
        if (other !== null) {
            Layout.swap(entry.tree, key, entry.tree, other);
        }
        relayout(record.treeKey);
    }

    function start() {
        tilingOn = true;
        const order = Workspace.stackingOrder;
        for (let i = 0; i < order.length; ++i) {
            watch(order[i]);
        }
        // The active window last, so the others open from it the way
        // they were opened.
        const active = Workspace.activeWindow;
        for (let i = 0; i < order.length; ++i) {
            if (order[i] !== active) {
                manage(order[i]);
            }
        }
        if (active) {
            manage(active);
        }
    }

    // Back to free windows, each where it was before it was tiled.
    function stop() {
        tilingOn = false;
        releaseScratch();
        placing = true;
        for (const key in tiled) {
            const record = tiled[key];
            const window = record.window;
            if (!window.deleted && !window.fullScreen && window.maximizeMode === 0) {
                window.frameGeometry = record.restore;
            }
        }
        placing = false;
        restoreOf = {};
        tiled = {};
        trees = {};
        floating = {};
        lastFocused = {};
        monocle = {};
        removeMadeDesktops();
    }

    // Applies or takes back the chosen shortcut set (keys/main.cpp).
    function syncKeys() {
        keysCall.call();
    }

    function readEnabled() {
        const on = KWin.readConfig("Enabled", false) === true || String(KWin.readConfig("Enabled", false)) === "true";
        if (on && !tilingOn) {
            start();
        } else if (!on && tilingOn) {
            stop();
        }
        syncKeys();
    }

    // The windows of the current desktop that focus can move between, on
    // every screen: key -> rectangle.
    function visibleRects() {
        const out = new Map();
        const order = Workspace.stackingOrder;
        for (let i = 0; i < order.length; ++i) {
            const w = order[i];
            if (!w.normalWindow || w.minimized || w.deleted || !w.managed || w.skipTaskbar) {
                continue;
            }
            if (!w.onAllDesktops && w.desktops.indexOf(Workspace.currentDesktop) < 0) {
                continue;
            }
            const g = w.frameGeometry;
            out.set(keyOf(w), { x: g.x, y: g.y, width: g.width, height: g.height, window: w });
        }
        return out;
    }

    function focusTowards(direction) {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active) {
            return;
        }
        const record = tiled[keyOf(active)];
        if (record !== undefined && monocle[record.treeKey]) {
            const step = direction === "left" || direction === "up" ? -1 : 1;
            const other = Layout.cycle(trees[record.treeKey].tree, keyOf(active), step);
            if (other !== null) {
                Workspace.activeWindow = tiled[other].window;
            }
            return;
        }
        const rects = visibleRects();
        const next = Layout.neighbour(rects, keyOf(active), direction);
        if (next !== null) {
            Workspace.activeWindow = rects.get(next).window;
        }
    }

    // The screen next to the screen of window in direction, or null.
    function screenBeside(window, direction) {
        const from = window.output.geometry;
        const screens = Workspace.screens;
        const rects = new Map();
        rects.set("from", { x: from.x, y: from.y, width: from.width, height: from.height });
        for (let i = 0; i < screens.length; ++i) {
            if (screens[i] !== window.output) {
                const g = screens[i].geometry;
                rects.set(String(i), { x: g.x, y: g.y, width: g.width, height: g.height });
            }
        }
        const found = Layout.neighbour(rects, "from", direction);
        return found === null ? null : screens[Number(found)];
    }

    // Swaps the active window with its neighbour in direction, on this
    // screen or the next one; at the edge of the last screen nothing moves.
    function move(direction) {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active) {
            return;
        }
        const key = keyOf(active);
        const record = tiled[key];
        if (record === undefined) {
            return;
        }
        const rects = new Map();
        for (const k in tiled) {
            const w = tiled[k].window;
            if (w.desktops.indexOf(Workspace.currentDesktop) >= 0 && !w.minimized) {
                const g = w.frameGeometry;
                rects.set(k, { x: g.x, y: g.y, width: g.width, height: g.height });
            }
        }
        const other = Layout.neighbour(rects, key, direction);
        if (other !== null) {
            const otherRecord = tiled[other];
            const mine = trees[record.treeKey];
            const theirs = trees[otherRecord.treeKey];
            Layout.swap(mine.tree, key, theirs.tree, other);
            if (record.treeKey !== otherRecord.treeKey) {
                const treeKey = record.treeKey;
                record.treeKey = otherRecord.treeKey;
                otherRecord.treeKey = treeKey;
                relayout(otherRecord.treeKey);
            }
            relayout(record.treeKey);
            return;
        }
        // An empty screen on that side: the window moves there.
        const screen = screenBeside(active, direction);
        if (screen !== null) {
            unmanage(active, key);
            placing = true;
            Workspace.sendClientToScreen(active, screen);
            placing = false;
            manage(active);
        }
    }

    function tileSide(side) {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active) {
            return;
        }
        const key = keyOf(active);
        if (tiled[key] === undefined) {
            delete floating[key];
            manage(active);
        }
        const record = tiled[key];
        if (record === undefined) {
            return;
        }
        Layout.tileSide(trees[record.treeKey].tree, key, side);
        relayout(record.treeKey);
    }

    function resize(how) {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active) {
            return;
        }
        const record = tiled[keyOf(active)];
        if (record !== undefined && Layout.resize(trees[record.treeKey].tree, keyOf(active), how, resizeStep)) {
            relayout(record.treeKey);
        }
    }

    // A floating window comes back where it was before it was tiled,
    // inside the screen, above the tiles.
    function toggleFloating() {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active) {
            return;
        }
        const key = keyOf(active);
        if (floating[key]) {
            delete floating[key];
            manage(active);
            return;
        }
        const record = unmanage(active, key);
        if (record === null) {
            return;
        }
        floating[key] = true;
        delete restoreOf[key];
        const entry = treeFor(active);
        const area = entry !== null ? areaOf(entry) : null;
        let r = record.restore;
        if (area !== null) {
            const width = Math.min(r.width, area.width - 2 * gap);
            const height = Math.min(r.height, area.height - 2 * gap);
            const x = Math.min(Math.max(r.x, area.x + gap), area.x + area.width - gap - width);
            const y = Math.min(Math.max(r.y, area.y + gap), area.y + area.height - gap - height);
            r = Qt.rect(x, y, width, height);
        }
        placing = true;
        active.frameGeometry = r;
        placing = false;
        Workspace.raiseWindow(active);
    }

    function toggleSplit() {
        const active = Workspace.activeWindow;
        const record = tilingOn && active ? tiled[keyOf(active)] : undefined;
        if (record !== undefined && Layout.toggleSplit(trees[record.treeKey].tree, keyOf(active))) {
            relayout(record.treeKey);
        }
    }

    function toggleMonocle() {
        const active = Workspace.activeWindow;
        const record = tilingOn && active ? tiled[keyOf(active)] : undefined;
        if (record !== undefined) {
            monocle[record.treeKey] = !monocle[record.treeKey];
            relayout(record.treeKey);
        }
    }

    function toggleFullScreen() {
        const active = Workspace.activeWindow;
        if (tilingOn && active && active.normalWindow && active.fullScreenable) {
            active.fullScreen = !active.fullScreen;
        }
    }

    function closeActive() {
        const active = Workspace.activeWindow;
        // Meta+Q works with tiling off as well (owner, 12 December).
        if (active && !active.specialWindow && active.closeable) {
            active.closeWindow();
        }
    }

    // The desktop with that number, added when it does not exist yet
    // (Hyprland's workspaces appear when used).
    function desktopNumber(number) {
        while (Workspace.desktops.length < number) {
            const before = Workspace.desktops.length;
            Workspace.createDesktop(before, "");
            if (Workspace.desktops.length === before) {
                return null;
            }
            madeDesktops.push(Workspace.desktops[before].id);
        }
        return Workspace.desktops[number - 1];
    }

    function showDesktop(number) {
        const desktop = tilingOn ? desktopNumber(number) : null;
        if (desktop !== null) {
            Workspace.currentDesktop = desktop;
        }
    }

    // Like Hyprland's movetoworkspace: the window goes and the view follows.
    function sendToDesktop(number) {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active || !active.normalWindow || scratch[keyOf(active)] !== undefined) {
            return;
        }
        const desktop = desktopNumber(number);
        if (desktop !== null) {
            active.desktops = [desktop];
            Workspace.currentDesktop = desktop;
            Workspace.activeWindow = active;
        }
    }

    // Takes back the desktops added for numbered keys that are empty.
    function removeMadeDesktops() {
        const order = Workspace.stackingOrder;
        for (let i = Workspace.desktops.length - 1; i > 0; --i) {
            const desktop = Workspace.desktops[i];
            if (madeDesktops.indexOf(desktop.id) < 0 || order.some(w => w.normalWindow && w.desktops.indexOf(desktop) >= 0)) {
                break;
            }
            Workspace.removeDesktop(desktop);
        }
        madeDesktops = [];
    }

    // The scratchpad, Hyprland's special workspace as far as KWin allows:
    // its windows float above everything on the current desktop, and are
    // minimized while it is hidden, so they stay reachable in the taskbar.
    function showScratch(item) {
        const window = item.window;
        item.shown = true;
        window.desktops = [Workspace.currentDesktop];
        window.minimized = false;
        const r = Workspace.clientArea(KWin.MaximizeArea, Workspace.activeScreen, Workspace.currentDesktop);
        const width = Math.round(r.width * 0.7);
        const height = Math.round(r.height * 0.7);
        placing = true;
        window.frameGeometry = Qt.rect(r.x + Math.round((r.width - width) / 2), r.y + Math.round((r.height - height) / 2), width, height);
        placing = false;
        window.keepAbove = true;
        Workspace.activeWindow = window;
    }

    function toggleScratch() {
        if (!tilingOn) {
            return;
        }
        const items = Object.values(scratch);
        const here = item => item.shown && !item.window.minimized && item.window.desktops.indexOf(Workspace.currentDesktop) >= 0;
        if (items.some(here)) {
            items.forEach(item => {
                item.shown = false;
                item.window.minimized = true;
            });
        } else {
            items.forEach(showScratch);
        }
    }

    // Puts the active window into the scratchpad, or back among the tiles.
    function sendToScratch() {
        const active = Workspace.activeWindow;
        if (!tilingOn || !active || !active.normalWindow || active.specialWindow) {
            return;
        }
        const key = keyOf(active);
        const item = scratch[key];
        if (item !== undefined) {
            delete scratch[key];
            active.keepAbove = item.keptAbove;
            delete floating[key];
            active.desktops = [Workspace.currentDesktop];
            manage(active);
            return;
        }
        const record = unmanage(active, key);
        const g = active.frameGeometry;
        scratch[key] = { window: active, shown: false, keptAbove: active.keepAbove,
            restore: record !== null ? record.restore : Qt.rect(g.x, g.y, g.width, g.height) };
        delete restoreOf[key];
        floating[key] = true;
        active.minimized = true;
    }

    function releaseScratch() {
        Object.values(scratch).forEach(item => {
            if (!item.window.deleted) {
                item.window.keepAbove = item.keptAbove;
                item.window.minimized = false;
                item.window.frameGeometry = item.restore;
            }
        });
        scratch = {};
    }

    DBusCall {
        id: keysCall
        service: "org.@DISTRO_ID@.TilingKeys"
        path: "/TilingKeys"
        dbusInterface: "org.@DISTRO_ID@.TilingKeys"
        method: "Sync"
    }

    DBusCall {
        id: terminalCall
        service: "org.@DISTRO_ID@.TilingKeys"
        path: "/TilingKeys"
        dbusInterface: "org.@DISTRO_ID@.TilingKeys"
        method: "OpenTerminal"
    }

    DBusCall {
        id: filesCall
        service: "org.@DISTRO_ID@.TilingKeys"
        path: "/TilingKeys"
        dbusInterface: "org.@DISTRO_ID@.TilingKeys"
        method: "OpenFiles"
    }

    // Panels and the bottom bar change the free area of a screen; the
    // layouts follow on the next frame.
    Timer {
        id: relayoutSoon
        interval: 0
        onTriggered: tiling.relayoutAll()
    }

    Connections {
        target: Workspace
        function onWindowAdded(window) {
            tiling.watch(window);
            if (window.dock) {
                relayoutSoon.restart();
            }
            tiling.manage(window);
        }
        function onWindowRemoved(window) {
            const key = tiling.keyOf(window);
            tiling.unmanage(window, key);
            delete tiling.floating[key];
            delete tiling.watched[key];
            delete tiling.pointerStart[key];
            delete tiling.restoreOf[key];
            delete tiling.scratch[key];
            delete tiling.insisted[key];
            if (window.dock) {
                relayoutSoon.restart();
            }
        }
        function onWindowActivated(window) {
            if (window && tiling.tiled[tiling.keyOf(window)] !== undefined) {
                tiling.lastFocused[tiling.tiled[tiling.keyOf(window)].treeKey] = tiling.keyOf(window);
            }
        }
        function onScreensChanged() {
            tiling.pruneTrees();
            relayoutSoon.restart();
        }
        function onVirtualScreenGeometryChanged() {
            relayoutSoon.restart();
        }
    }

    Connections {
        target: Options
        function onConfigChanged() {
            tiling.readEnabled();
            // The bottom bar or the top bar may have changed with the
            // layout of the desktop.
            relayoutSoon.restart();
        }
    }

    // The shortcuts. Focus and move use the arrow keys (Nightly 4, item 26):
    // Meta+Ctrl+arrows and Meta+Ctrl+Shift+arrows are KWin's own desktop
    // switching and Meta+Alt+arrows its window switching (read from the
    // running KWin 6.3.6 in a VM), so they use Meta+Ctrl+Alt (focus) and
    // Meta+Ctrl+Alt+Shift (move). Defaults are free in KWin 6.3.6 (src/useractions.cpp,
    // src/virtualdesktops.cpp, src/keyboard_layout.cpp, src/plugins) and in
    // every @DISTRO_NAME@ component (docs/decisions.md ADR-0795). The same
    // list is in Settings > Keyboard Shortcuts (kcm_@DISTRO_ID@_shortcuts).
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-focus-left"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: focus the window on the left")
        sequence: "Meta+Ctrl+Alt+Left"
        onActivated: tiling.focusTowards("left")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-focus-right"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: focus the window on the right")
        sequence: "Meta+Ctrl+Alt+Right"
        onActivated: tiling.focusTowards("right")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-focus-up"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: focus the window above")
        sequence: "Meta+Ctrl+Alt+Up"
        onActivated: tiling.focusTowards("up")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-focus-down"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: focus the window below")
        sequence: "Meta+Ctrl+Alt+Down"
        onActivated: tiling.focusTowards("down")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-move-left"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: move the window left")
        sequence: "Meta+Ctrl+Alt+Shift+Left"
        onActivated: tiling.move("left")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-move-right"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: move the window right")
        sequence: "Meta+Ctrl+Alt+Shift+Right"
        onActivated: tiling.move("right")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-move-up"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: move the window up")
        sequence: "Meta+Ctrl+Alt+Shift+Up"
        onActivated: tiling.move("up")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-move-down"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: move the window down")
        sequence: "Meta+Ctrl+Alt+Shift+Down"
        onActivated: tiling.move("down")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-side-left"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: put the window along the left side")
        sequence: "Meta+Shift+H"
        onActivated: tiling.tileSide("left")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-side-right"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: put the window along the right side")
        sequence: "Meta+Shift+L"
        onActivated: tiling.tileSide("right")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-side-top"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: put the window along the top")
        sequence: "Meta+Shift+K"
        onActivated: tiling.tileSide("up")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-side-bottom"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: put the window along the bottom")
        sequence: "Meta+Shift+J"
        onActivated: tiling.tileSide("down")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-narrower"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: make the window narrower")
        sequence: "Meta+Ctrl+Alt+H"
        onActivated: tiling.resize("narrower")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-wider"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: make the window wider")
        sequence: "Meta+Ctrl+Alt+L"
        onActivated: tiling.resize("wider")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-shorter"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: make the window shorter")
        sequence: "Meta+Ctrl+Alt+K"
        onActivated: tiling.resize("shorter")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-taller"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: make the window taller")
        sequence: "Meta+Ctrl+Alt+J"
        onActivated: tiling.resize("taller")
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-float"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: let the window float or tile it again")
        sequence: "Meta+Shift+F"
        onActivated: tiling.toggleFloating()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-split"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: turn the split")
        sequence: ""
        onActivated: tiling.toggleSplit()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-fullscreen"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: full screen")
        sequence: ""
        onActivated: tiling.toggleFullScreen()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-monocle"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: show one window at a time")
        sequence: ""
        onActivated: tiling.toggleMonocle()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-close"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: close the window")
        sequence: ""
        onActivated: tiling.closeActive()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-terminal"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: open the terminal")
        sequence: ""
        onActivated: terminalCall.call()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-files"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: open the file manager")
        sequence: ""
        onActivated: filesCall.call()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-scratchpad"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: show or hide the scratchpad")
        sequence: ""
        onActivated: tiling.toggleScratch()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-to-scratchpad"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut", "Tiled windows: move the window to the scratchpad or back")
        sequence: ""
        onActivated: tiling.sendToScratch()
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-1"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 1)
        sequence: ""
        onActivated: tiling.showDesktop(1)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-1"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 1)
        sequence: ""
        onActivated: tiling.sendToDesktop(1)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-2"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 2)
        sequence: ""
        onActivated: tiling.showDesktop(2)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-2"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 2)
        sequence: ""
        onActivated: tiling.sendToDesktop(2)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-3"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 3)
        sequence: ""
        onActivated: tiling.showDesktop(3)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-3"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 3)
        sequence: ""
        onActivated: tiling.sendToDesktop(3)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-4"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 4)
        sequence: ""
        onActivated: tiling.showDesktop(4)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-4"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 4)
        sequence: ""
        onActivated: tiling.sendToDesktop(4)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-5"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 5)
        sequence: ""
        onActivated: tiling.showDesktop(5)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-5"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 5)
        sequence: ""
        onActivated: tiling.sendToDesktop(5)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-6"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 6)
        sequence: ""
        onActivated: tiling.showDesktop(6)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-6"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 6)
        sequence: ""
        onActivated: tiling.sendToDesktop(6)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-7"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 7)
        sequence: ""
        onActivated: tiling.showDesktop(7)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-7"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 7)
        sequence: ""
        onActivated: tiling.sendToDesktop(7)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-8"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 8)
        sequence: ""
        onActivated: tiling.showDesktop(8)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-8"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 8)
        sequence: ""
        onActivated: tiling.sendToDesktop(8)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-9"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 9)
        sequence: ""
        onActivated: tiling.showDesktop(9)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-9"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 9)
        sequence: ""
        onActivated: tiling.sendToDesktop(9)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-desktop-10"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: go to desktop %1", 10)
        sequence: ""
        onActivated: tiling.showDesktop(10)
    }
    ShortcutHandler {
        name: "@DISTRO_ID@-tiling-send-10"
        text: i18ndc("@DISTRO_ID@-tiling", "@action global shortcut %1 is a number", "Tiled windows: move the window to desktop %1", 10)
        sequence: ""
        onActivated: tiling.sendToDesktop(10)
    }

    Component.onCompleted: readEnabled()
}
