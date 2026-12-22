/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// One icon of the desktop (DesktopIcons.qml): its picture and its name, with
// the selection in the accent colour as in Files, the field it is renamed in,
// and the pointer on it. What a click, a drag or a key does is the desktop's.
Item {
    id: icon

    required property Item view
    required property string entryId
    required property string name
    required property string fileName
    required property string iconName
    required property string kind
    required property int column
    required property int cellRow

    readonly property bool isSelected: view.selected[entryId] === true
    readonly property bool isCurrent: view.currentId === entryId
    readonly property bool isDragged: DesktopFiles.draggedIds.indexOf(entryId) >= 0
    // Files are held over this icon and it takes them.
    readonly property bool holdingFiles: view.dropId === entryId
    readonly property bool renaming: view.renamingId === entryId
    // The part of the cell that is the icon: what the pointer and the
    // rubber band touch.
    readonly property real contentHeight: label.y + Math.max(label.paintedHeight, 0) + Tokens.spacing.xs

    function touches(area) {
        return x + Tokens.spacing.s < area.x + area.width && x + width - Tokens.spacing.s > area.x
            && y < area.y + area.height && y + contentHeight > area.y;
    }
    function covers(px, py) {
        return px >= x + Tokens.spacing.s && px < x + width - Tokens.spacing.s && py >= y && py < y + contentHeight;
    }

    width: view.cellWidth
    height: view.cellHeight
    x: view.cellX(column)
    y: view.cellY(cellRow)
    z: renaming ? 3 : holdingFiles ? 2 : 1
    opacity: isDragged ? 0.4 : 1

    Accessible.role: Accessible.ListItem
    Accessible.name: name
    Accessible.selectable: true
    Accessible.selected: isSelected
    Accessible.focusable: true
    Accessible.focused: isCurrent && view.activeFocus
    Accessible.onPressAction: view.openIds([entryId])

    Behavior on x {
        enabled: Tokens.motion.enabled
        NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
    }
    Behavior on y {
        enabled: Tokens.motion.enabled
        NumberAnimation { duration: Tokens.motion.fast; easing.type: Tokens.motion.easing }
    }

    Rectangle {
        id: picture
        anchors.horizontalCenter: parent.horizontalCenter
        y: Tokens.spacing.xs
        width: icon.view.pictureSize
        height: icon.view.pictureSize
        radius: Tokens.radius.m
        color: icon.isSelected || icon.holdingFiles ? Qt.alpha(Tokens.dark ? ImageTokens.text : ImageTokens.textOnLight, 0.14) : "transparent"

        Kirigami.Icon {
            anchors.centerIn: parent
            width: icon.view.iconPixels
            height: icon.view.iconPixels
            source: icon.iconName
        }
    }

    // Where the keyboard is, once it has been used to go there.
    Rectangle {
        anchors.fill: picture
        radius: Tokens.radius.m
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: icon.isCurrent && icon.view.activeFocus && icon.view.keyboardUsed && !icon.renaming
    }

    // Held over: a ring, a little bigger, and what letting go does.
    Rectangle {
        anchors.fill: picture
        anchors.margins: -Tokens.spacing.xxs
        radius: Tokens.radius.l
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.accent
        visible: icon.holdingFiles
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        // Inside the screen for an icon of the first row.
        y: picture.y - height - Tokens.spacing.xs
        width: heldText.paintedWidth + Tokens.spacing.m * 2
        height: heldText.paintedHeight + Tokens.spacing.xs * 2
        radius: height / 2
        color: Tokens.color.accent
        visible: icon.holdingFiles

        Text {
            id: heldText
            anchors.centerIn: parent
            text: icon.holdingFiles ? icon.view.dropText : ""
            textFormat: Text.PlainText
            color: Tokens.color.textOnAccent
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
        }
    }

    Rectangle {
        anchors.horizontalCenter: label.horizontalCenter
        y: label.y - Tokens.spacing.xxs
        width: label.paintedWidth + Tokens.spacing.s * 2
        height: label.paintedHeight + Tokens.spacing.xxs * 2
        radius: Tokens.radius.s
        visible: icon.isSelected && !icon.renaming
        color: Tokens.color.accent
    }

    // White on every wallpaper and in both themes, with a dark halo around
    // each letter and a soft shadow under it: readable on light pictures too.
    Text {
        anchors.fill: label
        anchors.topMargin: 1
        anchors.bottomMargin: -1
        visible: !icon.isSelected
        opacity: label.opacity
        horizontalAlignment: label.horizontalAlignment
        text: label.text
        textFormat: label.textFormat
        wrapMode: label.wrapMode
        maximumLineCount: label.maximumLineCount
        elide: label.elide
        color: ImageTokens.scrimStrong
        style: Text.Outline
        styleColor: ImageTokens.textShadow
        font: label.font
        Accessible.ignored: true
    }

    Text {
        id: label
        anchors.top: picture.bottom
        anchors.topMargin: Tokens.spacing.xxs
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - Tokens.spacing.s
        horizontalAlignment: Text.AlignHCenter
        text: icon.name
        textFormat: Text.PlainText
        opacity: icon.renaming ? 0 : 1
        // Never wider than the cell, so the right-hand column keeps every
        // name on screen: names wrap between words and, a word too long for
        // the cell (a file name), anywhere; past two lines they end in an
        // ellipsis.
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        maximumLineCount: 2
        elide: Text.ElideRight
        color: icon.isSelected ? Tokens.color.textOnAccent : ImageTokens.text
        style: icon.isSelected ? Text.Normal : Text.Outline
        styleColor: ImageTokens.scrim
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.footnote
    }

    MouseArea {
        id: pointer

        property point start
        property bool dragStarted: false
        // What letting go without a drag still has to do to the selection.
        property string pending: ""

        x: Tokens.spacing.s
        width: parent.width - Tokens.spacing.s * 2
        height: icon.contentHeight
        enabled: !icon.renaming
        acceptedButtons: Qt.LeftButton
        preventStealing: true

        onPressed: mouse => {
            start = Qt.point(mouse.x, mouse.y);
            dragStarted = false;
            pending = icon.view.press(icon.entryId, mouse.modifiers);
        }
        // A drag takes the icons out of their cells as a real drag, so that
        // they can be let go anywhere: on other cells, on a desktop folder,
        // the Trash or an application, on the dock, or in a Files window,
        // which copies with Ctrl and moves with Shift.
        onPositionChanged: mouse => {
            if (!pressed || dragStarted
                    || (Math.abs(mouse.x - start.x) < Qt.styleHints.startDragDistance
                        && Math.abs(mouse.y - start.y) < Qt.styleHints.startDragDistance)) {
                return;
            }
            dragStarted = true;
            icon.view.dragFrom(icon, picture, Qt.point(start.x + x, start.y + y));
        }
        onReleased: {
            if (!dragStarted) {
                icon.view.release(icon.entryId, pending);
            }
            pending = "";
        }
        onDoubleClicked: mouse => {
            if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier | Qt.MetaModifier))) {
                icon.view.openIds([icon.entryId]);
            }
        }
    }

    // The drag took the pointer: start afresh for the next press.
    Connections {
        target: DesktopFiles
        enabled: pointer.dragStarted
        function onDragFinished() {
            pointer.dragStarted = false;
            pointer.enabled = false;
            pointer.enabled = Qt.binding(() => !icon.renaming);
        }
    }

    // The name being edited, where the name was.
    Loader {
        active: icon.renaming
        y: label.y - Tokens.spacing.xxs
        width: icon.width

        sourceComponent: Rectangle {
            implicitHeight: edit.contentHeight + Tokens.spacing.xxs * 2
            radius: Tokens.radius.s
            color: Tokens.color.surface1
            border.width: 2
            border.color: Tokens.color.focusRing

            TextEdit {
                id: edit

                property bool done: false
                property bool hadFocus: false

                // byKeys: the keyboard stays with the desktop afterwards.
                function commit(byKeys) {
                    if (!done) {
                        done = true;
                        icon.view.finishRename(icon.entryId, text, true, byKeys);
                    }
                }
                function cancel() {
                    if (!done) {
                        done = true;
                        icon.view.finishRename(icon.entryId, text, false, true);
                    }
                }

                anchors.fill: parent
                anchors.margins: Tokens.spacing.xxs
                horizontalAlignment: TextEdit.AlignHCenter
                wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                textFormat: TextEdit.PlainText
                selectByMouse: true
                color: Tokens.color.text
                selectionColor: Tokens.color.accent
                selectedTextColor: Tokens.color.textOnAccent
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.footnote

                Accessible.role: Accessible.EditableText
                Accessible.name: i18nc("@info accessible name of the field an icon of the desktop is renamed in", "New name")

                Keys.onReturnPressed: event => {
                    event.accepted = true;
                    commit(true);
                }
                Keys.onEnterPressed: event => {
                    event.accepted = true;
                    commit(true);
                }
                Keys.onEscapePressed: event => {
                    event.accepted = true;
                    cancel();
                }
                Keys.onTabPressed: event => {
                    event.accepted = true;
                    commit(true);
                }
                // Leaving the field keeps the new name, as in Files.
                onActiveFocusChanged: {
                    if (activeFocus) {
                        hadFocus = true;
                    } else if (hadFocus) {
                        commit(false);
                    }
                }

                Component.onCompleted: {
                    text = icon.fileName;
                    icon.view.editor = edit;
                    forceActiveFocus();
                    // The name without its extension, ready to be replaced.
                    select(0, icon.view.renameLength(icon.entryId));
                }
                Component.onDestruction: done = true
            }
        }
    }
}
