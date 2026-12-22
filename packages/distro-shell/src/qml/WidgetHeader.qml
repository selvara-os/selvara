/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The first line of a desktop widget: what it is, small and quiet, with its
// symbol in the user's accent, and one figure at the end when there is one.
RowLayout {
    id: header

    property string iconName: ""
    property string title: ""
    property string detail: ""

    spacing: Tokens.spacing.xs

    Kirigami.Icon {
        visible: header.iconName.length > 0
        Layout.preferredWidth: Tokens.font.label
        Layout.preferredHeight: Tokens.font.label
        source: header.iconName
        isMask: true
        color: Tokens.color.accent
    }
    Text {
        Layout.fillWidth: true
        text: header.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Tokens.color.textSecondary
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.caption
        font.weight: Tokens.font.semibold
    }
    Text {
        visible: text.length > 0
        Layout.maximumWidth: header.width * 0.6
        text: header.detail
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Tokens.color.textSecondary
        font.family: Tokens.font.data
        font.features: Tokens.font.tabular
        font.pixelSize: Tokens.font.caption
    }
}
