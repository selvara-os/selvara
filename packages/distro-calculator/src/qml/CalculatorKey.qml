/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.selvara.controls as SelvaraControls
import org.selvara.design

Item {
    id: root

    property string label
    property string value
    property string kind: "number"
    property string accessibleName: label
    property bool keyEnabled: true
    signal activated(string value)

    implicitWidth: Tokens.spacing.xxl
    implicitHeight: Tokens.spacing.row

    SelvaraControls.Button {
        id: button
        anchors.fill: parent
        text: root.label
        highlighted: root.kind === "accent"
        flat: false
        padding: 0
        enabled: root.keyEnabled
        Accessible.name: root.accessibleName
        Accessible.role: Accessible.Button
        contentItem: Text {
            text: button.text
            textFormat: Text.PlainText
            color: button.foreground
            font.family: Tokens.font.family
            font.pixelSize: root.kind === "number" ? Tokens.font.title + Tokens.spacing.xs
                : root.label.length <= 2 ? Tokens.font.title : Tokens.font.body
            font.weight: root.kind === "number" ? Tokens.font.medium : Tokens.font.regular
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: Tokens.radius.tile
            color: !button.enabled ? Tokens.color.control
                : button.highlighted ? (button.down ? Qt.darker(Tokens.color.accent, 1.12)
                    : button.hovered ? Qt.lighter(Tokens.color.accent, 1.06) : Tokens.color.accent)
                : button.down ? Tokens.color.controlPressed
                : button.hovered ? Tokens.color.controlHover
                : root.kind === "number" ? Tokens.color.surface2 : Tokens.color.control
            border.width: button.visualFocus ? 2 : 0
            border.color: Tokens.color.focusRing
            Behavior on color {
                enabled: Tokens.motion.enabled && !Motion.reduced
                ColorAnimation { duration: Tokens.motion.fast }
            }
        }
        onClicked: root.activated(root.value)
    }
}
