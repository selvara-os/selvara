/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import org.kde.kirigami as Kirigami

import org.@DISTRO_ID@.design

// The symbol of a power mode, our own drawing so that it sits exactly in the
// middle of its square: a leaf for Power saver, a half-filled ring for
// Balanced, a bolt for Performance. The icon theme's own symbols are drawn
// off-centre in their boxes (the gauge sits low), which showed in the pill.
// 24 by 24 grid, every symbol centred on (12, 12). Pictures, not Shape: its
// curve renderer drew nothing on some laptops' graphics.
Kirigami.Icon {
    id: glyph

    // "power-saver", "balanced" or "performance".
    property string mode: "balanced"

    implicitWidth: 18
    implicitHeight: 18
    color: Tokens.color.text
    isMask: true
    source: "qrc:/power-mode/" + (mode === "power-saver" ? "saver" : mode === "performance" ? "performance" : "balanced") + ".svg"
}
