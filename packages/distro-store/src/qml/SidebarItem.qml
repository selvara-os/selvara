// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A row of the sidebar: a symbol, the name and an optional count. The row
// on show has a tint of the accent, not a bar of full colour.
QQC2.AbstractButton {
    id: item

    property string symbol: ""
    // Category symbols are coloured pictures, the others line symbols.
    property bool colored: false
    property bool current: false
    property int badge: 0

    Layout.fillWidth: true
    implicitHeight: Tokens.spacing.rowCompact
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.ListItem
    Accessible.name: badge > 0 ? i18nc("@info accessible name of a sidebar entry with a count, %1 the name, %2 the count", "%1, %2", text, badge) : text
    Accessible.selected: current

    background: Rectangle {
        radius: Tokens.radius.row + 2
        color: item.current ? Tokens.color.selectionTint
             : item.down ? Tokens.color.controlPressed
             : item.hovered || item.visualFocus ? Tokens.color.control : "transparent"
        border.width: item.visualFocus ? 2 : 0
        border.color: Tokens.color.focusRing
        Behavior on color {
            ColorAnimation { duration: Tokens.motion.fast }
        }
    }

    contentItem: RowLayout {
        spacing: Tokens.spacing.s
        Kirigami.Icon {
            Layout.leftMargin: Tokens.spacing.s
            Layout.preferredWidth: Tokens.size.icon
            Layout.preferredHeight: Tokens.size.icon
            source: item.symbol
            isMask: !item.colored
            color: item.colored ? "transparent" : Tokens.color.text
        }
        Text {
            Layout.fillWidth: true
            text: item.text
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: item.current ? Tokens.font.semibold : Tokens.font.medium
        }
        Rectangle {
            Layout.rightMargin: Tokens.spacing.s
            visible: item.badge > 0
            implicitWidth: Math.max(implicitHeight, badgeText.implicitWidth + Tokens.spacing.s * 2)
            implicitHeight: badgeText.implicitHeight + Tokens.spacing.xs
            radius: height / 2
            color: Tokens.color.badge
            Text {
                id: badgeText
                anchors.centerIn: parent
                text: item.badge
                textFormat: Text.PlainText
                color: Tokens.color.textOnBadge
                font.family: Tokens.font.family
                font.pixelSize: Tokens.font.caption
                font.weight: Tokens.font.badge
            }
        }
    }
}
