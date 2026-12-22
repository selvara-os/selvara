/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.@DISTRO_ID@.design

// A text field: a quiet rounded fill, the focus ring when it has the
// keyboard.
T.TextField {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, placeholder.implicitWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, contentHeight + topPadding + bottomPadding)
    leftPadding: Tokens.spacing.m
    rightPadding: Tokens.spacing.m
    topPadding: Tokens.spacing.xs
    bottomPadding: Tokens.spacing.xs

    color: Tokens.color.text
    selectionColor: Tokens.color.selectionTint
    selectedTextColor: Tokens.color.text
    placeholderTextColor: Tokens.color.textTertiary
    verticalAlignment: TextInput.AlignVCenter
    font.family: Tokens.font.textFamily
    font.pixelSize: Tokens.font.body
    opacity: enabled ? 1 : 0.4

    Text {
        id: placeholder
        x: control.leftPadding
        y: control.topPadding
        width: control.width - (control.leftPadding + control.rightPadding)
        height: control.height - (control.topPadding + control.bottomPadding)
        text: control.placeholderText
        font: control.font
        color: control.placeholderTextColor
        verticalAlignment: control.verticalAlignment
        visible: !control.length && !control.preeditText && (!control.activeFocus || control.horizontalAlignment !== Qt.AlignHCenter)
        elide: Text.ElideRight
        renderType: control.renderType
    }

    background: Rectangle {
        implicitWidth: 180
        implicitHeight: 32
        radius: Tokens.radius.m
        color: Tokens.color.control
        border.width: control.activeFocus ? 2 : 0
        border.color: Tokens.color.focusRing
    }
}
