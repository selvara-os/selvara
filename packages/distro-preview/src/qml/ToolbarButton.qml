// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Controls as QQC2
import org.@DISTRO_ID@.design

// A button of the toolbar: an icon, with its name as the tooltip (shown
// after the pointer rests on it, as everywhere in the system) and as the
// name a screen reader speaks.
QQC2.ToolButton {
    id: button

    // What the button does, in a few words.
    property string tip: ""

    display: QQC2.AbstractButton.IconOnly
    QQC2.ToolTip.text: button.tip
    QQC2.ToolTip.visible: button.hovered && button.tip.length > 0
    QQC2.ToolTip.delay: Tokens.motion.hoverDelay
    Accessible.name: button.tip
}
