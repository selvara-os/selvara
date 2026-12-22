/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.@DISTRO_ID@.design

// Sleep, Restart and Shut Down at the bottom right of the login and lock
// screens, each a round button with its name below, as on macOS. Before
// them, "Restart into Windows" for each other system of the computer
// (ADR-0481), when the screen gives them.
Row {
    id: buttons

    property string sleepText
    property string restartText
    property string powerOffText
    property bool canSleep: true
    property bool canRestart: true
    property bool canPowerOff: true
    // [{ id, name, text }]: one button each; none by default.
    property var otherSystems: []

    signal sleepRequested()
    signal restartRequested()
    signal powerOffRequested()
    signal otherSystemRequested(string systemId, string name, Item button)

    spacing: 24

    Repeater {
        model: buttons.canRestart ? buttons.otherSystems : []
        delegate: Column {
            id: other
            required property var modelData
            spacing: 8
            CircleButton {
                id: otherButton
                anchors.horizontalCenter: parent.horizontalCenter
                iconName: "restart-other"
                text: other.modelData.text
                showToolTip: false
                onClicked: buttons.otherSystemRequested(other.modelData.id, other.modelData.name, otherButton)
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: other.modelData.text
                color: ImageTokens.textSecondary
                font.family: ImageTokens.font.family
                font.pixelSize: ImageTokens.font.caption
                font.weight: ImageTokens.font.medium
            }
        }
    }

    Repeater {
        model: [
            { icon: "sleep", text: buttons.sleepText, shown: buttons.canSleep, run: () => buttons.sleepRequested() },
            { icon: "restart", text: buttons.restartText, shown: buttons.canRestart, run: () => buttons.restartRequested() },
            { icon: "power", text: buttons.powerOffText, shown: buttons.canPowerOff, run: () => buttons.powerOffRequested() }
        ]
        delegate: Column {
            required property var modelData
            visible: modelData.shown
            spacing: 8
            CircleButton {
                anchors.horizontalCenter: parent.horizontalCenter
                iconName: modelData.icon
                text: modelData.text
                showToolTip: false
                onClicked: modelData.run()
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.text
                color: ImageTokens.textSecondary
                font.family: ImageTokens.font.family
                font.pixelSize: ImageTokens.font.caption
                font.weight: ImageTokens.font.medium
            }
        }
    }
}
