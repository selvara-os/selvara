#!/bin/sh
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Adapts the installed WhiteSur themes for @DISTRO_NAME@ (ADR-0132).
# Usage: adapt-themes.sh THEMES_DIR LOGO_ICON_NAME
set -eu

themes="$1"
logo="$2"

# The Apple logo appears only in start-here* (and its aliases start-here-kde*
# and xfce4-whiskermenu*) and folder-apple*. The start-here icons become
# links to the @DISTRO_NAME@ logo of the hicolor theme (@DISTRO_ID@-artwork),
# the monochrome one for symbolic icons; folder-apple goes.
find "$themes" \( -name 'folder-apple*' \) -exec rm -f {} +
find "$themes" \( -name 'start-here*' -o -name 'xfce4-whiskermenu*' \) | while read -r icon; do
    case "$icon" in
        *symbolic*) target="../../../hicolor/scalable/apps/${logo}-symbolic.svg" ;;
        *) target="../../../hicolor/scalable/apps/${logo}.svg" ;;
    esac
    rm -f "$icon"
    ln -s "$target" "${icon%.*}.svg"
done

# WhiteSur draws its generic keyring, and with it every password icon
# (dialog-password among them), as the 1Password product logo. The keyring
# becomes a link to the padlock of Papirus; 1Password keeps its own icon.
find "$themes" -path '*/scalable/*' -name 'keyring-manager.svg' -type f | while read -r icon; do
    product="$(dirname "$icon")/1password.svg"
    if [ -L "$product" ]; then
        rm -f "$product"
        mv "$icon" "$product"
    else
        rm -f "$icon"
    fi
    ln -s ../../../Papirus/48x48/apps/preferences-desktop-user-password.svg "$icon"
done

# Icons the theme lacks come from the matching Papirus variant, then from
# WhiteSur itself (the dark and light variants have no file-type icons of
# their own), then from Papirus. Never from Breeze, which the system does
# not ship (ADR-0350): tests/themes/icon-audit.py lists what is left.
set_inherits() {
    sed -i "s/^Inherits=.*/Inherits=$2/" "$themes/$1/index.theme"
}
set_inherits WhiteSur Papirus,hicolor
set_inherits WhiteSur-light Papirus-Light,WhiteSur,Papirus,hicolor
set_inherits WhiteSur-dark Papirus-Dark,WhiteSur,Papirus,hicolor

# Generic names KDE applications ask for that WhiteSur draws under another
# name (tests/themes/icon-audit.py): links next to the drawn icon, in every
# size and variant, so nothing falls back to Breeze's built-in copy.
alias_icon() {
    find "$themes" -name "$2.svg" | while read -r icon; do
        link="$(dirname "$icon")/$1.svg"
        [ -e "$link" ] || ln -s "$2.svg" "$link"
    done
}
alias_icon applications-network applications-internet
alias_icon author user-identity
alias_icon media-default-track audio-x-generic
alias_icon open-link insert-link
alias_icon open-link-symbolic insert-link-symbolic
alias_icon mobile-close-app window-close
alias_icon mobile-task-switcher view-grid
alias_icon spinbox-decrease list-remove
alias_icon spinbox-increase list-add
alias_icon value-decrease list-remove
alias_icon value-increase list-add
alias_icon sharedlib application-x-sharedlib
alias_icon transport-mode-flight airplane-mode-symbolic
