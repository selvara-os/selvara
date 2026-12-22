#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away system image.
set -euo pipefail

# shellcheck disable=SC2046
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)
debs=()
for package in design shell settings; do
    for deb in /packages/distro-"${package}"/"${DISTRO_ID}"-"${package}"_*_amd64.deb; do
        [[ -f "${deb}" ]] && debs+=("${deb}")
    done
done
dpkg -i --force-depends --force-confnew "${debs[@]}" >/dev/null 2>&1
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_DATA_HOME=/tmp/home/.local/share XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
printf '{"screens":[{"width":1366,"height":768}]}\n' > /tmp/offscreen.json
export QT_QPA_PLATFORM="offscreen:configfile=/tmp/offscreen.json" QT_FORCE_STDERR_LOGGING=1 QML_IMPORT_PATH=/tests/qml
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls"
export QML_XHR_ALLOW_FILE_READ=1

# Stand-in actions of the features that do not exist yet, for the "full"
# pictures only.
mkdir -p /tmp/catalogue-full
cp /catalogue/*.action /tmp/catalogue-full/
stand_in() {
    printf '[Action]\nName=%s\nIcon=%s\nExec=true\nOrder=%s\n' "$2" "$3" "$4" > "/tmp/catalogue-full/$1.action"
}
stand_in leaf "Add Leaf" bookmark-new-symbolic 10
stand_in shelf "Add to Shelf" go-down-symbolic 20
stand_in undo "Undo" edit-undo-symbolic 30
stand_in grove "New Grove" list-add-symbolic 60
stand_in switch "Switch Grove" view-grid-symbolic 70
stand_in ring "New Ring" media-record-symbolic 80
mkdir -p "${XDG_CONFIG_HOME}"
printf '[Actions]\nHidden=switch,ring\n' > /tmp/rc-full

# The environment that makes a program save its windows (grab-windows.cpp).
grab_env() {
    printf 'LD_PRELOAD=/tmp/grab-windows.so GRAB_WINDOWS=/shots/raw-%s- GRAB_DELAY_MS=4000 GRAB_QUIT=1' "$1"
}
log="/shots/log-${THEME}-${LANGCODE}.txt"
: > "${log}"
filter() {
    grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop|is not defined|KSI' | sed "s/^/$1: /" >> "${log}" || true
}

# The menu.
name="menu-${THEME}-${LANGCODE}"
# shellcheck disable=SC2046
timeout 90 dbus-run-session -- env $(grab_env "${name}") /build/qml-host /tests/qml/MenuShot.qml 2>&1 | filter "${name}"
if [[ "${LANGCODE}" == en ]]; then
    name="menu-full-${THEME}-en"
    # shellcheck disable=SC2046
    timeout 90 dbus-run-session -- env $(grab_env "${name}") /build/qml-host /tests/qml/MenuShot.qml full 2>&1 | filter "${name}"
fi

