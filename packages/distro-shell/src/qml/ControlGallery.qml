/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

import ShellPrivate

// The controls that are not shown, to add while arranging the control center.
Column {
    id: gallery

    required property var host
    readonly property var controls: Settings.controlCenterHidden.filter(control => host.controlShown(control.id, true))

    signal added(string id)
    signal tabbedOut(int direction)

    function focusEnd(direction) {
        const chip = chips.itemAt(direction > 0 ? 0 : chips.count - 1);
        if (chip)
            chip.forceActiveFocus(Qt.TabFocusReason);
        else
            tabbedOut(direction);
    }

    spacing: Tokens.spacing.xs

    Text {
        width: parent.width
        topPadding: Tokens.spacing.xs
        text: gallery.controls.length > 0 ? i18nc("@title:group", "Add Controls") : i18nc("@info", "All controls are shown.")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.caption
        font.weight: Tokens.font.medium
    }

    Flow {
        width: parent.width
        spacing: Tokens.spacing.xs
        visible: gallery.controls.length > 0

        Repeater {
            id: chips
            model: gallery.controls
            delegate: Rectangle {
                id: chip
                required property var modelData
                required property int index
                readonly property string name: gallery.host.controlName(modelData.id)

                objectName: "add-" + modelData.id
                width: content.implicitWidth + Tokens.spacing.m * 2
                height: Math.round(Tokens.size.tileHeight * 0.7)
                radius: Tokens.radius.control
                color: area.containsMouse ? Tokens.color.controlHover : Tokens.color.control
                activeFocusOnTab: true
                border.width: activeFocus ? 2 : 0
                border.color: Tokens.color.focusRing
                Accessible.role: Accessible.Button
                Accessible.name: i18nc("@action:button accessible name", "Add %1", name)
                Accessible.onPressAction: add()

                function add() {
                    gallery.added(modelData.id);
                }
                Keys.onReturnPressed: add()
                Keys.onSpacePressed: add()
                Keys.onTabPressed: {
                    const next = chips.itemAt(index + 1);
                    if (next)
                        next.forceActiveFocus(Qt.TabFocusReason);
                    else
                        gallery.tabbedOut(1);
                }
                Keys.onBacktabPressed: {
                    const previous = chips.itemAt(index - 1);
                    if (previous)
                        previous.forceActiveFocus(Qt.BacktabFocusReason);
                    else
                        gallery.tabbedOut(-1);
                }

                Row {
                    id: content
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.xs
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.size.iconSmall
                        height: width
                        radius: width / 2
                        color: Tokens.color.accent
                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.round(parent.width / 2)
                            height: 2
                            color: Tokens.color.textOnAccent
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 2
                            height: Math.round(parent.height / 2)
                            color: Tokens.color.textOnAccent
                        }
                    }
                    Kirigami.Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Tokens.size.iconSmall
                        height: width
                        source: gallery.host.controlIcon(chip.modelData.id)
                        isMask: true
                        color: Tokens.color.text
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.name
                        textFormat: Text.PlainText
                        color: Tokens.color.text
                        font.family: Tokens.font.family
                        font.pixelSize: Tokens.font.caption
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    Accessible.ignored: true
                    onClicked: chip.add()
                }
            }
        }
    }
}
