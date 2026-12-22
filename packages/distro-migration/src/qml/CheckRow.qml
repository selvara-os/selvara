// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2

import org.@DISTRO_ID@.design

// A row of a group with a check box at its right end.
SettingsRow {
    id: row

    property alias checked: box.checked
    property alias boxEnabled: box.enabled
    // The value after any change by the person, with the mouse, the keyboard
    // or a screen reader.
    signal changed(bool value)

    QQC2.CheckBox {
        id: box
        Accessible.name: row.text
        Accessible.description: row.description
        onCheckedChanged: row.changed(checked)
    }
}
