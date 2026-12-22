/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// The title row of a status menu, with the switch that turns the feature
// on and off when it has one.
RowLayout {
    id: header

    property string text: ""
    property bool switchVisible: false
    property bool checked: false
    property bool switchEnabled: true
    // What takes the keyboard when the menu opens.
    readonly property Item focusItem: switchVisible ? toggle : title

    signal toggled(bool checked)

    Layout.leftMargin: Tokens.spacing.m
    Layout.rightMargin: Tokens.spacing.s
    Layout.preferredHeight: Tokens.size.rowHeight
    spacing: Tokens.spacing.s

    QQC2.Label {
        id: title
        Layout.fillWidth: true
        text: header.text
        elide: Text.ElideRight
        activeFocusOnTab: !header.switchVisible
        color: Tokens.color.text
        font.family: Tokens.font.family
        font.pixelSize: Tokens.font.headline
        font.weight: Tokens.font.semibold
    }
    QQC2.Switch {
        id: toggle
        visible: header.switchVisible
        enabled: header.switchEnabled
        checked: header.checked
        focusPolicy: Qt.StrongFocus
        Accessible.name: header.text
        onToggled: header.toggled(checked)
    }
}
