/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

// The slider of the shell's panels (docs/beta1-spec.md 8.2): a thick pill
// track with its symbol inside, the part before the knob in a neutral
// light fill, and a round knob as tall as the track. Monochrome: a level
// is not a state, so it takes no accent.
T.Slider {
    id: control

    // The symbol at the start of the track.
    property string iconName: ""
    // Muted or off: the level stays where it is, the fill and the knob go
    // to the dimmed style of a disabled control.
    property bool dimmed: false
    // The symbol toggles something (mute): a press on it does not move the
    // slider.
    property bool iconClickable: false
    signal iconClicked()
    readonly property int colorDuration: Appearance.animationLevel === Appearance.Minimal ? 0 : Tokens.motion.normal

    readonly property int thickness: 28
    readonly property real fillWidth: thickness + visualPosition * (availableWidth - thickness)

    implicitWidth: 200
    implicitHeight: thickness
    hoverEnabled: true

    background: Rectangle {
        width: control.availableWidth
        height: control.thickness
        radius: height / 2
        color: Tokens.color.control
        opacity: control.enabled ? 1 : 0.4

        Rectangle {
            width: control.fillWidth
            height: parent.height
            radius: height / 2
            color: control.dimmed ? (Tokens.dark ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(1, 1, 1, 0.55)) : Tokens.color.accent
            Behavior on color {
                ColorAnimation {
                    duration: control.colorDuration
                }
            }
            border.width: Tokens.dark || !control.dimmed ? 0 : 1
            border.color: Tokens.color.border
        }
    }

    handle: Rectangle {
        x: control.fillWidth - width - 2
        y: 2
        width: control.thickness - 4
        height: width
        radius: width / 2
        color: control.dimmed ? Qt.rgba(1, 1, 1, 0.55) : "#FFFFFF"
        Behavior on color {
            ColorAnimation {
                duration: control.colorDuration
            }
        }
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, Tokens.dark ? 0.10 : 0.14)
        scale: control.pressed ? 1.08 : 1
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

    // Over the knob: resting at the start of the track it would hide the
    // symbol.
    Kirigami.Icon {
        z: 2
        x: Math.round((control.thickness - width) / 2) + 2
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.size.iconSmall
        height: width
        visible: control.iconName.length > 0
        source: control.iconName
        isMask: true
        // On the accent fill; dark where it stands on the white knob or on
        // the pale fill of a muted slider.
        color: control.dimmed || control.fillWidth < control.thickness * 2 ? "#1C1C1E" : Tokens.color.textOnAccent
        opacity: control.dimmed ? 0.45 : 0.8
    }

    // The symbol as a button: it takes the press, so the slider does not
    // jump to its start. With the knob resting over it the press is the
    // knob's: otherwise a level at 0 could not be dragged up again, the
    // press only toggling mute.
    MouseArea {
        x: 0
        width: control.thickness
        height: control.thickness
        visible: control.iconClickable
        enabled: control.iconClickable && control.fillWidth >= control.thickness * 2
        cursorShape: Qt.PointingHandCursor
        onClicked: control.iconClicked()
        Accessible.role: Accessible.Button
        Accessible.name: control.Accessible.name
        Accessible.onPressAction: control.iconClicked()
    }
}
