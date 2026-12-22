// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

// A button of the question: the system's own button (the style of the design
// package, as in every dialog), as wide as its room. The one that is
// "highlighted" is the default: Return presses it.
QQC2.Button {
    Layout.fillWidth: true
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Accessible.name: text
}
