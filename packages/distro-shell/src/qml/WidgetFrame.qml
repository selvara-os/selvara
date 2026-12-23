/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

// The card of a desktop widget: Selvara Glass over the wallpaper, the same
// glass as the bar. With Reduce transparency the glass is opaque
// (Tokens.glass). The
// content goes inside; the card shows a remove button and a corner to
// resize it while the pointer or the keyboard is on it.
FocusScope {
    id: frame

    // The wallpaper's picture, which shows through the glass.
    property Item backdrop: null
    property string title: ""
    // Whether the pointer is over the card (set by the layer's hover handler).
    readonly property bool hot: !!(hover.hovered || activeFocus || removeButton.activeFocus || resizing)
    default property alias content: holder.data
    // Where the card can be dragged from besides its whole surface: the
    // notes widget lets only the top band drag, so text can be selected.
    property bool dragFromBand: false
    readonly property alias dragging: dragHandler.active
    // The corner is held.
    readonly property alias resizing: cornerArea.pressed
    // Whether the card may take a size (set by the layer): said while the
    // corner is held, before it is let go.
    property var roomFor: (columns, rows) => true

    // The size in grid cells, and what the kind allows (set by the layer).
    // Not "columns" and "rows": the layer's delegate has the model's roles
    // of those names, which this file would not see.
    property int cellsWide: 6
    property int cellsHigh: 5
    property int minColumns: 3
    property int minRows: 2
    property int maxColumns: 12
    property int maxRows: 12
    readonly property real bandHeight: 28
    readonly property real cornerSize: 16

    // The size in cells, said while it changes by pointer or by keys.
    property bool sizeSaid: false
    onCellsWideChanged: if (activeFocus) sayTimer.restart()
    onCellsHighChanged: if (activeFocus) sayTimer.restart()
    Timer {
        id: sayTimer
        interval: 1200
        onRunningChanged: frame.sizeSaid = running
    }

    signal removeRequested()
    signal moveByKeys(int columns, int rows)
    signal resizeRequested(int columns, int rows)
    signal dragStateChanged(bool active)

    activeFocusOnTab: true
    // The card's accessible properties are set once it is on the layer, not
    // in the declaration: Qt announces an item to the screen reader when its
    // Accessible properties are first set, and a Repeater sets the card's
    // parent only after the declared ones, so the announcement went to the
    // window and AT-SPI never showed the cards under "Desktop widgets".
    Component.onCompleted: {
        Accessible.role = Accessible.Pane;
        Accessible.name = Qt.binding(() => frame.title);
        Accessible.description = i18nc("@info:whatsthis accessible description", "Arrow keys move this widget, Shift and an arrow key resize it, Delete removes it.");
    }

    Keys.onPressed: event => {
        const step = { [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] }[event.key];
        if (step) {
            if (event.modifiers & Qt.ShiftModifier) {
                frame.resizeRequested(frame.cellsWide + step[0], frame.cellsHigh + step[1]);
            } else {
                frame.moveByKeys(step[0], step[1]);
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
            frame.removeRequested();
            event.accepted = true;
        }
    }

    // The soft shadow, so the card lifts off a busy picture.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -1
        radius: Tokens.radius.panel + 1
        color: "transparent"
        border.width: 1
        border.color: Tokens.color.shadow
    }

    Glass {
        id: glass
        anchors.fill: parent
        radius: Tokens.radius.panel
        backdrop: frame.backdrop
    }
    // No veil over the glass: the card has the same fill and blur as the
    // bar (Nightly 4, item 55).

    Rectangle {
        anchors.fill: parent
        radius: Tokens.radius.panel
        color: "transparent"
        border.width: frame.activeFocus ? 2 : 0
        border.color: Tokens.color.accent
    }

    HoverHandler {
        id: hover
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: frame.forceActiveFocus()
    }
    Item {
        id: holder
        anchors.fill: parent
    }

    DragHandler {
        id: dragHandler
        target: frame
        enabled: !frame.dragFromBand
        cursorShape: active ? Qt.ClosedHandCursor : Qt.ArrowCursor
        onActiveChanged: frame.dragStateChanged(active)
    }
    // The notes widget: only its top band drags.
    Item {
        id: band
        visible: frame.dragFromBand
        width: parent.width
        height: frame.bandHeight
        DragHandler {
            id: bandHandler
            target: frame
            enabled: frame.dragFromBand
            cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onActiveChanged: frame.dragStateChanged(active)
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Tokens.spacing.xs
            visible: frame.width >= 190
            width: 32
            height: 4
            radius: 2
            color: Tokens.color.textSecondary
            opacity: frame.hot ? 0.6 : 0.25
        }
    }

    QQC2.ToolButton {
        id: removeButton
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.spacing.xs
        width: 24
        height: 24
        icon.name: "window-close-symbolic"
        icon.width: 12
        icon.height: 12
        opacity: frame.hot && !dragHandler.active ? 1 : 0
        visible: opacity > 0
        focusPolicy: Qt.StrongFocus
        Behavior on opacity {
            NumberAnimation { duration: Tokens.motion.fast }
        }
        Accessible.name: i18nc("@action:button accessible name, %1 is a widget's name", "Remove %1", frame.title)
        onClicked: frame.removeRequested()
    }

    Rectangle {
        anchors.centerIn: parent
        z: 4
        visible: frame.resizing || frame.sizeSaid
        width: sizeLabel.implicitWidth + Tokens.spacing.l * 2
        height: sizeLabel.implicitHeight + Tokens.spacing.s * 2
        radius: height / 2
        readonly property bool refused: frame.resizing && !frame.roomFor(corner.toColumns, corner.toRows)
        color: refused ? Tokens.color.destructive : Tokens.color.accent
        Text {
            id: sizeLabel
            anchors.centerIn: parent
            text: sizeLabel.parent.refused
                ? i18nc("@info the size a desktop widget cannot take, %1 columns, %2 rows", "%1 × %2: no room", corner.toColumns, corner.toRows)
                : frame.resizing ? corner.toColumns + " × " + corner.toRows
                : frame.cellsWide + " × " + frame.cellsHigh
            textFormat: Text.PlainText
            color: Tokens.color.textOnAccent
            font.family: Tokens.font.data
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.label
        }
    }

    // The corner that resizes the card, on the grid of the desktop. It
    // grows the card while the pointer moves and keeps the size when it is
    // let go; a size the kind does not allow is pulled back.
    Item {
        id: corner
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: frame.cornerSize + Tokens.spacing.m
        height: frame.cornerSize + Tokens.spacing.m
        // Only where there is a size to change.
        visible: frame.minColumns < frame.maxColumns || frame.minRows < frame.maxRows
        // Over the card's content.
        z: 3

        property point startPoint
        property int startColumns: 0
        property int startRows: 0
        // The size under the pointer while the corner is held.
        property int toColumns: 0
        property int toRows: 0
        readonly property real cell: frame.parent && frame.parent.cell ? frame.parent.cell : 40
        readonly property real gap: frame.parent && frame.parent.gap ? frame.parent.gap : 0

        function follow(point) {
            toColumns = Math.max(frame.minColumns, Math.min(frame.maxColumns, startColumns + Math.round((point.x - startPoint.x) / cell)));
            toRows = Math.max(frame.minRows, Math.min(frame.maxRows, startRows + Math.round((point.y - startPoint.y) / cell)));
            // The card follows the pointer at once; the size is saved when
            // it is let go.
            frame.width = toColumns * cell - gap;
            frame.height = toRows * cell - gap;
        }
        // Let go: the layer decides whether that size fits.
        function finish(keep) {
            frame.width = Qt.binding(() => Math.max(frame.minColumns, frame.cellsWide) * corner.cell - corner.gap);
            frame.height = Qt.binding(() => Math.max(frame.minRows, frame.cellsHigh) * corner.cell - corner.gap);
            if (keep)
                frame.resizeRequested(toColumns, toRows);
        }

        // A grip that follows the card's corner: quiet while the pointer is
        // on the card, in the accent under the pointer.
        Item {
            id: grip
            readonly property bool lit: cornerArea.containsMouse || frame.resizing
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Tokens.spacing.xs
            width: Tokens.radius.panel
            height: width
            clip: true
            opacity: lit ? 1 : hover.hovered || frame.activeFocus ? 0.55 : 0
            Behavior on opacity {
                NumberAnimation { duration: Tokens.motion.fast }
            }
            Rectangle {
                x: -width / 2
                y: -height / 2
                width: parent.width * 2 - 1
                height: width
                radius: width / 2
                color: "transparent"
                border.width: grip.lit ? 3 : 2
                border.color: grip.lit ? Tokens.color.accent : Tokens.color.textSecondary
            }
        }
        // A MouseArea, not a handler: it takes the press itself, so the
        // card's own move and tap never see a press on the corner. With two
        // drag handlers the card's took the pointer and the card moved.
        MouseArea {
            id: cornerArea
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeFDiagCursor
            onPressed: mouse => {
                frame.forceActiveFocus();
                corner.startPoint = mapToItem(null, mouse.x, mouse.y);
                corner.startColumns = corner.toColumns = frame.cellsWide;
                corner.startRows = corner.toRows = frame.cellsHigh;
            }
            onPositionChanged: mouse => {
                if (pressed)
                    corner.follow(mapToItem(null, mouse.x, mouse.y));
            }
            onReleased: corner.finish(true)
            onCanceled: corner.finish(false)
        }
    }
}
