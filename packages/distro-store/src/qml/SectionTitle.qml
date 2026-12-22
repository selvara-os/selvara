// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// The title of a section of a page: headline in Geist (ADR-0372).
Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    color: Tokens.color.text
    font.family: Tokens.font.family
    font.pixelSize: Tokens.font.headline
    font.weight: Tokens.font.semibold
    Accessible.role: Accessible.Heading
    Accessible.name: text
}
