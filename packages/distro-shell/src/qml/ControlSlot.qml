/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The place of one control on the control center's grid (ControlGrid). While
// arranging, it is the thing that is dragged, resized and removed: with the
// pointer, or with the keyboard when focused.
Item {
    id: slot

    required property Item grid
    required property string controlId
    required property Component content

    // From ControlGrid.relayout.
    property var place: grid.placeOf[controlId]
    property real targetX: 0
    property real targetY: 0
    property real dragX: 0
    property real dragY: 0
    readonly property bool placed: place !== undefined
    readonly property bool editing: grid.editing
    readonly property bool dragged: grid.dragId === controlId
    readonly property string size: placed ? place.size : ""
    readonly property int span: placed ? place.span : 1
    readonly property var sizes: placed ? place.sizes : []
    readonly property string name: grid.host.controlName(controlId)
    readonly property real naturalHeight: loader.item ? loader.item.implicitHeight : 0
    onNaturalHeightChanged: grid.scheduleLayout()

    visible: placed
    width: placed ? span * grid.columnWidth + (span - 1) * grid.spacing : 0
    x: dragged ? dragX : targetX
    y: dragged ? dragY : targetY
    z: dragged ? 3 : activeFocus ? 2 : 1
    // The slide of a reorder; nothing moves on its own outside arranging.
    Behavior on x {
        enabled: slot.grid.animate && !slot.dragged
        NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
    }
    Behavior on y {
        enabled: slot.grid.animate && !slot.dragged
        NumberAnimation { duration: Tokens.motion.normal; easing.type: Tokens.motion.easing }
    }
    // Arranging, the controls draw back a little; the one in hand lifts.
    scale: dragged ? 1.04 : editing ? 0.97 : 1
    Behavior on scale {
        enabled: slot.grid.animate
        NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
    }

    activeFocusOnTab: editing
    Accessible.ignored: !editing
    Accessible.role: Accessible.ListItem
    Accessible.name: name
    Accessible.focusable: editing
    Accessible.description: !editing || !placed ? ""
        : i18nc("@info:accessibility how to arrange a control", "Position %1 of %2. The arrow keys move it, Space changes its size, Delete removes it.",
                grid.visualIds.indexOf(controlId) + 1, grid.visualIds.length)

    Keys.onPressed: event => {
        if (!editing)
            return;
        event.accepted = true;
        switch (event.key) {
        case Qt.Key_Left: grid.step(controlId, LayoutMirroring.enabled ? 1 : -1); break;
        case Qt.Key_Right: grid.step(controlId, LayoutMirroring.enabled ? -1 : 1); break;
        case Qt.Key_Up: grid.stepRow(controlId, -1); break;
        case Qt.Key_Down: grid.stepRow(controlId, 1); break;
        case Qt.Key_Space:
        case Qt.Key_Return:
        case Qt.Key_Enter: grid.cycleSize(controlId); break;
        case Qt.Key_Delete:
        case Qt.Key_Backspace: grid.removeControl(controlId); break;
        case Qt.Key_Tab: grid.focusBeside(controlId, 1); break;
        case Qt.Key_Backtab: grid.focusBeside(controlId, -1); break;
        default: event.accepted = false;
        }
    }

    // The shadow of the control in hand.
    Rectangle {
        visible: slot.dragged
        anchors.fill: parent
        anchors.topMargin: Tokens.spacing.xs
        anchors.bottomMargin: -Tokens.spacing.xs
        radius: Tokens.radius.tile
        color: Tokens.color.panel
        opacity: 0.85
    }

    // The controls arrive one after another as the panel opens, top first.
    Entrance {
        id: entrance
        trigger: slot.grid.host.openings ?? 0
        order: slot.placed ? 1 + Math.round(slot.targetY / Tokens.size.tileHeight) * 2 + (slot.targetX > 0 ? 1 : 0) : 0
    }

    Loader {
        id: loader
        anchors.fill: parent
        opacity: entrance.opacity
        transform: Translate {
            y: entrance.offset
        }
        active: slot.placed
        sourceComponent: slot.content
        onLoaded: slot.grid.scheduleLayout()
    }

    // Over the control while arranging: its input goes here.
    Loader {
        anchors.fill: parent
        active: slot.editing && slot.placed
        sourceComponent: Item {
            Rectangle {
                anchors.fill: parent
                // The corners of the control under it.
                radius: loader.item?.radius ?? Tokens.radius.tile
                color: "transparent"
                border.width: slot.activeFocus ? 2 : 1
                border.color: slot.activeFocus ? Tokens.color.focusRing : Qt.alpha(Tokens.color.text, 0.22)
            }
            MouseArea {
                id: handle
                property point start
                anchors.fill: parent
                preventStealing: true
                cursorShape: slot.dragged ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                Accessible.ignored: true
                onPressed: mouse => {
                    start = mapToItem(slot.grid, mouse.x, mouse.y);
                    slot.forceActiveFocus(Qt.MouseFocusReason);
                }
                onPositionChanged: mouse => {
                    const at = mapToItem(slot.grid, mouse.x, mouse.y);
                    if (!slot.dragged) {
                        if (!pressed || Math.hypot(at.x - start.x, at.y - start.y) < Qt.styleHints.startDragDistance)
                            return;
                        slot.grid.startDrag(slot.controlId, start);
                    }
                    slot.grid.dragTo(at);
                }
                onReleased: if (slot.dragged) slot.grid.endDrag()
                onCanceled: if (slot.dragged) slot.grid.cancelDrag()
            }

            // Remove.
            Rectangle {
                objectName: "remove-" + slot.controlId
                x: -Tokens.spacing.xs
                y: -Tokens.spacing.xs
                width: Tokens.size.iconSmall + Tokens.spacing.xs
                height: width
                radius: width / 2
                visible: !slot.dragged
                color: removeArea.containsMouse ? Tokens.color.accent : Tokens.color.text
                Accessible.role: Accessible.Button
                Accessible.name: i18nc("@action:button accessible name", "Remove %1", slot.name)
                Accessible.onPressAction: slot.grid.removeControl(slot.controlId)
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.round(parent.width / 2)
                    height: 2
                    radius: 1
                    color: removeArea.containsMouse ? Tokens.color.textOnAccent : Tokens.color.panel
                }
                MouseArea {
                    id: removeArea
                    anchors.fill: parent
                    anchors.margins: -Tokens.spacing.xxs
                    hoverEnabled: true
                    Accessible.ignored: true
                    onClicked: slot.grid.removeControl(slot.controlId)
                }
                QQC2.ToolTip.visible: removeArea.containsMouse
                QQC2.ToolTip.text: Accessible.name
            }

            // Resize: press, or drag outwards to widen and inwards to
            // narrow.
            Rectangle {
                id: grip
                objectName: "resize-" + slot.controlId
                readonly property bool widest: slot.size === (slot.sizes.indexOf("full") >= 0 ? "full" : "wide")
                // A small card has its title at the bottom: the grip takes
                // the corner above it.
                x: parent.width - width + Tokens.spacing.xxs
                y: slot.span === 1 ? -Tokens.spacing.xs : parent.height - height + Tokens.spacing.xxs
                width: Tokens.size.iconSmall + Tokens.spacing.xs
                height: width
                radius: width / 2
                visible: slot.sizes.length > 1 && !slot.dragged
                color: Tokens.color.accent
                Accessible.role: Accessible.Button
                Accessible.name: widest ? i18nc("@action:button accessible name", "Make %1 smaller", slot.name)
                    : i18nc("@action:button accessible name", "Make %1 wider", slot.name)
                Accessible.onPressAction: slot.grid.cycleSize(slot.controlId)
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Math.round(parent.width * 0.6)
                    height: width
                    source: grip.widest ? "go-previous-symbolic" : "go-next-symbolic"
                    isMask: true
                    color: Tokens.color.textOnAccent
                }
                MouseArea {
                    id: gripArea
                    property real startX
                    anchors.fill: parent
                    anchors.margins: -Tokens.spacing.xxs
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.SizeHorCursor
                    Accessible.ignored: true
                    onPressed: mouse => startX = mapToItem(slot.grid, mouse.x, mouse.y).x
                    onReleased: mouse => {
                        const moved = mapToItem(slot.grid, mouse.x, mouse.y).x - startX;
                        if (Math.abs(moved) < Qt.styleHints.startDragDistance)
                            slot.grid.cycleSize(slot.controlId);
                        else
                            slot.grid.resize(slot.controlId, moved > 0 ? 1 : -1);
                    }
                }
                QQC2.ToolTip.visible: gripArea.containsMouse
                QQC2.ToolTip.text: Accessible.name
            }
        }
    }
}
