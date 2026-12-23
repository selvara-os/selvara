/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A number with steps: the same pill as the combo box, the value on the
// left and a pair of small arrows on the right, one above the other.
T.SpinBox {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, widestText + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding)
    leftPadding: Tokens.spacing.m
    rightPadding: Tokens.spacing.s + Tokens.size.iconSmall + Tokens.spacing.xs
    topPadding: Tokens.spacing.xs
    bottomPadding: Tokens.spacing.xs
    hoverEnabled: true
    wheelEnabled: true
    font.family: Tokens.font.family
    font.pixelSize: Tokens.font.label
    font.weight: Tokens.font.medium

    // Wide enough for the longest value, measured in the face it is drawn in.
    readonly property real widestText: Math.ceil(Math.max(measure.advanceWidth(textFromValue(from, locale)),
                                                           measure.advanceWidth(textFromValue(to, locale)),
                                                           measure.advanceWidth(displayText)))
    FontMetrics {
        id: measure
        font: control.font
    }

    validator: IntValidator {
        locale: control.locale.name
        bottom: Math.min(control.from, control.to)
        top: Math.max(control.from, control.to)
    }

    contentItem: TextInput {
        text: control.displayText
        font: control.font
        color: Tokens.color.text
        selectionColor: Tokens.color.selectionTint
        selectedTextColor: Tokens.color.text
        opacity: control.enabled ? 1 : 0.4
        verticalAlignment: Qt.AlignVCenter
        readOnly: !control.editable
        validator: control.validator
        inputMethodHints: control.inputMethodHints
        selectByMouse: true
        clip: true
    }

    up.indicator: Item {
        x: control.mirrored ? Tokens.spacing.xs : control.width - width - Tokens.spacing.xs
        y: 0
        width: Tokens.size.iconSmall + Tokens.spacing.s
        height: control.height / 2
        opacity: control.enabled && control.value < control.to ? 1 : 0.4
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Tokens.size.iconSmall - Tokens.spacing.xs
            height: width
            source: "arrow-up-symbolic"
            fallback: "go-up-symbolic"
            isMask: true
            color: control.up.pressed ? Tokens.color.text : Tokens.color.textSecondary
        }
    }

    down.indicator: Item {
        x: control.mirrored ? Tokens.spacing.xs : control.width - width - Tokens.spacing.xs
        y: control.height / 2
        width: Tokens.size.iconSmall + Tokens.spacing.s
        height: control.height / 2
        opacity: control.enabled && control.value > control.from ? 1 : 0.4
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Tokens.size.iconSmall - Tokens.spacing.xs
            height: width
            source: "arrow-down-symbolic"
            fallback: "go-down-symbolic"
            isMask: true
            color: control.down.pressed ? Tokens.color.text : Tokens.color.textSecondary
        }
    }

    background: Rectangle {
        implicitWidth: 96
        implicitHeight: 30
        radius: Tokens.radius.control
        opacity: control.enabled ? 1 : 0.4
        color: control.hovered ? Tokens.color.controlHover : Tokens.color.control
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: Tokens.radius.control + 3
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.visualFocus
        }
    }
}
