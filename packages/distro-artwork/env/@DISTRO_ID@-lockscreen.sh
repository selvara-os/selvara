# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Installed by @DISTRO_ID@-artwork (ADR-0148). Sourced by startplasma before
# KWin starts. In the @DISTRO_NAME@ session the lock screen comes from the
# org.@DISTRO_ID@.desktop shell package, which holds only the lock screen
# and falls back to Plasma's desktop shell for everything else.
# kscreenlocker_greet, started by KWin, reads this variable.
if [ "${DESKTOP_SESSION:-}" = "@DISTRO_ID@" ]; then
    export PLASMA_DEFAULT_SHELL=org.@DISTRO_ID@.desktop
fi
