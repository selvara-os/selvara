/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A button of a toolbar or a row of symbols: nothing at rest, a soft round
// fill under the pointer (a circle round a lone symbol, a pill round a
// symbol with words). Highlighted keeps that fill at rest, for the main one
// of a row; checked is the accent.
T.ToolButton {
    id: control

    implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset, implicitContentWidth + leftPadding + rightPadding)
    implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset, implicitContentHeight + topPadding + bottomPadding)
    padding: Tokens.spacing.xs
    horizontalPadding: iconOnly ? padding : Tokens.spacing.m
    spacing: Tokens.spacing.xs
    hoverEnabled: true
    icon.width: Tokens.size.iconSmall
    icon.height: Tokens.size.iconSmall

    readonly property bool iconOnly: display === T.AbstractButton.IconOnly || text.length === 0
    readonly property bool under: display === T.AbstractButton.TextUnderIcon
    readonly property color foreground: !control.enabled ? Tokens.color.textTertiary
        : control.checked ? Tokens.color.textOnAccent : Tokens.color.text
    property real press: control.down ? 0.92 : 1
    Spring on press {
        preset: Motion.micro
    }

    contentItem: Item {
        implicitWidth: content.implicitWidth
        implicitHeight: content.implicitHeight
        scale: control.press
        Grid {
            id: content
            anchors.centerIn: parent
            // One column for a lone symbol: an empty second column still
            // takes its spacing and pushes the symbol off the middle.
            columns: control.under || control.iconOnly ? 1 : 2
            spacing: control.spacing
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            Kirigami.Icon {
                width: control.icon.width
                height: control.icon.height
                visible: (control.icon.name.length > 0 || control.icon.source.toString().length > 0) && control.display !== T.AbstractButton.TextOnly
                source: control.icon.name.length > 0 ? control.icon.name : control.icon.source
                isMask: control.icon.name.endsWith("-symbolic")
                color: control.foreground
            }
            Text {
                visible: control.display !== T.AbstractButton.IconOnly && text.length > 0
                text: control.text
                textFormat: Text.PlainText
                color: control.foreground
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
        }
    }

    background: Rectangle {
        implicitWidth: 30
        implicitHeight: 30
        radius: Math.min(width, height) / 2
        scale: control.press
        color: control.checked ? Tokens.color.accent
            : control.down ? Tokens.color.controlPressed
            : control.hovered ? Tokens.color.controlHover
            : control.highlighted ? Tokens.color.control : "transparent"
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: Math.min(width, height) / 2
            color: "transparent"
            border.width: 2
            border.color: Tokens.color.focusRing
            visible: control.visualFocus
        }
    }
}
