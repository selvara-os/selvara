/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A desktop widget with nothing to show, still loading or in trouble: a
// symbol, one line that says which, one that says what to do, and a button
// where one helps. Nothing moves.
Item {
    id: state

    property string iconName: ""
    property string title: ""
    property string hint: ""
    property bool trouble: false
    property string actionText: ""
    signal activated()

    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - Tokens.spacing.m * 2
        spacing: Tokens.spacing.xs

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            // Only where the card has room for it above the words.
            visible: state.iconName.length > 0 && state.height >= (state.actionText.length > 0 ? 170 : 150)
            implicitWidth: Tokens.spacing.xxxl
            implicitHeight: implicitWidth
            radius: width / 2
            color: Tokens.color.control
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Tokens.size.icon
                height: width
                source: state.iconName
                isMask: true
                color: state.trouble ? Tokens.color.destructiveText : Tokens.color.accent
            }
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: state.title
            textFormat: Text.PlainText
            color: Tokens.color.text
            font.family: Tokens.font.family
            font.pixelSize: Tokens.font.label
            font.weight: Tokens.font.medium
        }
        Text {
            Layout.fillWidth: true
            visible: text.length > 0 && state.height >= (state.actionText.length > 0 ? 150 : 100)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            text: state.hint
            textFormat: Text.PlainText
            color: Tokens.color.textSecondary
            font.family: Tokens.font.textFamily
            font.pixelSize: Tokens.font.caption
        }
        ShellButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.xs
            visible: state.actionText.length > 0
            text: state.actionText
            onClicked: state.activated()
        }
    }
}
