/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

import "TrayKeys.js" as TrayKeys

// The grid of the background applications (docs/design/taskbar-widgets.md):
// the icons that are not kept on the bar. "Choose" turns a click into
// keeping an icon on the bar or putting it back; dragging between the grid
// and the bar does the same.
ShellPopup {
    id: popup

    property bool choosing: false
    property Item source: null
    property int shownCount: 0
    readonly property int columns: 4
    readonly property int cell: Tokens.size.taskbarButton

    function openFor(item) {
        if (opened) {
            close();
            return;
        }
        source = item;
        choosing = false;
        moveTo(item);
        setTrigger(item);
        open();
    }

    onOpenedChanged: if (!opened)
        draggingOut = false

    Connections {
        target: Tray
        function onCountChanged() {
            if (Tray.count === 0)
                popup.close();
        }
    }

    title: i18nc("@title:window accessible name", "Background Applications")
    panelRadius: Tokens.radius.panel
    besideBar: true
    easesHeight: true
    panelWidth: Math.min(Math.max(columns * (cell + Tokens.spacing.xs) + Tokens.spacing.m * 2, sized(Tokens.size.statusMenuWidth * 0.7)), maxPanelWidth)
    panelHeight: Math.min(column.implicitHeight + Tokens.spacing.m * 2, besideHeight)
    panelX: besideX(panelWidth)
    panelY: besideY(panelHeight)

    // An icon dragged from the bar and let go here leaves the bar.
    DropArea {
        anchors.fill: parent
        keys: ["application/x-@DISTRO_ID@-tray"]
        onDropped: drop => {
            TaskbarWidgets.setTrayPinned(drop.getDataAsString("application/x-@DISTRO_ID@-tray"), false);
            drop.accept(Qt.MoveAction);
        }
    }

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.spacing.m
        spacing: Tokens.spacing.s

        Grid {
            id: grid
            Layout.alignment: Qt.AlignHCenter
            columns: popup.columns
            rows: -1
            spacing: Tokens.spacing.xs
            visible: popup.choosing || popup.shownCount > 0
            Repeater {
                id: icons
                model: Tray
                onItemAdded: Qt.callLater(grid.count)
                onItemRemoved: Qt.callLater(grid.count)
                delegate: TrayButton {
                    visible: popup.choosing || !pinned
                    width: popup.cell
                    height: popup.cell
                    itemPadding: 0
                    iconSize: Tokens.size.iconSmall
                    backgroundInset: 0
                    backgroundRadius: Tokens.radius.m
                    checked: popup.choosing && pinned
                    anchorItem: popup.source ?? this
                    accessibleName: popup.choosing ? (pinned ? i18nc("@action:button %1 an application", "%1, kept on the taskbar", toolTip)
                            : i18nc("@action:button %1 an application", "Keep %1 on the taskbar", toolTip)) : toolTip
                    choosing: popup.choosing
                    onPinnedChanged: Qt.callLater(grid.count)
                    onUsed: popup.close()
                    onDragging: active => popup.draggingOut = active
                }
            }
            function count() {
                let shown = 0;
                for (let i = 0; i < icons.count; ++i) {
                    if (icons.itemAt(i) && !icons.itemAt(i).pinned)
                        ++shown;
                }
                popup.shownCount = shown;
            }
        }
        Text {
            Layout.fillWidth: true
            visible: !grid.visible
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: i18nc("@info", "All of them are on the taskbar.")
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
        }
        Text {
            Layout.fillWidth: true
            visible: popup.choosing
            wrapMode: Text.Wrap
            text: i18nc("@info", "Choose the ones to keep on the taskbar, or drag them there.")
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
        }
        MenuRow {
            Layout.fillWidth: true
            text: popup.choosing ? i18nc("@action:button", "Done") : i18nc("@action:button choose which applications stay on the taskbar", "Choose Icons")
            onClicked: popup.choosing = !popup.choosing
        }
    }
}
