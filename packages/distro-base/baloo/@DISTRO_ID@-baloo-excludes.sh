#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
# Run once per user by kconf_update (ADR-0913). Baloo writes its list of
# excluded names into the user's own file, which then hides the system's
# defaults: the names the distribution leaves out are added to that list.
# Whatever the user excluded or removed otherwise stays as it is. A user
# without a list of their own gets the system's and needs nothing.
set -euo pipefail

file="${XDG_CONFIG_HOME:-${HOME}/.config}/baloofilerc"
[[ -f "${file}" ]] || exit 0
current="$(sed -n 's/^exclude filters=//p' "${file}" | head -n 1)"
[[ -n "${current}" ]] || exit 0
wanted="${current}"
for name in chroot site-packages dist-packages steamapps; do
    case ",${wanted}," in
        *",${name},"*) ;;
        *) wanted="${wanted},${name}" ;;
    esac
done
[[ "${wanted}" == "${current}" ]] && exit 0
kwriteconfig6 --file "${file}" --group General --key "exclude filters" -- "${wanted}"
