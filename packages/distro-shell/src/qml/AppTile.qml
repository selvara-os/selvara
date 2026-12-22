/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

import ShellPrivate

// One application in a grid: icon and name.
Item {
    id: tile

    property string name: ""
    property string iconName: ""
    property string desktopId: ""
    property bool current: false
    property int iconSize: Tokens.size.appGridIcon
    // Its place in the order of arrival, and the number of the arrival.
    property int order: 0
    property int arrival: 0
    property real shownIn: 1
    // Search makes its tiles again for every letter typed: a new tile shows
    // as it is, and only later changes of it move. Animating from the start
    // made the chosen application flash at each letter.
    property bool settled: false
    Timer {
        interval: 250
        running: true
        onTriggered: tile.settled = true
    }
    function enter() {
        if (Motion.reduced)
            return;
        entrance.stop();
        shownIn = 0;
        entrance.start();
    }
    onArrivalChanged: if (arrival > 0) enter()
    opacity: Math.min(1, shownIn * 1.4)
    transform: Translate {
        y: (1 - tile.shownIn) * 18
    }
    SequentialAnimation {
        id: entrance
        PauseAnimation {
            duration: Math.min(tile.order, 20) * 14
        }
        NumberAnimation {
            target: tile
            property: "shownIn"
            to: 1
            duration: 260
            easing.type: Easing.OutBack
            easing.overshoot: 1.1
        }
    }

    signal activated()
    // Started from the right-click menu (AppMenu.qml).
    signal launchedFromMenu()
    // The tile is being dragged out (to the dock): first by the handler,
    // then by the drag of the system, which takes the pointer from it.
    readonly property bool dragging: dragHandler.active || systemDrag
    property bool systemDrag: false

    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.onPressAction: activated()

    HoverHandler {
        id: hover
    }

    TapHandler {
        id: press
        onTapped: tile.activated()
    }

    // The right-click menu is made when it opens and destroyed when it
    // closes: one made for every tile cost Search and the launcher most
    // of a frame for each set of results (ADR-0416). At a point of the
    // tile, or at its middle for the keyboard.
    function openMenu(position) {
        if (tile.desktopId.length === 0)
            return;
        const menu = appMenuComponent.createObject(tile, { parent: tile, desktopId: tile.desktopId });
        menu.launched.connect(tile.launchedFromMenu);
        menu.closed.connect(() => Qt.callLater(menu.destroy));
        menu.openAt(position);
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => tile.openMenu(eventPoint.position)
    }
    Component {
        id: appMenuComponent
        AppMenu {}
    }

    // Dragged onto the dock, the application is pinned there
    // (docs/beta1-spec.md 8.5). A drag of the system, so its icon follows
    // the pointer out of the panel; the dock accepts the application's
    // desktop id (Dock.qml). With the mouse only: a finger scrolls the grid.
    // The drag shows the icon's own file: a picture grabbed from the panel
    // does not always arrive in a popup that is not redrawing. It starts
    // a moment after the handler takes the pointer: the drag of the system
    // runs its own loop from the moment it starts, so the popup first
    // takes away its click catcher (ShellPopup.draggingOut), which
    // otherwise receives the drop instead of the dock.
    // The picture is set only when a drag begins: Drag.imageSource loads
    // and rasterises the icon on the main thread as soon as it is set, so a
    // binding would do it for every tile whenever the grid creates its
    // tiles (ADR-0416).
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction
    Drag.mimeData: ({ "application/x-@DISTRO_ID@-desktop-id": tile.desktopId })
    Drag.imageSourceSize: Qt.size(icon.width, icon.width)
    Drag.hotSpot.x: icon.width / 2
    Drag.hotSpot.y: icon.width / 2
    Drag.onDragStarted: tile.systemDrag = true
    Drag.onDragFinished: dropAction => {
        tile.systemDrag = false;
        if (ShellSurface.tracing) {
            ShellSurface.trace("app tile drag finished " + tile.desktopId + " action=" + dropAction);
        }
    }
    DragHandler {
        id: dragHandler
        enabled: tile.desktopId.length > 0
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        target: null
        onActiveChanged: {
            if (ShellSurface.tracing) {
                ShellSurface.trace("app tile drag " + tile.desktopId + " active=" + active);
            }
            if (active) {
                tile.Drag.imageSource = icon.file;
                Qt.callLater(() => {
                    if (dragHandler.active) {
                        tile.Drag.active = true;
                    }
                });
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.xs
        radius: Tokens.radius.l
        color: tile.current ? Tokens.color.selectionTint : (hover.hovered ? Tokens.color.controlHover : "transparent")
        border.width: tile.current ? 1 : 0
        border.color: Qt.alpha(Tokens.color.accent, 0.7)
        Behavior on color {
            enabled: tile.settled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        scale: press.pressed ? 0.95 : 1
        Spring on scale {
            enabled: tile.settled
            preset: Motion.micro
        }
    }

    AsyncIcon {
        id: icon
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Tokens.spacing.m
        width: tile.iconSize
        source: tile.iconName
        appIcon: true
        // The icon lifts under the pointer or the keyboard, and gives way
        // under a press.
        scale: Motion.reduced ? 1 : press.pressed ? 0.9 : hover.hovered || tile.current ? 1.1 : 1
        Spring on scale {
            enabled: tile.settled
            preset: Motion.micro
        }
    }

    Text {
        anchors.top: icon.bottom
        anchors.topMargin: Tokens.spacing.s
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Tokens.spacing.s
        anchors.rightMargin: Tokens.spacing.s
        horizontalAlignment: Text.AlignHCenter
        text: tile.name
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 2
        wrapMode: Text.Wrap
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.caption
        font.weight: Tokens.font.medium
    }
}
