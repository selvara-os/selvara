// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The installer's one button: filled in the accent colour for the main
// action of a page, a quiet surface for the others. Same size, radius and
// type for both.
import QtQuick
import QtQuick.Controls as QQC2

QQC2.AbstractButton {
    id: button
    property bool primary: false
    property bool large: false

    implicitHeight: large ? 48 : 36
    implicitWidth: Math.max(large ? 200 : 112, label.implicitWidth + (large ? 48 : 32))
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.Button
    Accessible.name: text

    background: Rectangle {
        radius: button.large ? Style.radiusL : Style.radiusM
        color: !button.enabled ? Style.surface
             : button.primary ? (button.hovered ? Style.accentHover : Style.accent)
             : (button.hovered ? Style.surfaceHover : Style.surface)
        border.width: button.visualFocus ? 2 : (button.primary ? 0 : 1)
        border.color: button.visualFocus ? Qt.alpha(Style.accent, 0.8) : Style.border
        opacity: button.enabled ? 1 : 0.5
        Behavior on color { ColorAnimation { duration: Style.fast } }
    }
    contentItem: Text {
        id: label
        text: button.text
        color: button.primary && button.enabled ? Style.textOnAccent : Style.text
        font.family: Style.font
        font.pixelSize: button.large ? Style.headline + 1 : Style.body
        font.weight: Font.Medium
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideNone
    }
}
