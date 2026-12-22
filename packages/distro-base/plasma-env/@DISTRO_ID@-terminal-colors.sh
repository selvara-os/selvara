# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Sourced by the Plasma session start (startplasma) for every user, before
# any application runs (ADR-0443). Alacritty imports the colours of the
# current appearance from this file (/etc/xdg/alacritty/alacritty.toml),
# and it only notices changes to files that exist when it starts: the
# file is written here at every login, from the colour scheme in
# kdeglobals, and rewritten by the appearance switch while the session
# runs.
_tc_config="${XDG_CONFIG_HOME:-$HOME/.config}"
_tc_variant=dark
if grep -qs '^ColorScheme=@DISTRO_NAME@Light$' "$_tc_config/kdeglobals"; then
    _tc_variant=light
fi
_tc_file="$_tc_config/@DISTRO_ID@/alacritty-colors.toml"
# The same content as Appearance::writeTerminalColors: the colours, and an
# opaque window without blur at the animation level Minimal and with Reduce
# transparency on (@DISTRO_ID@rc, [Appearance]).
_tc_window=
if grep -qs '^AnimationLevel=Minimal$' "$_tc_config/@DISTRO_ID@rc" || grep -qs '^ReduceTransparency=true$' "$_tc_config/@DISTRO_ID@rc"; then
    _tc_window='[window]
opacity = 1.0
blur = false
'
fi
_tc_new="# Written by @DISTRO_NAME@: the terminal colours of the current appearance.
[general]
import = [\"/usr/share/@DISTRO_ID@/alacritty/$_tc_variant.toml\"]
$_tc_window"
if [ "$(cat "$_tc_file" 2>/dev/null)" != "$(printf '%s' "$_tc_new")" ]; then
    mkdir -p "$_tc_config/@DISTRO_ID@"
    printf '%s\n' "$_tc_new" | sed '${/^$/d}' > "$_tc_file"
fi
unset _tc_config _tc_variant _tc_file _tc_window _tc_new
