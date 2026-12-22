// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// A page with nothing to list: a symbol, a title and a line that says
// why and what to do; a spinner while something is on its way.
ColumnLayout {
    id: state

    property string icon: ""
    property string title: ""
    property string text: ""
    property bool busy: false

    spacing: Tokens.spacing.m

    ProgressLine {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: 160
        visible: state.busy
        value: -1
    }
    Kirigami.Icon {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: Tokens.size.iconLarge
        Layout.preferredHeight: Tokens.size.iconLarge
        visible: !state.busy && state.icon.length > 0
        source: state.icon
        isMask: true
        color: Tokens.color.textSecondary
    }
    Text {
        Layout.fillWidth: true
        visible: text.length > 0
        horizontalAlignment: Text.AlignHCenter
        text: state.title
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.headline
        font.weight: Tokens.font.semibold
    }
    Text {
        Layout.fillWidth: true
        visible: text.length > 0
        horizontalAlignment: Text.AlignHCenter
        text: state.text
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Tokens.color.textSecondary
        font.family: Tokens.font.textFamily
        font.pixelSize: Tokens.font.body
    }
}
