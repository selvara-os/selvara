/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A device or network in a status menu: a round icon (in the accent while
// active), the name, an optional second line, and an optional small icon
// and text at the end (a lock, a battery level).
QQC2.AbstractButton {
    id: row

    property string iconName: ""
    // Shown when the theme has no icon of that name.
    property string fallbackIcon: ""
    property bool active: false
    property string subtitle: ""
    property string trailingIcon: ""
    property string trailingText: ""

    Give {
        id: give
        pressed: row.down
        press: 0.98
    }
    Give {
        id: lift
        pressed: row.down
        hovered: row.hovered
        press: Motion.iconPressGive
        lift: Motion.iconLift
    }

    Layout.fillWidth: true
    implicitHeight: Tokens.size.rowHeight
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()

    Accessible.role: Accessible.MenuItem
    // Without it a menu item offers only SetFocus to screen readers and
    // cannot be chosen from them.
    Accessible.onPressAction: {
        if (row.enabled) {
            row.clicked();
        }
    }
    Accessible.name: text
    Accessible.description: [subtitle, trailingText].filter(part => part.length > 0).join(", ")

    background: Rectangle {
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        radius: Tokens.radius.row
        color: row.down ? Tokens.color.controlPressed : row.hovered || row.activeFocus ? Tokens.color.controlHover : "transparent"
    }

    contentItem: RowLayout {
        spacing: Tokens.spacing.s
        scale: give.value

        Rectangle {
            Layout.leftMargin: Tokens.spacing.xs
            implicitWidth: 28
            implicitHeight: 28
            radius: width / 2
            scale: lift.value
            color: row.active ? Tokens.color.accent : Tokens.color.control
            Behavior on color {
                enabled: Tokens.motion.enabled
                ColorAnimation { duration: Tokens.motion.fast }
            }

            Kirigami.Icon {
                anchors.centerIn: parent
                width: Tokens.size.iconSmall
                height: width
                source: row.iconName
                fallback: row.fallbackIcon
                isMask: true
                color: row.active ? Tokens.color.textOnAccent : Tokens.color.text
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            QQC2.Label {
                Layout.fillWidth: true
                text: row.text
                elide: Text.ElideRight
                color: Tokens.color.text
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.label
                font.weight: Tokens.font.medium
            }
            QQC2.Label {
                Layout.fillWidth: true
                visible: row.subtitle.length > 0
                text: row.subtitle
                elide: Text.ElideRight
                color: Tokens.color.textSecondary
                font.family: Tokens.font.textFamily
                font.pixelSize: Tokens.font.caption
            }
        }
        QQC2.Label {
            visible: row.trailingText.length > 0
            text: row.trailingText
            color: Tokens.color.textSecondary
            // A value, such as a device's battery level: the UI font, with
            // digits of one width.
            font.family: Tokens.font.family
            font.features: Tokens.font.tabular
            font.pixelSize: Tokens.font.caption
        }
        Kirigami.Icon {
            Layout.rightMargin: Tokens.spacing.s
            visible: row.trailingIcon.length > 0
            implicitWidth: 14
            implicitHeight: 14
            source: row.trailingIcon
            isMask: true
            color: Tokens.color.textSecondary
        }
    }
}
