# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Sourced by the Plasma session start (startplasma) for every user, so it
# reaches KWin's environment (ADR-0190). The folder holds only a kwinrc
# that turns Panorama on and KWin's overview off; first in the
# configuration path, it wins over the system's kwinrc, and the user's
# own settings still win over both
# (ADR-0401). Removing @DISTRO_ID@-panorama removes the folder, which
# brings KWin's overview back; this script, kept until the package is
# purged, then changes nothing.
panorama_xdg=/usr/share/@DISTRO_ID@/panorama/xdg
if [ -d "${panorama_xdg}" ]; then
    case ":${XDG_CONFIG_DIRS:-/etc/xdg}:" in
        *":${panorama_xdg}:"*) ;;
        *) XDG_CONFIG_DIRS="${panorama_xdg}:${XDG_CONFIG_DIRS:-/etc/xdg}" ;;
    esac
    export XDG_CONFIG_DIRS
fi
unset panorama_xdg

# A system that already ran a session has KWin's overview bound to Meta+W
# in kglobalshortcutsrc, and the global shortcuts server keeps that binding
# even though the overview is no longer loaded: Panorama would then be
# registered without a key and Meta+W would do nothing. Release the key
# once, before the server starts: only when it is still the overview's own
# default and Panorama has no key yet.
if command -v kreadconfig6 >/dev/null 2>&1 && command -v kwriteconfig6 >/dev/null 2>&1; then
    panorama_overview="$(kreadconfig6 --file kglobalshortcutsrc --group kwin --key Overview 2>/dev/null)"
    panorama_entry="$(kreadconfig6 --file kglobalshortcutsrc --group kwin --key Panorama 2>/dev/null)"
    case "${panorama_overview}" in
        "Meta+W,"*)
            case "${panorama_entry}" in
                "" | ",none"* | ",Meta+W"*)
                    kwriteconfig6 --file kglobalshortcutsrc --group kwin --key Overview "none,Meta+W,Toggle Overview"
                    if [ -n "${panorama_entry}" ]; then
                        kwriteconfig6 --file kglobalshortcutsrc --group kwin --key Panorama --delete
                    fi
                    ;;
            esac
            ;;
    esac
    unset panorama_overview panorama_entry
fi
