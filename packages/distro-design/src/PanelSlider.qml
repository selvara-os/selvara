/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

// The slider of the shell's panels (ADR-0981): its symbol, then a thin line
// that is solid up to a round knob. In the colour of the text: a level is
// not a state, so it takes no accent.

T.Slider {
    id: control

    // The symbol before the line.
    property string iconName: ""
    // Muted or off: the level stays where it is, line and knob turn faint.
    property bool dimmed: false
    // The symbol toggles something (mute): a press on it does not move the
    // slider.
    property bool iconClickable: false
    signal iconClicked()
    readonly property int colorDuration: Appearance.animationLevel === Appearance.Minimal ? 0 : Tokens.motion.normal
    readonly property color ink: dimmed ? Tokens.color.textTertiary : Tokens.color.text

    readonly property int thickness: 28
    readonly property int knob: 18
    readonly property int trackHeight: 5

    leftPadding: iconName.length > 0 ? thickness + Tokens.spacing.xs : 0
    implicitWidth: 200
    implicitHeight: thickness
    hoverEnabled: true

    background: Rectangle {
        x: control.leftPadding
        y: Math.round((control.height - height) / 2)
        width: control.availableWidth
        height: control.trackHeight
        radius: height / 2
        color: Tokens.color.controlPressed
        opacity: control.enabled ? 1 : 0.4

        Rectangle {
            width: control.knob / 2 + control.visualPosition * (parent.width - control.knob)
            height: parent.height
            radius: height / 2
            color: control.ink
            Behavior on color {
                ColorAnimation {
                    duration: control.colorDuration
                }
            }
        }
    }

    handle: Rectangle {
        x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
        y: Math.round((control.height - height) / 2)
        width: control.knob
        height: width
        radius: width / 2
        // Solid also when faint, or the line would show through it.
        color: control.dimmed ? Tokens.mix(Tokens.color.surface2, Tokens.color.text, 0.35) : Tokens.color.text
        Behavior on color {
            ColorAnimation {
                duration: control.colorDuration
            }
        }
        scale: control.pressed ? 1.15 : control.hovered ? 1.06 : 1
        Spring on scale {
            preset: Motion.micro
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.visualFocus
        }
    }

    Rectangle {
        id: symbol
        width: control.thickness
        height: control.thickness
        anchors.verticalCenter: parent.verticalCenter
        visible: control.iconName.length > 0
        radius: Tokens.radius.row
        color: control.iconClickable && symbolArea.containsMouse ? Tokens.color.controlHover : "transparent"
        Behavior on color {
            ColorAnimation {
                duration: Tokens.motion.fast
            }
        }

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Tokens.size.iconSmall + 2
            height: width
            source: control.iconName
            isMask: true
            color: control.dimmed ? Tokens.color.textSecondary : Tokens.color.text
        }

        MouseArea {
            id: symbolArea
            anchors.fill: parent
            visible: control.iconClickable
            enabled: control.iconClickable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: control.iconClicked()
            Accessible.role: Accessible.Button
            Accessible.name: control.Accessible.name
            Accessible.onPressAction: control.iconClicked()
        }
    }
}
