# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Sourced by the Plasma session start (startplasma) for every user, before
# kded starts (ADR-0941). In the @DISTRO_NAME@ session the shell owns the
# volume and mute keys (the "kmix" shortcut component), so Plasma's audio
# shortcut service, which answers the same keys and mutes every sound output
# at once, is switched off through a kded5rc in a folder put first in the
# configuration path. The stock Plasma X11 fallback session
# (DESKTOP_SESSION=@DISTRO_ID@-x11) has no such shell and keeps the service.
if [ "${DESKTOP_SESSION:-}" = @DISTRO_ID@ ]; then
    audio_keys_xdg=/usr/share/@DISTRO_ID@/audio/xdg
    if [ -d "${audio_keys_xdg}" ]; then
        case ":${XDG_CONFIG_DIRS:-/etc/xdg}:" in
            *":${audio_keys_xdg}:"*) ;;
            *) XDG_CONFIG_DIRS="${audio_keys_xdg}:${XDG_CONFIG_DIRS:-/etc/xdg}" ;;
        esac
        export XDG_CONFIG_DIRS
    fi
    unset audio_keys_xdg
fi
