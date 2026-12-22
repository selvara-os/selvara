/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

import ShellPrivate

// The Bluetooth menu under its icon in the top bar (ADR-0214): Bluetooth on
// or off, the devices (BluetoothContent) and the Bluetooth settings.
StatusMenu {
    id: menu

    title: content.title
    switchVisible: content.switchVisible
    switchChecked: content.switchChecked
    switchEnabled: content.switchEnabled
    onSwitchToggled: checked => content.setSwitch(checked)
    settingsText: content.settingsText
    onSettingsRequested: content.openSettings()

    BluetoothContent {
        id: content
        Layout.fillWidth: true
        open: menu.opened
        listHeight: menu.sized(Tokens.size.statusMenuListHeight)
    }
}
