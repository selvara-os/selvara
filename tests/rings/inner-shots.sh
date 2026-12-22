#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

# shellcheck disable=SC2046
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)

for dir in distro-design distro-artwork distro-icons distro-fonts distro-settings distro-rings; do
    for root in /packages /fallback; do
        debs=()
        for deb in "${root}/${dir}"/*.deb; do
            [[ -e "${deb}" && "${deb}" != *dbgsym* ]] && debs+=("${deb}")
        done
        if (( ${#debs[@]} > 0 )); then
            dpkg -i --force-depends --force-confnew "${debs[@]}" >/dev/null 2>&1 || true
            break
        fi
    done
done

# A stand-in for the root helper and pkexec: the pictures need answers,
# never a ring.
mkdir -p "/usr/libexec/${DISTRO_ID}"
printf '#!/bin/sh\nexit 0\n' > "/usr/libexec/${DISTRO_ID}/rings"
chmod +x "/usr/libexec/${DISTRO_ID}/rings"
command -v pkexec >/dev/null || { printf '#!/bin/sh\nexec "$@"\n' > /usr/bin/pkexec; chmod +x /usr/bin/pkexec; }

# Sample rings: a week of an ordinary computer.
run_dir="/run/${DISTRO_ID}/rings"
sample() {
    local attention="$1" now
    now=$(date -d '2026-11-15 10:30' +%s)
    rm -rf "${run_dir}"
    mkdir -p "${run_dir}/changes"
    {
        printf 'ring-20261108-091200\t%s\tupdate\t0\t1\t\t\n' $((now - 7 * 86400))
        printf 'ring-20261109-183000\t%s\tapps\t0\t1\t\t\n' $((now - 6 * 86400 + 30000))
        printf 'ring-20261111-120500\t%s\tmanual\t0\t1\t\tBefore trying the new printer\n' $((now - 4 * 86400))
        printf 'ring-20261112-201000\t%s\tdriver\t0\t1\t\tnvidia\n' $((now - 3 * 86400 + 30000))
        printf 'ring-20261113-084500\t%s\tapps\t0\t1\t\t\n' $((now - 2 * 86400))
        printf 'ring-20261114-221500\t%s\tupdate\t1\t1\t\t\n' $((now - 43000))
        printf 'ring-20261115-101000\t%s\tmanual\t0\t1\t\tBefore the school project\n' $((now - 1200))
    } > "${run_dir}/list"
    printf 'supported=1\nautomatic=on\nlimit=%s\nfree=10\ncount=7\noldest=ring-20261108-091200\nprotected=ring-20261114-221500\npending=\nbooted=\navailable=48318382080\nsize=255013683200\nattention=%s\n' \
        "$([[ "${attention}" == count ]] && echo 5 || echo 10)" "${attention}" > "${run_dir}/status"
    printf 'against\tnow\n' > "${run_dir}/changes/ring-20261115-101000"
    {
        printf 'against\tring-20261115-101000\n'
        for p in libc6 linux-image-amd64 firefox-esr libgtk-3-0 mesa-vulkan-drivers systemd openssl tzdata; do
            printf 'updated\t%s\t1.0\t1.1\n' "${p}"
        done
        printf 'added\tkrita\t5.2\nadded\tlibkf5-krita\t5.2\napp-added\torg.kde.krita.desktop\t\tKrita\napp-added\torg.kde.krita.desktop\tit\tKrita\n'
        printf 'removed\tgnome-mines\t1\napp-removed\torg.gnome.Mines.desktop\t\tMines\napp-removed\torg.gnome.Mines.desktop\tit\tMine\n'
        printf 'setting-changed\t/etc/default/grub\nsetting-added\t/etc/cups/printers.conf\n'
    } > "${run_dir}/changes/ring-20261114-221500"
}

export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORMTHEME=kde
export KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6
export QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls"

new_user() {
    export HOME="/tmp/home-$1" XDG_CONFIG_HOME="/tmp/home-$1/.config" XDG_DATA_HOME="/tmp/home-$1/.local/share" XDG_RUNTIME_DIR=/tmp/xdg
    rm -rf "${HOME}"
    mkdir -p "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
    chmod 700 "${XDG_RUNTIME_DIR}"
    cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
    if [[ "${THEME}" == dark ]]; then
        printf '[Icons]\nTheme=WhiteSur-dark\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
    else
        printf '[Icons]\nTheme=WhiteSur\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
    fi
}

log="/shots/log-${THEME}-${LANGCODE}.txt"
: > "${log}"
run() {
    local scenario="$1" prefix="$2"
    shift 2
    local envs=()
    while [[ "$1" != -- ]]; do envs+=("$1"); shift; done
    shift
    env "${envs[@]}" LD_PRELOAD=/tmp/grab-windows.so GRAB_WINDOWS="/shots/${prefix}-${THEME}-${LANGCODE}-" \
        GRAB_DELAY_MS=5000 GRAB_QUIT=1 GRAB_TRUNCATED=1 timeout 90 dbus-run-session -- "$@" 2>&1 \
        | grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop|Could not|Cannot' | sed "s/^/${scenario}: /" >> "${log}" || true
}

sample none
new_user app
run app app GRAB_SIZE=1040x700 -- "${DISTRO_ID}-rings"
new_user settings
run settings settings GRAB_SIZE=1100x760 -- "${DISTRO_ID}-settings" "kcm_${DISTRO_ID}_rings"
sample count
new_user attention
run attention attention GRAB_SIZE=1040x760 -- "${DISTRO_ID}-rings"
rm -rf "${run_dir}"
mkdir -p "${run_dir}"
printf 'supported=1\nautomatic=on\nlimit=10\nfree=10\ncount=0\nattention=none\n' > "${run_dir}/status"
: > "${run_dir}/list"
new_user empty
run empty empty GRAB_SIZE=1040x700 -- "${DISTRO_ID}-rings"
