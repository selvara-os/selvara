/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

import org.@DISTRO_ID@.design

// Plasma's splash screen is off in @DISTRO_NAME@ (ksplashrc, ADR-0128): the
// shell fades the desktop in from black. Should ksplash run anyway, it
// shows the same black, never Breeze's splash (ADR-0350).
Rectangle {
    id: root
    color: ImageTokens.black
    property int stage
}
