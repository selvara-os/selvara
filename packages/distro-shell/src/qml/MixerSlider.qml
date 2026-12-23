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
// distort. A thin line and a round knob, as PanelSlider, at the height of a
// row.
T.Slider {
    id: control

    // The level stays where it is while muted; the fill goes pale.
    property bool dimmed: false
    // The normal volume, where the mark stands and where a drag lets go
    // of the pointer for a moment.
    readonly property int normal: 100
    readonly property int snapRange: 2
    readonly property int lineHeight: 4
    readonly property int knob: 14
    readonly property int thickness: 24
    readonly property real span: availableWidth - knob
    readonly property real fillWidth: knob + visualPosition * span
    readonly property real normalX: knob / 2 + span * (normal - from) / (to - from)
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
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: control.lineHeight
            radius: height / 2
            color: Tokens.color.controlPressed
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, control.fillWidth - control.knob / 2)
            height: control.lineHeight
            radius: height / 2
            color: control.dimmed ? Tokens.color.textTertiary : Tokens.color.text
            Behavior on color {
                ColorAnimation {
                    duration: control.colorDuration
                }
            }
        }
        // The part above the normal volume: the same line, cut at the mark.
        Item {
            x: control.normalX
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, control.fillWidth - control.knob / 2 - control.normalX)
            height: control.lineHeight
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
            height: control.lineHeight + 6
            radius: 1
            color: Tokens.color.textTertiary
        }
    }

    handle: Rectangle {
        x: control.fillWidth - width
        y: Math.round((control.thickness - height) / 2)
        width: control.knob
        height: width
        radius: width / 2
        color: control.dimmed ? Tokens.mix(Tokens.color.surface2, Tokens.color.text, 0.35) : Tokens.color.text
        scale: control.pressed ? 1.15 : 1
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
