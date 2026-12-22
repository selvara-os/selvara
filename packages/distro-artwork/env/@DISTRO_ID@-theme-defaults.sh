# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Installed by @DISTRO_ID@-artwork (ADR-0133). Sourced by startplasma before
# it prepares the session. startplasma copies the defaults of the global
# theme into ~/.config/kdedefaults only when the theme's name changes; when
# an update changes the defaults of the @DISTRO_NAME@ global themes, this
# makes it copy them again. The user's own settings are not touched.
_lnf_sum="$(cat /usr/share/plasma/look-and-feel/org.@DISTRO_ID@.*/contents/defaults 2>/dev/null | sha256sum | cut -d' ' -f1)"
_lnf_dir="${XDG_CONFIG_HOME:-$HOME/.config}/kdedefaults"
if [ -n "$_lnf_sum" ] && [ "$(cat "$_lnf_dir/@DISTRO_ID@-defaults" 2>/dev/null)" != "$_lnf_sum" ]; then
    rm -f "$_lnf_dir/package"
    mkdir -p "$_lnf_dir"
    printf '%s\n' "$_lnf_sum" > "$_lnf_dir/@DISTRO_ID@-defaults"
fi
unset _lnf_sum _lnf_dir
