#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

# The grabbing preload of this checkout, with the item listing.
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)
dpkg -i --force-depends --force-confnew /packages/distro-artwork/*_all.deb \
    /packages/distro-design/"${DISTRO_ID}"-design_*_amd64.deb \
    /packages/distro-settings/"${DISTRO_ID}"-settings_*_amd64.deb >/dev/null 2>&1
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
printf '{"screens":[{"width":%s,"height":%s}]}\n' "${SIZE%x*}" "${SIZE#*x}" > /tmp/offscreen.json
export QT_QPA_PLATFORM=offscreen:configfile=/tmp/offscreen.json QT_FORCE_STDERR_LOGGING=1
# What the session sets for every Qt Quick application (ADR-0350).
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls"
log="/shots/log-${THEME}-${LANGCODE}-${SIZE}.txt"
: > "${log}"
for page in ${PAGES}; do
    env ${WINDOW:+GRAB_SIZE=${WINDOW}} LD_PRELOAD=/tmp/grab-windows.so GRAB_ITEMS=settingsColumn,scrollHint GRAB_WINDOWS="/shots/${page}-${THEME}-${LANGCODE}-${SIZE}-" \
        GRAB_DELAY_MS=4000 GRAB_QUIT=1 GRAB_TRUNCATED=1 \
        timeout 90 dbus-run-session -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_${page}" 2>&1 \
        | grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop' | sed "s/^/${page}: /" >> "${log}" || true
done
