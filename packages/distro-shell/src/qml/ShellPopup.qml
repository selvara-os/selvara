/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "TaskbarGeometry.js" as TaskbarGeometry

import org.kde.kirigami as Kirigami
import org.kde.layershell as LayerShell

import org.@DISTRO_ID@.design

import ShellPrivate

// Base of the shell's popups (control center, notification history,
// clipboard, launcher, Spotlight, menus and dialogs). The surface is only
// as large as the panel and the path its opening animation takes, so an
// animation frame draws that area and not the whole screen (ADR-0172); a
// second, transparent surface under it covers the screen and draws once,
// so a click outside the panel closes it. Escape closes it too, and while
// open it owns the keyboard. A popup that covers the screen anyway (the
// full-screen launcher) sets coversScreen and needs no second surface; it
// can leave a strip along an edge free (bottomReserve and the like) for a
// surface that must stay above it (the taskbar), and put what fades without zooming (its
// background) in backdrop.
Window {
    id: popup

    // The panel's content and where it sits on the screen.
    default property alias content: panel.data
    // Under the panel, over the whole surface: fades with the panel but
    // does not grow from the origin.
    property alias backdrop: backdropItem.data
    property real panelX: 0
    property real panelY: 0
    property real panelWidth: 0
    property real panelHeight: 0
    // The tallest the panel gets while open (Spotlight's results), so the
    // surface keeps one size while the panel grows.
    property real reservedHeight: panelHeight
    // Items beside the panel, placed in the surface's coordinates (the
    // flyouts of the desktop menu): not clipped by the panel's layer, so
    // each draws its own glass. They fade with the panel. The surface must
    // reach them: reservedArea.
    property alias beside: besideItem.data
    // What the surface covers besides the panel and its path, in screen
    // coordinates, so it keeps one size while the items beside the panel
    // come and go. Empty for none.
    property rect reservedArea: Qt.rect(0, 0, 0, 0)
    // Off when the content draws its own surfaces (Spotlight).
    property bool panelBackground: true
    // Panels 12, menus 10 (docs/beta1-spec.md 6.5).
    property real panelRadius: Tokens.radius.panel
    // The trigger the panel was opened from, in screen coordinates (its
    // centre and size; set by the shell when a button of the bar opens it).
    property real triggerX: NaN
    property real triggerY: NaN
    property real triggerWidth: 0
    property real triggerHeight: 0

    // The panel stands beside the taskbar (the menus and panels of its
    // buttons), not on its own in the middle of the screen.
    property bool besideBar: false
    // The bar the panel was opened from; the main screen's otherwise.
    property var barWindow: null
    readonly property var taskbar: barWindow ?? TaskbarPlace.primary
    // A bar that hides by itself stays up while a panel beside it is open;
    // closing, only while the pointer is still on the bar, so the bar
    // leaves with the panel and does not leave and come back under the
    // pointer.
    readonly property bool holdsBar: besideBar && (opened || (visible && pointerOnBar))
    property var heldBar: null
    onHoldsBarChanged: {
        if (heldBar)
            heldBar.openPanels -= 1;
        heldBar = holdsBar && taskbar ? taskbar : null;
        if (heldBar)
            heldBar.openPanels += 1;
    }
    // Where the pointer is while the panel is open: on the panel, or, through
    // the click catcher, on the bar.
    readonly property bool pointerOnPanel: panelHover.hovered
    readonly property bool pointerOnBar: {
        if (!restHover.hovered)
            return false;
        const at = restHover.point.position;
        const reach = barPlace.depth + barPlace.gap;
        return barEdge === "bottom" ? at.y >= dismissArea.height - reach : barEdge === "top" ? at.y + dismissInset <= reach
            : barEdge === "left" ? at.x <= reach : at.x >= dismissArea.width - reach;
    }
    // Set by a panel that goes with its bar: with a bar that hides by
    // itself, it closes a moment after the pointer has left both.
    property bool leavesWithBar: false
    readonly property bool pointerNear: pointerOnPanel || pointerOnBar
    property bool pointerCame: false
    onPointerNearChanged: {
        if (pointerNear) {
            pointerCame = true;
            leaveTimer.stop();
        } else if (leavesWithBar && opened && pointerCame) {
            leaveTimer.restart();
        }
    }
    Timer {
        id: leaveTimer
        interval: 400
        onTriggered: if (popup.opened && !popup.pointerNear && !popup.draggingOut && popup.taskbar && popup.taskbar.autoHide) popup.close()
    }
    // The most a bar takes of its edge: floating, with its gap.
    readonly property real barSpace: Tokens.size.taskbarHeight + Tokens.size.taskbarEdgeGap
    readonly property string barEdge: taskbar ? taskbar.edge : "bottom"
    readonly property bool barVertical: TaskbarGeometry.isVertical(barEdge)
    // Read from the bar's own properties, so an open panel follows the bar
    // while it joins its edge or floats again.
    // A closed popup reads where the bar comes to rest instead: following it
    // while nothing is shown made every popup of the shell work out its place
    // again on each frame of that motion (ADR-0911).
    readonly property bool followsBar: opened || visible
    readonly property var barPlace: ({
        edge: barEdge,
        depth: !taskbar ? barSpace : followsBar ? taskbar.barDepth : taskbar.restDepth,
        gap: !taskbar ? Tokens.size.taskbarPopupGap : followsBar ? taskbar.popupGap : taskbar.restPopupGap,
        start: !taskbar ? 0 : followsBar ? taskbar.barStart : taskbar.restStart,
        end: !taskbar ? (barVertical ? screenHeight : screenWidth) : followsBar ? taskbar.barEnd : taskbar.restEnd
    })
    readonly property var barScreen: ({ width: screenWidth, height: screenHeight, margin: Tokens.size.panelGap })
    // The room a panel beside the bar may take.
    readonly property real besideWidth: screenWidth - (barVertical ? barSpace : 0) - Tokens.size.panelGap * 2
    readonly property real besideHeight: screenHeight - (barVertical ? 0 : barSpace) - Tokens.size.panelGap * 2
    function besideX(width) {
        return TaskbarGeometry.panelX(barPlace, barScreen, triggerX, width);
    }
    function besideY(height) {
        return TaskbarGeometry.panelY(barPlace, barScreen, triggerY, triggerHeight, height);
    }
    function barStartX(width) {
        return TaskbarGeometry.startX(barPlace, barScreen, width);
    }
    function barStartY(height) {
        return TaskbarGeometry.startY(barPlace, barScreen, height);
    }
    readonly property bool hangsFromBottom: besideBar && TaskbarGeometry.hangsFromBottom(barPlace, barScreen, triggerY)

    // Where the surface of an item lies on its screen: a bar's surface is at
    // its edge (Dock.screenOrigin).
    function surfaceOrigin(item) {
        const window = item ? item.Window.window : null;
        if (window && typeof window.screenOrigin === "function")
            return window.screenOrigin();
        // An item of another popup (the power menu opens from the Start
        // menu): its window is a surface placed on the screen, and the
        // item's position in it is not a position on the screen.
        if (window && window.surface !== undefined && window.surface.x !== undefined)
            return Qt.point(window.surface.x, window.surface.y);
        return Qt.point(0, 0);
    }
    // The bar an item belongs to: its own window, or the bar of the popup
    // it is in.
    function barOf(item) {
        const window = item ? item.Window.window : null;
        if (!window)
            return null;
        if (window.isTaskbar === true)
            return window;
        return window.barWindow ?? null;
    }
    function setTrigger(item) {
        if (opened || !item)
            return;
        barWindow = barOf(item);
        const centre = item.mapToItem(null, item.width / 2, item.height / 2);
        const origin = surfaceOrigin(item);
        triggerX = centre.x + origin.x;
        triggerY = centre.y + origin.y;
        triggerWidth = item.width;
        triggerHeight = item.height;
    }
    // For a panel whose height follows its rows (notifications, the menus of
    // the bar): a new height is reached on a curve instead of in one frame,
    // from the side the panel hangs from (the bar's, or its top).
    property bool easesHeight: false
    property real shownHeight: panelHeight
    Behavior on shownHeight {
        // Not while the panel itself is opening.
        enabled: popup.easesHeight && popup.opened && popup.progress > 0.95 && Tokens.motion.enabled && !Motion.reduced
        NumberAnimation {
            id: heightEase
            duration: Tokens.motion.normal
            easing.type: Tokens.motion.easing
        }
    }
    readonly property real shownY: easesHeight && hangsFromBottom ? panelY + panelHeight - shownHeight : panelY
    // While such a panel is open its surface only grows: a surface moved
    // and resized as the panel settles could show one displaced frame.
    property real keptTop: Infinity
    property real keptBottom: -Infinity
    function keepExtent() {
        if (!easesHeight || !visible)
            return;
        keptTop = Math.min(keptTop, panelY);
        keptBottom = Math.max(keptBottom, panelY + panelHeight);
    }
    // Once both the height and the place have taken their new values.
    onPanelHeightChanged: Qt.callLater(popup.keepExtent)
    onPanelYChanged: Qt.callLater(popup.keepExtent)

    // The point the panel grows from when it opens, in screen coordinates
    // (the trigger, or the top centre of the panel), and its scale when
    // closed: about the trigger's size, never larger than the shared
    // starting scale (docs/beta1-spec.md 7.3).
    // Opened from the keyboard, a panel beside the bar grows from the side
    // next to the bar.
    property real originX: !isNaN(triggerX) ? triggerX
        : besideBar && barVertical ? (barEdge === "left" ? panelX : panelX + panelWidth) : panelX + panelWidth / 2
    property real originY: !isNaN(triggerY) ? triggerY
        : besideBar && hangsFromBottom ? panelY + panelHeight : panelY
    property real closedScale: triggerWidth > 0 ? Math.min(Motion.bornScale, Math.max(0.3, triggerWidth / Math.max(1, panelWidth))) : Motion.bornScale
    property bool opened: false
    // How many times the popup has opened: pieces of its content arrive on
    // it (Entrance).
    property int openings: 0

    // From 0, closed at the trigger, to 1, open in place; past 1 while the
    // spring overshoots. Opening and closing are the same spring, and
    // either turns into the other midway from where the panel is.
    property real progress: opened ? 1 : 0
    // The spring of the whole popup: snappy for menus and panels, glide
    // for the full-screen launcher.
    property SpringPreset motionPreset: Motion.snappy
    Spring on progress {
        preset: popup.motionPreset
        reduced: Spring.Fade
    }
    // Off for a popup whose content has its own entrance (the launcher's
    // cascade): the panel itself is not blurred.
    property bool bornBlurred: true
    readonly property real size: Motion.reduced ? 1 : closedScale + (1 - closedScale) * progress
    readonly property real haze: Motion.reduced || !bornBlurred ? 0 : Motion.bornBlur * Math.max(0, 1 - progress)
    // Unmap the surfaces once the panel is back at its trigger.
    onProgressChanged: if (!opened && progress <= 0.001 && visible) unmap()
    property bool coversScreen: false
    // Something is being dragged out of the popup (an application, to the
    // dock): the click catcher steps aside so the drop reaches what is
    // under it.
    property bool draggingOut: false
    onDraggingOutChanged: if (opened && !coversScreen && !x11) dismissArea.visible = !draggingOut
    property real bottomReserve: 0
    property real topStrip: 0
    // The strip along the top the click catcher leaves free, so a bar's
    // own buttons still get the pointer (the application menus: moving
    // from one title to the next opens its menu).
    property real dismissInset: 0
    // The same at the sides, for a dock upright along one of them.
    property real leftReserve: 0
    property real rightReserve: 0
    readonly property bool x11: SessionControl.sessionType === "x11"
    // On X11 a popup closes when it loses the keyboard. A click on the
    // button that opened it takes the keyboard first and then asks to
    // toggle: that toggle must leave it closed, not open it again.
    property double closedByFocusAt: 0
    onActiveChanged: if (x11 && !active && opened) {
        closedByFocusAt = Date.now();
        close();
    }

    // Nothing stays open behind the lock screen: after unlocking, the popup
    // would be there without the keyboard, and Escape would not close it.
    property Connections lockWatch: Connections {
        target: LockState
        function onLockedChanged() {
            if (LockState.locked && popup.opened)
                popup.close();
        }
    }

    // The screen the popup opens on: the one of the bar that opened it
    // (ADR-0225), the main one otherwise.
    property var targetScreen: ScreenGuard.primary
    screen: targetScreen

    // Before opening: take the screen of the item that opens the popup.
    function moveTo(item) {
        if (!opened && item && item.Window.window && item.Window.window.screen)
            targetScreen = item.Window.window.screen;
    }

    // The screen, in logical pixels; the popups place their panel in it. A
    // scale factor of the desktop is already taken out of these (a 4K panel
    // at 200% reads as 1920x1080), so nothing here counts it twice.
    readonly property real screenWidth: Screen.width
    readonly property real screenHeight: Screen.height
    // What the screen leaves free: a panel stays inside this.
    readonly property rect availableArea: targetScreen && targetScreen.availableGeometry && targetScreen.availableGeometry.width > 0
        ? targetScreen.availableGeometry : Qt.rect(0, 0, screenWidth, screenHeight)

    // A popup is as large as its screen and its content want, not as a fixed
    // number of pixels. The sizes of the design system were drawn at
    // 1920x1080, where screenScale is 1; on a smaller screen, or in a smaller
    // mode of the same panel such as 1600x900, the panels and their rows
    // shrink, on a larger one they grow, between what stays readable and what
    // still reads as a panel over the desktop. Text and the 4 px spacing keep
    // their size: what changes is the room a popup takes, which is what made
    // it look enormous on a small screen. The screen is the one of this
    // surface, not the first one of the session, so a popup opens with the
    // proportions of the screen it opens on.
    readonly property real screenScale: Math.round(Math.min(1.3, Math.max(0.85,
        Math.min(screenWidth / 1920, screenHeight / 1080))) * 100) / 100
    // A size of the design system (Tokens.size) as this screen wants it.
    function sized(value) {
        return Math.round(value * screenScale);
    }
    // Where the screen stops for the shell: the lower edge of the area the
    // bar and the dock leave free, which is the bottom of the screen when the
    // bar's reserve is already counted in where the panel starts.
    readonly property real freeBottom: Math.min(screenHeight, availableArea.y + availableArea.height)
    // The most a panel may take on this screen: a gap from its edges.
    readonly property real maxPanelWidth: Math.max(160, Math.min(screenWidth, availableArea.width) - Tokens.size.panelGap * 2)
    readonly property real maxPanelHeight: Math.max(160, freeBottom - Tokens.size.panelGap * 2)
    // The room a panel whose top edge is at y has under it, a gap from the
    // bottom of the screen: content taller than this scrolls instead of
    // running off the screen.
    function roomBelow(y) {
        return Math.max(120, freeBottom - y - Tokens.size.panelGap);
    }

    // The surface on the screen: the panel and the opening animation's path
    // from its origin, with a margin for what is drawn at the panel's edge.
    readonly property int margin: Tokens.spacing.xl
    readonly property rect surface: coversScreen
        ? Qt.rect(leftReserve, topStrip, Math.max(1, screenWidth - leftReserve - rightReserve), Math.max(1, screenHeight - topStrip - bottomReserve)) : bounds()

    function bounds() {
        let minX = Math.min(panelX, originX);
        let minY = Math.min(panelY, originY);
        let maxX = Math.max(panelX + panelWidth, originX);
        let maxY = Math.max(panelY + reservedHeight, originY);
        minY = Math.min(minY, keptTop);
        maxY = Math.max(maxY, keptBottom);
        if (reservedArea.width > 0 && reservedArea.height > 0) {
            minX = Math.min(minX, reservedArea.x);
            minY = Math.min(minY, reservedArea.y);
            maxX = Math.max(maxX, reservedArea.x + reservedArea.width);
            maxY = Math.max(maxY, reservedArea.y + reservedArea.height);
        }
        const left = Math.max(0, Math.floor(minX) - margin);
        const top = Math.max(0, Math.floor(minY) - margin);
        const right = Math.min(screenWidth, Math.ceil(maxX) + margin);
        const bottom = Math.min(screenHeight, Math.ceil(maxY) + margin);
        return Qt.rect(left, top, Math.max(1, right - left), Math.max(1, bottom - top));
    }

    function place() {
        ShellSurface.setLayerPosition(popup, surface.x, surface.y);
    }

    function open() {
        hideTimer.stop();
        if (ShellSurface.tracing)
            ShellSurface.trace("popup open " + title + " surface=" + surface.x + "," + surface.y + " " + surface.width + "x" + surface.height
                + " panel=" + panelX + "," + panelY + " " + panelWidth + "x" + panelHeight + " origin=" + originX + "," + originY
                + " bar=" + barEdge + " depth=" + barPlace.depth + " ends=" + barPlace.start + "-" + barPlace.end);
        place();
        // The click catcher first, so it stacks under the panel's surface.
        // On X11 a click elsewhere takes the keyboard from the popup, which
        // then closes (onActiveChanged below), so it needs no catcher
        // (ADR-0226).
        dismissArea.visible = !coversScreen && !x11;
        visible = true;
        if (!opened) {
            openings += 1;
            pointerCame = false;
        }
        opened = true;
        keepExtent();
    }

    function close() {
        opened = false;
        hideTimer.restart();
    }

    function toggle() {
        if (opened)
            close();
        else if (!x11 || Date.now() - closedByFocusAt > 400)
            open();
    }

    // KWin types a layer surface by its scope (desktop, dock, notification,
    // on-screen-display, utility, ...); any other scope makes it a normal
    // window, which KWin's window effects animate and round (ADR-0181).
    // Utility: not animated by KWin, not in the window switcher.
    LayerShell.Window.scope: "utility"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive
    LayerShell.Window.screenConfiguration: LayerShell.Window.ScreenFromQWindow

    color: "transparent"
    width: surface.width
    height: surface.height
    visible: false
    onSurfaceChanged: place()
    Component.onCompleted: {
        ShellSurface.releaseWhenHidden(popup);
        ScreenGuard.keepRole(popup);
    }

    function unmap() {
        hideTimer.stop();
        popup.visible = false;
        dismissArea.visible = false;
        keptTop = Infinity;
        keptBottom = -Infinity;
    }
    // In case the spring does not run (animations off): unmap anyway.
    Timer {
        id: hideTimer
        interval: Tokens.motion.slow * 2
        onTriggered: popup.unmap()
    }

    // The rest of the screen: transparent, drawn once when shown, and a
    // click on it closes the popup. A top-level surface of its own, not a
    // child of the popup's.
    property Window dismissArea: Window {
        id: dismissWindow
        transientParent: null
        LayerShell.Window.scope: "utility"
        LayerShell.Window.layer: LayerShell.Window.LayerOverlay
        LayerShell.Window.anchors: (popup.dismissInset > 0 ? 0 : LayerShell.Window.AnchorTop) | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
        LayerShell.Window.exclusionZone: -1
        LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
        LayerShell.Window.screenConfiguration: LayerShell.Window.ScreenFromQWindow
        screen: popup.targetScreen
        color: "transparent"
        width: popup.screenWidth
        height: popup.screenHeight - popup.dismissInset
        visible: false
        Component.onCompleted: {
            ShellSurface.releaseWhenHidden(dismissWindow);
            ScreenGuard.keepRole(dismissWindow);
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: popup.close()
            // Escape does the same for the keyboard and screen readers.
            Accessible.ignored: true
        }
        HoverHandler {
            id: restHover
            enabled: popup.besideBar
        }
    }

    FocusScope {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: popup.close()

        HoverHandler {
            id: panelHover
            enabled: popup.besideBar
        }

        // Outside the panel: close.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: popup.close()
            // Escape does the same for the keyboard and screen readers.
            Accessible.ignored: true
        }

        Item {
            id: backdropItem
            anchors.fill: parent
            opacity: Math.min(1, Math.max(0, popup.progress))
        }

        GlassBackground {
            id: panel

            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false

            x: popup.panelX - popup.surface.x
            y: popup.shownY - popup.surface.y
            width: popup.panelWidth
            height: popup.shownHeight
            // Rows that are already there wait inside the card as it grows.
            clip: heightEase.running
            radius: popup.panelRadius
            glass: popup.panelBackground
            color: popup.panelBackground ? Tokens.color.panel : "transparent"
            // Opaque over the first part of the motion, blurred to sharp
            // over all of it (7.3).
            opacity: Motion.reduced ? Math.min(1, Math.max(0, popup.progress)) : Math.min(1, Math.max(0, popup.progress) / Motion.bornOpaqueAt)
            transform: Scale {
                origin.x: popup.originX - popup.panelX
                origin.y: popup.originY - popup.shownY
                xScale: popup.size
                yScale: popup.size
            }
            // The layer exists from the first frame the popup is shown to
            // its last, so the closing blur reuses the opening's layer: a
            // layer turned on under content already on screen shows nothing
            // for one frame. The blur itself runs only while the panel
            // moves (haze above zero), at rest the layer is a plain copy.
            layer.enabled: popup.visible
            layer.effect: MultiEffect {
                blurEnabled: popup.haze > 0.05
                blurMax: 32
                blur: popup.haze / 32
                autoPaddingEnabled: true
            }

            // Inside the panel: keep the click.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                z: -1
            }
        }

        // Above the panel and outside its layer.
        Item {
            id: besideItem

            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            Kirigami.Theme.inherit: false

            anchors.fill: parent
            opacity: panel.opacity
        }
    }
}
