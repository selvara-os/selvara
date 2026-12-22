/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents

// One window in Panorama. It flies from where it is on the desktop to its
// cell by the effect's progress; a click brings it forward, dragging it
// onto a desktop of the strip moves it there.
Item {
    id: tile

    required property QtObject window
    required property int index
    required property Item view
    required property QtObject theme
    property bool selected: false
    property var cell: null

    // Applications whose windows are see-through in places: Files (its
    // sidebar) and the other applications of this system.
    readonly property bool glass: {
        const id = String(window.resourceClass).toLowerCase();
        return id === "org.kde.dolphin" || id.startsWith("org.@DISTRO_ID@.") || id.startsWith("@DISTRO_ID@-");
    }
    readonly property string key: window.internalId.toString()
    readonly property rect frame: window.frameGeometry
    readonly property rect screenGeometry: view.targetScreen.geometry
    readonly property real progress: view.progress
    readonly property bool hovered: hover.hovered
    // A window that appears while Panorama is open (another desktop, a new
    // window) fades in on its cell instead of flying.
    property real entrance: 1

    signal activated()

    // From the desktop (0) to the cell (1). Without a cell yet the window
    // stays where it is.
    readonly property real realX: frame.x - screenGeometry.x
    readonly property real realY: frame.y - screenGeometry.y
    readonly property real cellX: cell ? cell.x : realX
    readonly property real cellY: cell ? cell.y : realY
    readonly property real cellWidth: cell ? cell.width : frame.width
    readonly property real cellHeight: cell ? cell.height : frame.height

    x: realX + (cellX - realX) * progress
    y: realY + (cellY - realY) * progress
    width: Math.max(1, frame.width + (cellWidth - frame.width) * progress)
    height: Math.max(1, frame.height + (cellHeight - frame.height) * progress)
    z: content.Drag.active ? 1000 : view.chosen === window ? 999 : window.stackingOrder
    opacity: entrance

    Accessible.role: Accessible.Button
    Accessible.name: window.caption
    Accessible.description: i18ndc("@DISTRO_ID@-panorama", "@info:whatsthis", "Opens this window. Drag it onto a desktop at the top to move it there.")
    Accessible.onPressAction: tile.activated()

    NumberAnimation {
        id: enter
        target: tile
        property: "entrance"
        from: 0
        to: 1
        duration: tile.theme.fade
    }

    Component.onCompleted: {
        if (view.effect.opened && view.effect.progress > 0.99 && !view.effect.instant) {
            enter.start();
        }
    }

    Item {
        id: content
        width: tile.width
        height: tile.height
        Drag.active: drag.active
        Drag.keys: ["@DISTRO_ID@-panorama-window"]
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2
        Drag.source: tile
        // While dragged it shrinks so the desktops under it stay visible.
        scale: drag.active ? Math.min(1, 160 / Math.max(tile.width, tile.height)) : (tile.hovered && tile.progress > 0.99 ? 1.02 : 1)

        Behavior on scale {
            enabled: !tile.view.effect.instant
            NumberAnimation { duration: tile.theme.microDuration; easing.type: Easing.OutCubic }
        }

        // Only the windows with glass pay for the blur under them.
        Loader {
            anchors.fill: parent
            active: tile.view.blur && tile.glass
            sourceComponent: GlassUnder {
                tile: content.parent
                shape: thumbnail
            }
        }

        KWinComponents.WindowThumbnail {
            id: thumbnail
            anchors.fill: parent
            wId: tile.window.internalId
        }

        // The selection ring: keyboard focus and the pointer.
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: tile.theme.radiusWindow + 3
            color: "transparent"
            border.width: 3
            border.color: tile.theme.focusRing
            visible: (tile.selected || tile.hovered) && tile.progress > 0.99 && !drag.active
        }

        // The app's icon and the window's title under it.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.bottom
            anchors.topMargin: tile.theme.spacingS
            spacing: tile.theme.spacingXs
            opacity: Math.max(0, (tile.progress - 0.7) / 0.3)
            visible: opacity > 0 && !drag.active

            Kirigami.Icon {
                width: tile.theme.windowLabelHeight
                height: tile.theme.windowLabelHeight
                source: tile.window.icon
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                width: Math.min(implicitWidth, Math.max(60, tile.width - 28))
                text: tile.window.caption
                elide: Text.ElideRight
                color: tile.theme.text
                font.pixelSize: tile.theme.fontBody
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    HoverHandler {
        id: hover
    }

    TapHandler {
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: tile.activated()
    }

    DragHandler {
        id: drag
        target: content
        enabled: tile.progress > 0.99
        onActiveChanged: {
            tile.view.dragActive = active;
            if (!active) {
                content.Drag.drop();
                content.x = 0;
                content.y = 0;
            }
        }
    }
}
