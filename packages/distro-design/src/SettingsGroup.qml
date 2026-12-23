// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A group of settings rows: an optional title above, a rounded card
// holding the rows with thin separators, an optional note below.
ColumnLayout {
    id: group

    property string title
    property string footer
    default property alias rows: card.data

    Layout.fillWidth: true
    spacing: Tokens.spacing.s

    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.l
        visible: group.title.length > 0
        text: group.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.headline
        font.weight: Tokens.font.semibold
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: card.implicitHeight
        // No card behind the rows: the title, the lines between them and
        // the space around make the group (ADR-0981).
        color: "transparent"

        ColumnLayout {
            id: card
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.l
        Layout.rightMargin: Tokens.spacing.l
        visible: group.footer.length > 0
        text: group.footer
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.caption
    }
}
