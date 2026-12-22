/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.@DISTRO_ID@.design

// The volume slider of one application in the Control Center (ADR-0935):
// 0 to 200 percent, with a mark at 100, the normal volume. What lies above
// the mark is drawn in the warning colour, because a sound that loud can
// distort. The track is the one of PanelSlider (a thick pill, a round
// knob), at the height of a row.
T.Slider {
    id: control

    // The level stays where it is while muted; the fill goes pale.
    property bool dimmed: false
    // The normal volume, where the mark stands and where a drag lets go
    // of the pointer for a moment.
    readonly property int normal: 100
    readonly property int snapRange: 2
    readonly property int thickness: 24
    readonly property real span: availableWidth - thickness
    readonly property real fillWidth: thickness + visualPosition * span
    readonly property real normalX: thickness + span * (normal - from) / (to - from)
    readonly property bool above: value > normal
    readonly property int colorDuration: Tokens.motion.enabled ? Tokens.motion.normal : 0

    from: 0
    to: 200
    stepSize: 1
    implicitWidth: 200
    implicitHeight: thickness
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    // A drag across the mark rests on it; arrow keys move by five.
    onMoved: if (Math.abs(value - normal) <= snapRange && value !== normal) value = normal
    Keys.onPressed: event => {
        const keyStep = 5;
        let target = value;
        if (event.key === Qt.Key_Left || event.key === Qt.Key_Down)
            target = value - keyStep;
        else if (event.key === Qt.Key_Right || event.key === Qt.Key_Up)
            target = value + keyStep;
        else
            return;
        event.accepted = true;
        target = Math.max(from, Math.min(to, target));
        if (target !== value) {
            value = target;
            moved();
        }
    }

    background: Item {
        width: control.availableWidth
        height: control.thickness
        opacity: control.enabled ? 1 : 0.4

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Tokens.color.control
        }
        Rectangle {
            width: control.fillWidth
            height: parent.height
            radius: height / 2
            color: control.dimmed ? Tokens.color.textTertiary : Tokens.color.accent
            Behavior on color {
                ColorAnimation {
                    duration: control.colorDuration
                }
            }
        }
        // The part above the normal volume: the same pill, cut at the mark.
        Item {
            x: control.normalX
            width: Math.max(0, control.fillWidth - control.normalX)
            height: parent.height
            clip: true
            visible: width > 0
            Rectangle {
                x: -control.normalX
                width: control.fillWidth
                height: parent.height
                radius: height / 2
                color: Tokens.color.warning
                opacity: control.dimmed ? 0.45 : 1
            }
        }
        // The mark of the normal volume.
        Rectangle {
            x: control.normalX - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 2
            height: parent.height - 8
            radius: 1
            color: control.value >= control.normal ? Tokens.color.textOnAccent : Tokens.color.textTertiary
        }
    }

    handle: Rectangle {
        x: control.fillWidth - width - 2
        y: 2
        width: control.thickness - 4
        height: width
        radius: width / 2
        color: "#FFFFFF"
        opacity: control.dimmed ? 0.7 : 1
        border.width: 1
        border.color: Tokens.color.border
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
}
