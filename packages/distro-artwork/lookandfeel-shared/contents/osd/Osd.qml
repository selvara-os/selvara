/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// The on-screen display of the look-and-feel package is plasmashell's.
// @DISTRO_NAME@ does not run plasmashell: its shell owns org.kde.osdService
// and draws volume, brightness and the rest in the Activity Island. This
// keeps the look-and-feel complete, so nothing falls back to Breeze's
// (ADR-0350); it shows nothing.
Item {
    visible: false
    property int timeout: 0
    property var osdValue
    property int osdMaxValue: 100
    property string osdAdditionalText: ""
    property string icon: ""
    property bool showingProgress: false
}
