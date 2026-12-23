// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.@DISTRO_ID@.design

// The levels the battery can stop charging at, and "Off". A level the
// computer does not accept is dimmed and skipped by the arrow keys; nothing
// here is a switch that does nothing (ADR-0484).
FocusScope {
    id: control

    // [{ level: 60, label: "60%" }, ...]; level 100 is "Off".
    property var levels: []
    // The level in use.
    property int current: 100
    // Whether a level is accepted: a function of the level.
    property var accepts: level => true
    property bool busy: false
    property string accessibleName: ""

    signal activated(int level)

    implicitWidth: row.implicitWidth + 4
    implicitHeight: 30
    activeFocusOnTab: enabled
    opacity: enabled ? 1 : 0.5

    Accessible.role: Accessible.Grouping
    Accessible.name: accessibleName

    function step(direction) {
        let index = -1;
        for (let i = 0; i < levels.length; ++i) {
            if (levels[i].level === current)
                index = i;
        }
        for (let i = index + direction; i >= 0 && i < levels.length; i += direction) {
            if (accepts(levels[i].level)) {
                activated(levels[i].level);
                return;
            }
        }
    }
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Tokens.color.control
        border.width: control.activeFocus ? 2 : 0
        border.color: Tokens.color.focusRing
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 0

        Repeater {
            model: control.levels
            delegate: QQC2.AbstractButton {
                id: segment

                required property var modelData
                readonly property bool chosen: modelData.level === control.current
                readonly property bool offered: control.accepts(modelData.level)

                width: Math.max(52, label.implicitWidth + 20)
                height: control.height - 4
                text: modelData.label
                hoverEnabled: offered
                focusPolicy: Qt.NoFocus
                enabled: offered && !control.busy

                Accessible.role: Accessible.RadioButton
                Accessible.name: text
                Accessible.checkable: true
                Accessible.checked: chosen
                Accessible.onPressAction: if (enabled) control.activated(modelData.level)
                onClicked: control.activated(modelData.level)

                background: Rectangle {
                    radius: height / 2
                    color: segment.chosen ? Tokens.color.accent
                        : segment.hovered && segment.offered ? Tokens.color.controlHover : "transparent"
                    Behavior on color {
                        ColorAnimation {
                            duration: Tokens.motion.fast
                        }
                    }
                }
                contentItem: Text {
                    id: label
                    text: segment.text
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: segment.chosen ? Tokens.color.textOnAccent : Tokens.color.text
                    opacity: segment.offered ? 1 : 0.4
                    font.family: Tokens.font.family
                    font.pixelSize: Tokens.font.body
                    font.weight: segment.chosen ? Tokens.font.medium : Tokens.font.regular
                }
            }
        }
    }
}
