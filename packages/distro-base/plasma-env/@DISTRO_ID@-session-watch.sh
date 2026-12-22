# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# Installed by @DISTRO_ID@-desktop (ADR-0209, Nightly 2): the emergency
# fallback for a Wayland session that cannot start. Sourced by startplasma
# before KWin starts. Each Wayland start of the @DISTRO_NAME@ session notes
# this boot here; graphics-check, which runs once the desktop is up,
# removes the note. When the note of an earlier start in this same boot is
# still there, that start ended before the desktop appeared (KWin could not
# run on this graphics card): the login screen then starts the
# compatibility mode from the next login (graphics-session), and this start
# goes on as usual.
if [ "${XDG_SESSION_TYPE:-}" = wayland ] && [ "${DESKTOP_SESSION:-}" = @DISTRO_ID@ ]; then
    _watch_dir="${XDG_STATE_HOME:-${HOME}/.local/state}/@DISTRO_ID@"
    _watch_boot="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    if mkdir -p "${_watch_dir}" 2>/dev/null; then
        if [ -n "${_watch_boot}" ] && [ "$(cat "${_watch_dir}/wayland-start" 2>/dev/null)" = "${_watch_boot}" ]; then
            pkexec /usr/libexec/@DISTRO_ID@/graphics-session emergency wayland-failed >/dev/null 2>&1 &
        fi
        printf '%s\n' "${_watch_boot}" > "${_watch_dir}/wayland-start" 2>/dev/null
    fi
    unset _watch_dir _watch_boot
fi
