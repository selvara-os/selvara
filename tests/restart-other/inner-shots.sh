#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away system image.
set -euo pipefail

# shellcheck disable=SC2046
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /tests/gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)
debs=()
for package in design shell artwork; do
    for deb in /packages/distro-"${package}"/"${DISTRO_ID}"-"${package}"_*.deb; do
        [[ -f "${deb}" && "${deb}" != *dbgsym* ]] && debs+=("${deb}")
    done
done
dpkg -i --force-depends --force-confnew "${debs[@]}" >/dev/null 2>&1
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_DATA_HOME=/tmp/home/.local/share XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
printf '{"screens":[{"width":1366,"height":768}]}\n' > /tmp/offscreen.json
export QT_QPA_PLATFORM="offscreen:configfile=/tmp/offscreen.json" QT_FORCE_STDERR_LOGGING=1
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls"

grab_env() {
    printf 'LD_PRELOAD=/tmp/grab-windows.so GRAB_WINDOWS=/raw/%s- GRAB_DELAY_MS=%s GRAB_QUIT=1' "$1" "$2"
}
log="/raw/log-${THEME}-${LANGCODE}.txt"
: > "${log}"

# The shell: the menu, the question, the question after a refusal.
for mode in menu confirm failed; do
    name="shell-${mode}-${THEME}-${LANGCODE}"
    # shellcheck disable=SC2046
    QML_IMPORT_PATH=/tests/restart-other/qml timeout 60 dbus-run-session -- env $(grab_env "${name}" 2500) \
        /build/qml-host /tests/restart-other/qml/ShellShot.qml "${mode}" systems=efi-0003:Windows > "/raw/${name}.txt" 2>&1 || true
done

# The login screen, with the helper answering one other system; then with
# none (the button must not be there).
helper="/usr/libexec/${DISTRO_ID}/other-system"
mkdir -p "$(dirname "${helper}")"
background="/usr/share/wallpapers/${DISTRO_ID}-grafite/contents/greeter_dark/1920x1080.jpg"
[[ "${THEME}" == light ]] && background="/usr/share/wallpapers/${DISTRO_ID}-grafite/contents/greeter/1920x1080.jpg"
printf '{"screens":[{"width":1280,"height":800}]}\n' > /tmp/offscreen-greeter.json
greeter() { # name output-of-the-helper argument...
    local name="$1" output="$2"
    shift 2
    # shellcheck disable=SC2016  # $1 belongs to the stand-in helper
    printf '#!/bin/sh\n[ "$1" = list ] && printf '"'"'%s'"'"'\nexit 0\n' "${output}" > "${helper}"
    chmod 755 "${helper}"
    # shellcheck disable=SC2046
    QT_QPA_PLATFORM="offscreen:configfile=/tmp/offscreen-greeter.json" timeout 60 dbus-run-session -- env $(grab_env "${name}" 4500) \
        /build/qml-host /tests/restart-other/qml/GreeterShot.qml "theme=/usr/share/sddm/themes/${DISTRO_ID}" \
        "background=${background}" "$@" > "/raw/${name}.txt" 2>&1 || true
}
greeter "greeter-${THEME}-${LANGCODE}" 'efi-0003\twindows\tWindows\n'
greeter "greeter-confirm-${THEME}-${LANGCODE}" 'efi-0003\twindows\tWindows\n' confirm
greeter "greeter-none-${THEME}-${LANGCODE}" ''
# Two systems, as in the virtual machine test (its clicks come from here).
greeter "greeter-two-confirm-${THEME}-${LANGCODE}" 'efi-0004\twindows\tWindows\nefi-0005\tmacos\tmacOS\n' confirm
grep -h -E 'qml|QML|TypeError|ReferenceError|is not defined|Binding loop' /raw/{shell,greeter}*-"${THEME}-${LANGCODE}".txt >> "${log}" || true
