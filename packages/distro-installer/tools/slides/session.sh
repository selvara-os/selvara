#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The inside of one capture session (capture.sh): a virtual KWin, the shell,
# then the scene.
set -uo pipefail

R="${WORK}/root"
export XDG_CONFIG_HOME="${HOME}/.config" XDG_DATA_HOME="${HOME}/.local/share" XDG_CACHE_HOME="${HOME}/.cache"
export XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=KDE DESKTOP_SESSION="${ID}"
export KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_MENU_PREFIX=plasma- QT_QPA_PLATFORMTHEME=kde
export XDG_DATA_DIRS="${R}/usr/share:/usr/share"
export XDG_CONFIG_DIRS="/usr/share/${ID}/window-motion/xdg:/usr/share/${ID}/panorama/xdg:/etc/xdg"
export QML_IMPORT_PATH="${R}/usr/lib/x86_64-linux-gnu/qt6/qml"
export QT_PLUGIN_PATH="${R}/usr/lib/x86_64-linux-gnu/qt6/plugins"
export LD_LIBRARY_PATH="${R}/usr/lib/x86_64-linux-gnu"
# The shell's pictures are taken at 1280x720, one pixel per point: its panels
# do not open from the pointer with a scale factor. Applications are drawn at
# 1.5 for sharper pictures.
case "${SCENE}" in
    desktop|menu|control|music|search) SCALE=1 SCREEN=(1280 720) ;;
    *) SCALE=1.5 SCREEN=(1920 1080) ;;
esac
# Software rendering only: the session has no graphics device.
export KWIN_COMPOSE=Q LIBGL_ALWAYS_SOFTWARE=1 __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
export KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 QT_FORCE_STDERR_LOGGING=1

# The dark theme of a new user, the taskbar, and the sample location names.
cat > "${XDG_CONFIG_HOME}/kdeglobals" <<EOF
[General]
ColorScheme=SelvaraOSDark

[Icons]
Theme=WhiteSur-dark

[KDE]
widgetStyle=kvantum
EOF
cp "/usr/share/color-schemes/SelvaraOSDark.colors" /tmp/scheme.colors 2>/dev/null &&
    sed '/^\[General\]/,/^\[/{/^\[General\]/d}' /tmp/scheme.colors >> "${XDG_CONFIG_HOME}/kdeglobals"
cat > "${XDG_CONFIG_HOME}/${ID}rc" <<EOF
[Dock]
TaskbarLayout=true
EOF

pause() { read -rt "$1" <> <(:) || true; }
export PYTHONDONTWRITEBYTECODE=1
# shellcheck disable=SC2317 # used by scenes.sh
input() { timeout 40 python3 -I "${WORK}/tools/input.py" "$@"; }
# grab NAME DELAY_SECONDS COMMAND...: starts a program that saves each of its
# windows to raw/NAME-<n>.png after the delay (tests/gpu/grab-windows.cpp).
grab() {
    local name="$1" delay="$2"
    shift 2
    env LD_PRELOAD="${GRAB}" GRAB_WINDOWS="${WORK}/raw/${name}-" GRAB_DELAY_MS="$((delay * 1000))" \
        GRAB_TRUNCATED=1 QT_SCALE_FACTOR="${SCALE}" "$@" > "${WORK}/logs/${SCENE}-${name}.log" 2>&1 &
}
bin() { if [[ -x "${R}/usr/bin/$1" ]]; then echo "${R}/usr/bin/$1"; else echo "/usr/bin/$1"; fi; }
kwin_wayland --virtual --width "${SCREEN[0]}" --height "${SCREEN[1]}" --no-lockscreen --socket capture \
    > "${WORK}/logs/${SCENE}-kwin.log" 2>&1 &
KWIN=$!
for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/capture" ]] && break; pause 0.2; done
export WAYLAND_DISPLAY=capture QT_QPA_PLATFORM=wayland
dbus-update-activation-environment --all
pause 2
kbuildsycoca6 > /dev/null 2>&1

# shellcheck source=packages/distro-installer/tools/slides/scenes.sh
. "${WORK}/tools/scenes.sh"
"scene_${SCENE}"

kill "${KWIN}" 2>/dev/null
exit 0
