/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.@DISTRO_ID@.design

// The title of a group of rows in a menu ("Known Networks", "Devices").
QQC2.Label {
    Layout.fillWidth: true
    Layout.leftMargin: Tokens.spacing.m
    Layout.rightMargin: Tokens.spacing.m
    Layout.topMargin: Tokens.spacing.s
    Layout.bottomMargin: Tokens.spacing.xs
    elide: Text.ElideRight
    color: Tokens.color.textSecondary
    font.family: Tokens.font.family
    font.pixelSize: Tokens.font.caption
    font.weight: Tokens.font.medium
}
