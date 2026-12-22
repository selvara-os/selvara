// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// A labelled text field with an optional message under it (red when the
// value cannot be used).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

ColumnLayout {
    id: field
    property string label
    property alias text: input.text
    property alias echoMode: input.echoMode
    property alias placeholder: input.placeholderText
    property alias input: input
    property string message
    property bool error: false
    signal edited()

    spacing: 6

    Text {
        text: field.label
        color: Style.textSecondary
        font.family: Style.font
        font.pixelSize: Style.body - 1
        font.weight: Font.Medium
    }
    QQC2.TextField {
        id: input
        Layout.fillWidth: true
        implicitHeight: 38
        color: Style.text
        placeholderTextColor: Style.textSecondary
        selectionColor: Style.accent
        selectedTextColor: Style.textOnAccent
        font.family: Style.font
        font.pixelSize: Style.body
        leftPadding: 12
        rightPadding: 12
        Accessible.name: field.label
        onTextEdited: field.edited()
        background: Rectangle {
            radius: Style.radiusM
            color: Style.surface
            border.width: input.activeFocus ? 2 : 1
            border.color: field.error ? Style.destructive : (input.activeFocus ? Style.accent : Style.border)
        }
    }
    Text {
        Layout.fillWidth: true
        visible: field.message.length > 0
        text: field.message
        color: field.error ? Style.destructive : Style.textSecondary
        font.family: Style.font
        font.pixelSize: Style.body - 2
        wrapMode: Text.WordWrap
    }
}
