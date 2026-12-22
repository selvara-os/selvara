# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Sourced by the Plasma session start (startplasma) for every user, so it
# reaches KWin's environment (ADR-0190). The folder holds only a kwinrc
# that turns the window motion of @DISTRO_NAME@ on and KWin's scale and
# magic lamp off; first in the configuration path, it wins over the
# system's kwinrc, and the user's own settings still win over both
# (ADR-0401). Removing @DISTRO_ID@-window-motion removes the folder, which
# brings KWin's effects back; this script, kept until the package is
# purged, then changes nothing.
motion_xdg=/usr/share/@DISTRO_ID@/window-motion/xdg
if [ -d "${motion_xdg}" ]; then
    case ":${XDG_CONFIG_DIRS:-/etc/xdg}:" in
        *":${motion_xdg}:"*) ;;
        *) XDG_CONFIG_DIRS="${motion_xdg}:${XDG_CONFIG_DIRS:-/etc/xdg}" ;;
    esac
    export XDG_CONFIG_DIRS
fi
unset motion_xdg
