// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// What a source said about a problem, behind "Show details": the words of
// the program, for whoever wants to know or to ask for help. The plain
// sentence is always above, never this.
ColumnLayout {
    id: block

    property string details: ""

    spacing: Tokens.spacing.xs
    visible: details.length > 0

    QQC2.Button {
        id: toggle
        flat: true
        checkable: true
        text: checked ? i18nc("@action:button", "Hide details") : i18nc("@action:button", "Show details")
    }
    TextEdit {
        Layout.fillWidth: true
        visible: toggle.checked
        text: block.details
        readOnly: true
        selectByMouse: true
        textFormat: TextEdit.PlainText
        wrapMode: TextEdit.Wrap
        color: Tokens.color.textSecondary
        selectionColor: Tokens.color.accent
        selectedTextColor: Tokens.color.textOnAccent
        font.family: Tokens.font.mono
        font.pixelSize: Tokens.font.caption
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
}
