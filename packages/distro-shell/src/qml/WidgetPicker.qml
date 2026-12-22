/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The widgets that can be added to the desktop, opened by "Add Widget…" in
// the desktop's menu: a small panel of the shell with one row for each.
ShellPopup {
    id: picker

    // The widgets: { kind, name, iconName }.
    property var choices: []
    signal chosen(string kind)

    // The pointer's place on the screen.
    property point pointer: Qt.point(0, 0)

    function openAtPoint(screen, x, y) {
        if (opened)
            close();
        targetScreen = screen;
        pointer = Qt.point(x, y);
        triggerX = x;
        triggerY = y;
        triggerWidth = 0;
        flick.contentY = 0;
        open();
    }

    // Up and Down go round the rows.
    function focusRow(index) {
        const count = repeater.count;
        if (count === 0)
            return;
        const row = repeater.itemAt((index + count) % count);
        if (!row)
            return;
        row.forceActiveFocus(Qt.TabFocusReason);
        // The row in view, on a screen too small for all of them.
        if (row.y < flick.contentY)
            flick.contentY = row.y;
        else if (row.y + row.height > flick.contentY + flick.height)
            flick.contentY = row.y + row.height - flick.height;
    }
    function focusedIndex() {
        for (let i = 0; i < repeater.count; ++i) {
            const row = repeater.itemAt(i);
            if (row && row.activeFocus)
                return i;
        }
        return -1;
    }

    title: i18nc("@title the list of widgets to add", "Add Widget")
    panelRadius: Tokens.radius.menu
    panelWidth: Math.min(Math.max(sized(Tokens.size.statusMenuWidth), Tokens.spacing.huge * 6), maxPanelWidth)
    panelHeight: Math.min(heading.implicitHeight + heading.Layout.topMargin + heading.Layout.bottomMargin
        + rows.implicitHeight + Tokens.spacing.s * 2, maxPanelHeight)
    panelX: Math.max(Tokens.size.panelGap, Math.min(pointer.x, screenWidth - panelWidth - Tokens.size.panelGap))
    panelY: Math.max(Tokens.size.panelGap, Math.min(pointer.y, screenHeight - panelHeight - Tokens.size.panelGap))

    onOpenedChanged: if (opened) Qt.callLater(() => picker.focusRow(0))

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        spacing: 0

        MenuSectionLabel {
            id: heading
            text: picker.title
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }

        Flickable {
            id: flick

            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: rows.implicitHeight
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            GridLayout {
                id: rows

                width: flick.width
                columns: 2
                rowSpacing: Tokens.spacing.s
                columnSpacing: Tokens.spacing.s

                Accessible.role: Accessible.PopupMenu
                Accessible.name: picker.title

                Keys.onUpPressed: picker.focusRow(picker.focusedIndex() - 2)
                Keys.onDownPressed: picker.focusRow(picker.focusedIndex() + 2)
                Keys.onLeftPressed: picker.focusRow(picker.focusedIndex() - 1)
                Keys.onRightPressed: picker.focusRow(picker.focusedIndex() + 1)
                Keys.onTabPressed: picker.focusRow(picker.focusedIndex() + 1)
                Keys.onBacktabPressed: picker.focusRow(picker.focusedIndex() - 1)

                Repeater {
                    id: repeater
                    model: picker.choices

                    delegate: QQC2.AbstractButton {
                        id: tile

                        required property var modelData
                        required property int index

                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: Tokens.spacing.huge * 2 - Tokens.spacing.m
                        focusPolicy: Qt.StrongFocus
                        text: modelData.name
                        Accessible.name: text
                        Keys.onReturnPressed: clicked()
                        onClicked: {
                            const kind = modelData.kind;
                            picker.close();
                            picker.chosen(kind);
                        }

                        Entrance {
                            id: entrance
                            trigger: picker.openings
                            order: 1 + Math.floor(tile.index / 2)
                        }
                        Give {
                            id: give
                            pressed: tile.down
                        }
                        opacity: entrance.opacity
                        transform: Translate {
                            y: entrance.offset
                        }
                        background: Rectangle {
                            scale: give.value
                            radius: Tokens.radius.tile
                            color: tile.down ? Tokens.color.controlPressed : tile.hovered || tile.visualFocus ? Tokens.color.controlHover : Tokens.color.control
                            border.width: tile.visualFocus ? 2 : 0
                            border.color: Tokens.color.focusRing
                        }
                        contentItem: Item {
                            scale: give.value
                            Column {
                                anchors.centerIn: parent
                                width: parent.width
                                spacing: Tokens.spacing.xs
                                Kirigami.Icon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Tokens.size.iconMedium - Tokens.spacing.s
                                    height: width
                                    source: tile.modelData.iconName
                                    isMask: true
                                    color: Tokens.color.accent
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    text: tile.text
                                    textFormat: Text.PlainText
                                    color: Tokens.color.text
                                    font.family: Tokens.font.family
                                    font.pixelSize: Tokens.font.caption
                                    font.weight: Tokens.font.medium
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
