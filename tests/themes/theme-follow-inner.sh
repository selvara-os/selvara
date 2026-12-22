#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of theme-follow.sh that runs inside the throw-away image.
set -euo pipefail

if [[ -z "${OLD}" ]]; then
    dpkg -i --force-depends --force-confnew /packages/distro-design/"${DISTRO_ID}"-design_*_amd64.deb \
        /packages/distro-base/"${DISTRO_ID}"-desktop_*_all.deb >/dev/null 2>&1
fi

useradd --create-home tester 2>/dev/null || true
install -d -o tester /tmp/xdg
chmod 700 /tmp/xdg
chown tester /results
status=0
# The script below runs in the user's session bus: it expands there.
# shellcheck disable=SC2016
runuser -u tester -- env HOME=/home/tester XDG_RUNTIME_DIR=/tmp/xdg \
    QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=kde KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE \
    KDE_SESSION_VERSION=6 DISTRO_ID="${DISTRO_ID}" DISTRO_NAME="${DISTRO_NAME}" \
    dbus-run-session -- bash -c '
set -euo pipefail
cfg="${HOME}/.config"
mkdir -p "${cfg}"
# The session start writes the terminal colours file at every login.
[[ -r /etc/xdg/plasma-workspace/env/${DISTRO_ID}-terminal-colors.sh ]] \
    && . /etc/xdg/plasma-workspace/env/${DISTRO_ID}-terminal-colors.sh
appearance() { qml6 /tests/set-appearance.qml -- "$1" >/dev/null 2>&1; sleep 3; }
grab() {
    local name="$1"; shift
    env LD_PRELOAD=/usr/local/lib/grab-windows.so GRAB_WINDOWS="/results/${name}-" GRAB_SIZE=900x600 "$@" \
        >/dev/null 2>&1 &
}

appearance dark
printf "Notes\n\nSome text in the editor.\n" > "${HOME}/notes.txt"
# Two rounds of pictures: before the switch (at 6 s) and after it (at 20 s).
GRAB_DELAY_MS=6000 GRAB_COUNT=2 GRAB_INTERVAL_MS=14000 GRAB_QUIT=1 grab files dolphin "${HOME}"
GRAB_DELAY_MS=6000 GRAB_COUNT=2 GRAB_INTERVAL_MS=14000 GRAB_QUIT=1 grab editor "${DISTRO_ID}-text-editor" "${HOME}/notes.txt"
sleep 10
appearance light
sleep 16
GRAB_DELAY_MS=5000 GRAB_QUIT=1 grab files-new dolphin "${HOME}"
sleep 9
wait || true

out=/results/config.txt
check() {  # name, wanted, actual
    if [[ "$3" == "$2" ]]; then echo "ok   $1: $3" >> "${out}"; else echo "FAIL $1: \"$3\", wanted \"$2\"" >> "${out}"; fi
}
: > "${out}"
check "colour scheme" "${DISTRO_NAME}Light" "$(kreadconfig6 --file kdeglobals --group General --key ColorScheme)"
# The decoration follows the colour scheme by itself (ADR-0458).
check "window decoration" "org.${DISTRO_ID}.decoration" "$(kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key library)"
check "icon theme" "WhiteSur" "$(kreadconfig6 --file kdeglobals --group Icons --key Theme)"
check "widget style theme" "${DISTRO_NAME}" "$(kreadconfig6 --file "${cfg}/Kvantum/kvantum.kvconfig" --group General --key theme)"
check "terminal colours" "import = [\"/usr/share/${DISTRO_ID}/alacritty/light.toml\"]" \
    "$(sed -n 3p "${cfg}/${DISTRO_ID}/alacritty-colors.toml" 2>/dev/null)"
# The Terminal (kitty, ADR-0942) reads the appearance itself, at every start
# and reload, with this program.
check "terminal (kitty) colours" "include /usr/share/${DISTRO_ID}/kitty/light.conf" \
    "$(XDG_CONFIG_HOME="${cfg}" python3 -I "/usr/libexec/${DISTRO_ID}/kitty-appearance.py" 2>/dev/null | head -n 1)"
check "terminal reads the colours" "yes" \
    "$(grep -qs "~/.config/${DISTRO_ID}/alacritty-colors.toml" /etc/xdg/alacritty/alacritty.toml && echo yes || echo no)"
' || status=$?
# The pictures belong to the user who runs the test, outside the container.
chown -R root:root /results
exit "${status}"
