/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The power menu of the App menu (Nightly 4): Sleep, Restart, Shut Down,
// restarting into another system of the computer, Lock Screen and Log Out,
// by the power button.
ShellPopup {
    id: menu

    // Restart, Shut Down and Log Out ask first (Shell.qml's session dialog).
    signal confirmRequested(string kind)
    // "Restart into Windows…" (ADR-0481): the system's id and name.
    signal otherSystemRequested(string systemId, string name)

    // The button that opened it, in screen pixels: the menu stands above it
    // (below it when there is no room above), centred on it.
    property real anchorX: screenWidth - panelWidth / 2
    property real anchorY: screenHeight / 2
    property real anchorHalfHeight: 0

    function run(action) {
        close();
        action();
    }
    // Opened from a button of a panel that stays open under it (the Start
    // menu): the panel is not closed first. Closing this menu (an item, a
    // click outside, Escape) is up to Shell.qml, which closes the panel too.
    function openFrom(source) {
        moveTo(source);
        setTrigger(source);
        anchorX = isNaN(triggerX) ? anchorX : triggerX;
        anchorY = isNaN(triggerY) ? anchorY : triggerY;
        anchorHalfHeight = source.height / 2;
        open();
    }

    onOpenedChanged: if (opened) Qt.callLater(() => sleepRow.forceActiveFocus())

    panelWidth: Math.min(sized(Tokens.size.statusMenuWidth), maxPanelWidth)
    panelRadius: Tokens.radius.menu
    panelHeight: column.implicitHeight + Tokens.spacing.s * 2
    panelX: Math.max(Tokens.size.panelGap, Math.min(anchorX - panelWidth / 2, screenWidth - panelWidth - Tokens.size.panelGap))
    readonly property real aboveY: anchorY - anchorHalfHeight - Tokens.size.panelGap - panelHeight
    panelY: aboveY >= Tokens.size.panelGap ? aboveY : Math.min(anchorY + anchorHalfHeight + Tokens.size.panelGap, screenHeight - panelHeight - Tokens.size.panelGap)
    title: i18nc("@title:window", "Power")

    ColumnLayout {
        id: column

        anchors.fill: parent
        anchors.margins: Tokens.spacing.s
        spacing: 0

        Accessible.role: Accessible.PopupMenu
        Accessible.name: menu.title

        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus()
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus()

        MenuRow {
            arrival: menu.openings
            order: 1
            id: sleepRow
            Layout.fillWidth: true
            text: i18nc("@action:inmenu", "Sleep")
            onClicked: menu.run(() => SessionControl.sleep())
        }
        MenuRow {
            arrival: menu.openings
            order: 2
            Layout.fillWidth: true
            text: i18nc("@action:inmenu", "Restart…")
            onClicked: menu.run(() => menu.confirmRequested("restart"))
        }
        // One row per other system of the computer; none without one.
        Repeater {
            model: OtherSystems.systems
            delegate: MenuRow {
                required property var modelData
                arrival: menu.openings
                order: 2
                Layout.fillWidth: true
                text: i18nc("@action:inmenu %1 is another operating system, e.g. Windows", "Restart into %1…", modelData.name)
                onClicked: menu.run(() => menu.otherSystemRequested(modelData.id, modelData.name))
            }
        }
        MenuRow {
            arrival: menu.openings
            order: 3
            Layout.fillWidth: true
            text: i18nc("@action:inmenu", "Shut Down…")
            onClicked: menu.run(() => menu.confirmRequested("shutdown"))
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.xs
            Layout.bottomMargin: Tokens.spacing.xs
            Layout.leftMargin: Tokens.spacing.s
            Layout.rightMargin: Tokens.spacing.s
            implicitHeight: 1
            color: Tokens.color.separator
        }
        MenuRow {
            arrival: menu.openings
            order: 4
            Layout.fillWidth: true
            text: i18nc("@action:inmenu", "Lock Screen")
            onClicked: menu.run(() => SessionControl.lockScreen())
        }
        MenuRow {
            arrival: menu.openings
            order: 5
            Layout.fillWidth: true
            text: i18nc("@action:inmenu", "Log Out…")
            onClicked: menu.run(() => menu.confirmRequested("logout"))
        }
    }
}
