/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// One row of a shell menu: an optional icon, the label, and an arrow when
// it opens more rows, or a mark when it is switched on (checkable).
// Highlighted under the pointer or keyboard focus.
QQC2.AbstractButton {
    id: row

    property string iconName: ""
    // Shown when the theme has no icon of that name.
    property string fallbackIcon: ""
    property bool expandable: false
    property bool expanded: false
    // Stays highlighted while the rows it opened show beside the menu.
    property bool held: false
    property int indent: 0
    // In a menu whose rows arrive one after another: the popup's openings
    // and the row's place.
    property alias arrival: entrance.trigger
    property alias order: entrance.order
    Entrance {
        id: entrance
    }
    Give {
        id: give
        pressed: row.down
        press: 0.98
    }
    // The row's own shortcut, shown at the right.
    property string hint: ""

    implicitWidth: content.implicitWidth + Tokens.spacing.m * 2
    implicitHeight: Tokens.size.menuRowHeight
    hoverEnabled: true
    // A row that cannot be chosen is dimmed.
    opacity: enabled ? 1 : 0.4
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
    Accessible.description: hint

    background: Rectangle {
        Behavior on color {
            enabled: Tokens.motion.enabled
            ColorAnimation { duration: Tokens.motion.fast }
        }
        opacity: entrance.opacity
        radius: Tokens.radius.row
        color: row.down ? Tokens.color.controlPressed : row.hovered || row.activeFocus || row.held ? Tokens.color.controlHover : "transparent"
    }

    contentItem: RowLayout {
        id: content
        // The picture of the row moves, not the row: the hit area stays.
        opacity: entrance.opacity
        scale: give.value
        transform: Translate {
            y: entrance.offset
        }
        spacing: Tokens.spacing.s

        Item {
            implicitWidth: row.indent
        }
        Kirigami.Icon {
            visible: row.iconName.length > 0
            implicitWidth: Tokens.size.iconSmall
            implicitHeight: Tokens.size.iconSmall
            source: row.iconName
            fallback: row.fallbackIcon
            // Only a symbol takes the text colour: a full-colour icon drawn
            // as a mask is a solid white square.
            isMask: row.iconName.endsWith("-symbolic")
            color: Tokens.color.text
        }
        QQC2.Label {
            Layout.fillWidth: true
            text: row.text
            elide: Text.ElideMiddle
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
        QQC2.Label {
            visible: row.hint.length > 0
            text: row.hint
            color: Tokens.color.textSecondary
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.caption
        }
        // The mark of a row that is switched on: two strokes, at the end of
        // the row, so every label of a menu stays in one column (Nightly 4,
        // item 18); the room for it is kept when it is off.
        Item {
            visible: row.checkable
            implicitWidth: Tokens.size.iconSmall
            implicitHeight: Tokens.size.iconSmall
            Repeater {
                // [rotation, centre x, centre y, length] of the short and the long stroke
                model: row.checked ? [[45, 4.5, 9.5, 5], [-45, 9.5, 7.5, 10]] : []
                delegate: Rectangle {
                    required property var modelData
                    x: modelData[1] - width / 2
                    y: modelData[2] - height / 2
                    width: modelData[3]
                    height: Tokens.size.symbolStroke
                    radius: height / 2
                    rotation: modelData[0]
                    antialiasing: true
                    color: Tokens.color.text
                }
            }
        }
        // The arrow of a row that opens more rows: two thin strokes that
        // turn downwards when it is open.
        Item {
            visible: row.expandable
            implicitWidth: Tokens.size.iconSmall
            implicitHeight: Tokens.size.iconSmall
            rotation: row.expanded ? 90 : 0
            Spring on rotation {
                preset: Motion.micro
            }
            Repeater {
                model: [45, -45]
                delegate: Rectangle {
                    required property int modelData
                    x: 5
                    y: 8 - height / 2 + (modelData > 0 ? -2.2 : 2.2)
                    width: 7
                    height: Tokens.size.symbolStroke
                    radius: height / 2
                    rotation: modelData
                    antialiasing: true
                    color: Tokens.color.textSecondary
                }
            }
        }
    }
}
