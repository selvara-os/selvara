// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// Which symbol Bluetooth has, wherever the shell shows it (the status
// capsule, the Control Center, the notices of the Island): our own rune
// (data/icons), faint while Bluetooth is off, with a dot while a device is
// connected. WhiteSur's symbols were a hairline outline, and the connected
// one a rune between rows of dots, which at 16 px read as noise.
.pragma library

function name(on, connected) {
    return !on ? "@DISTRO_ID@-bluetooth-off-symbolic" : connected > 0 ? "@DISTRO_ID@-bluetooth-connected-symbolic" : "@DISTRO_ID@-bluetooth-symbolic";
}
