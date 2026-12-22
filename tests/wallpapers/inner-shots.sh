#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

dpkg -i --force-depends --force-confnew /packages/distro-artwork/*_all.deb \
    /packages/distro-settings/"${DISTRO_ID}"-settings_*_amd64.deb >/dev/null 2>&1
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
printf '{"screens":[{"width":%s,"height":%s}]}\n' "${SIZE%x*}" "${SIZE#*x}" > /tmp/offscreen.json
export QT_QPA_PLATFORM=offscreen:configfile=/tmp/offscreen.json QT_FORCE_STDERR_LOGGING=1
env LD_PRELOAD=/usr/local/lib/grab-windows.so GRAB_WINDOWS="/shots/${PAGE#kcm_"${DISTRO_ID}"_}-${THEME}-${LANGCODE}-" GRAB_DELAY_MS=4000 \
    GRAB_SIZE="${SIZE}" GRAB_QUIT=1 GRAB_TRUNCATED=1 \
    timeout 90 dbus-run-session -- "${DISTRO_ID}-settings" "${PAGE}" 2>&1 \
    | grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop' || true
