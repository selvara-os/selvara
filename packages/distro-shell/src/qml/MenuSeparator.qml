/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// A thin line between groups of rows of a menu.
Rectangle {
    Layout.fillWidth: true
    Layout.topMargin: Tokens.spacing.xs
    Layout.bottomMargin: Tokens.spacing.xs
    Layout.leftMargin: Tokens.spacing.s
    Layout.rightMargin: Tokens.spacing.s
    implicitHeight: 1
    color: Tokens.color.separator
}
