/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Window

import org.kde.layershell as LayerShell

import org.@DISTRO_ID@.design

import ShellPrivate

// A small pill beside an item of the taskbar (its name, a volume level), on
// a surface of its own. A surface has one blur region, and KWin blurs from
// its bounding rectangle: drawn on the bar's surface, a pill above the bar
// made that rectangle taller, and the whole top of the bar darkened with
// what lies over it whenever the pointer was on an icon.
Window {
    id: bubble

    // The bar's surface, and the pill's top left corner in it.
    required property Window host
    property point place
    // How much of the pill shows; the surface exists only while some does.
    property real shownOpacity: 0
    property alias radius: back.radius
    default property alias content: back.data

    transientParent: null
    screen: host.screen
    color: "transparent"
    width: Math.max(1, Math.ceil(back.width))
    height: Math.max(1, Math.ceil(back.height))
    property alias pillWidth: back.width
    property alias pillHeight: back.height
    visible: shownOpacity > 0

    LayerShell.Window.scope: "utility"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.screenConfiguration: LayerShell.Window.ScreenFromQWindow

    function follow() {
        const origin = host.screenOrigin();
        ShellSurface.setLayerPosition(bubble, Math.round(origin.x + place.x), Math.round(origin.y + place.y));
    }
    onPlaceChanged: follow()
    onVisibleChanged: if (visible) {
        follow();
        // The pointer goes through to what is under the pill.
        ShellSurface.setInputRegion(bubble, Qt.rect(0, 0, 0, 0));
    }
    Component.onCompleted: ScreenGuard.keepRole(bubble)

    GlassBackground {
        id: back
        radius: Tokens.radius.pill
        color: Tokens.color.tooltip
        opacity: bubble.shownOpacity
    }
}
