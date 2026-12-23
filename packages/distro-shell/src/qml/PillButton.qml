/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// A round button of a live activity: in the pill and on the popover's
// cards. It gives way under the pointer, sinks when pressed, and takes the
// keyboard. Its tap does not reach what it stands on.
Item {
    id: button

    property string iconName
    property string label
    // Filled with the colour given, for the main action.
    property bool filled: false
    property color tint: Tokens.color.accent
    property color symbolColor: Tokens.color.text
    property real iconSize: Math.round(width * 0.55)
    // The focus ring, where the keyboard is what moves it.
    property bool showFocus: true
    signal activated()

    implicitWidth: Tokens.size.taskbarStatusHeight - Tokens.size.taskbarSpaceXs * 2
    implicitHeight: implicitWidth
    activeFocusOnTab: visible
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    scale: !Tokens.motion.enabled || Motion.reduced ? 1 : tap.pressed ? 0.88 : hover.hovered ? 1.08 : 1
    Behavior on scale {
        enabled: Tokens.motion.enabled
        NumberAnimation {
            duration: Tokens.motion.fast
            easing.type: Tokens.motion.easing
        }
    }

    HoverHandler {
        id: hover
    }
    TapHandler {
        id: tap
        // An exclusive grab: what is under it does not get the same click.
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: button.activated()
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: button.filled ? (tap.pressed ? Qt.darker(button.tint, 1.2) : hover.hovered ? Qt.lighter(button.tint, 1.1) : button.tint)
            : tap.pressed ? Tokens.color.controlPressed : hover.hovered ? Tokens.color.controlHover : Tokens.color.control
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation {
                duration: Tokens.motion.fast
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: -Tokens.spacing.xxs
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Tokens.color.focusRing
        visible: button.activeFocus && button.showFocus
    }
    MorphIcon {
        anchors.centerIn: parent
        width: button.iconSize
        height: width
        source: button.iconName
        color: button.filled ? Tokens.textOn(button.tint) : button.symbolColor
    }
}
