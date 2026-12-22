#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Screenshots of the real system for the installer slideshow.
#
# Usage: capture.sh WORKDIR SCENE...
#   WORKDIR  a scratch folder; the raw pictures go to WORKDIR/raw
#   SCENE    a function scene_<name> of scenes.sh
#
# Runs on a computer with the system's packages installed. GRAB must name
# tests/gpu/grab-windows.cpp built as a shared library (it needs the Qt
# headers: build it in the build container). The session draws in software
# and every program saves its own windows, which compose.sh then lays out.
# Each scene gets its own nested, virtual KWin session inside bubblewrap: an empty home folder with
# invented files (sample-data.py), a made up user name, no network, no system
# bus, no sound devices and only the applications the system ships. Nothing of
# the computer's user is visible to it.
#
# DEBS (a space separated list of .deb files) are unpacked over the installed
# system, to take pictures of packages that are built but not installed.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${HERE}/../../../.." && pwd)"
# shellcheck source=/dev/null
. "${REPO}/branding.env"

(( $# >= 2 )) || { echo "usage: capture.sh WORKDIR SCENE..." >&2; exit 2; }
mkdir -p "$1"
WORK="$(cd "$1" && pwd)"
shift
mkdir -p "${WORK}/raw" "${WORK}/logs" "${WORK}/apps"
# The stand-in media player of the VM tests: invented music for the taskbar.
sed "s/@DISTRO_ID@/${DISTRO_ID}/g" "${REPO}/tests/vm/mpris-fake.py" > "${WORK}/mpris-fake.py"

if [[ ! -d "${WORK}/root" ]]; then
    mkdir -p "${WORK}/root"
    for deb in ${DEBS:-}; do
        dpkg-deb -x "${deb}" "${WORK}/root"
    done
    mkdir -p "${WORK}/root/usr/share"
fi

# Only what the system ships appears in menus and search.
for entry in /usr/share/applications/{"${DISTRO_ID}"-*,kcm_"${DISTRO_ID}"_*,org.kde.dolphin,Alacritty,org.kde.spectacle,thunderbird,vlc,org.kde.elisa,org.kde.partitionmanager}.desktop \
    "${WORK}/root/usr/share/applications/"*.desktop /usr/share/applications/kde-mimeapps.list; do
    [[ -f "${entry}" ]] && cp -f "${entry}" "${WORK}/apps/"
done
printf '%s\n' "root:x:0:0:root:/root:/bin/bash" "alex:x:$(id -u):$(id -g):Alex:/home/alex:/bin/bash" > "${WORK}/passwd"
printf '%s\n' "root:x:0:" "alex:x:$(id -g):" > "${WORK}/group"

for scene in "$@"; do
    rm -rf "${WORK:?}/home"
    mkdir -p "${WORK}/home/.config" "${WORK}/home/.local/share" "${WORK}/home/.cache"
    python3 -I "${HERE}/sample-data.py" "${WORK}/home" "${DISTRO_ID}"
    echo "== ${scene}"
    bwrap --die-with-parent --unshare-net --unshare-pid --unshare-uts --unshare-ipc \
        --hostname "${DISTRO_ID}" \
        --ro-bind / / --dev /dev --proc /proc \
        --tmpfs /home --tmpfs /root --tmpfs /run --tmpfs /tmp --tmpfs /var --tmpfs /mnt \
        --tmpfs /media --tmpfs /opt --tmpfs /srv --tmpfs /usr/local \
        --ro-bind "${WORK}/apps" /usr/share/applications \
        --ro-bind "${WORK}/passwd" /etc/passwd --ro-bind "${WORK}/group" /etc/group \
        --bind "${WORK}" "${WORK}" --ro-bind "${HERE}" "${WORK}/tools" \
        --bind "${WORK}/home" /home/alex --dir /run/user/"$(id -u)" --chmod 0700 /run/user/"$(id -u)" \
        --clearenv \
        --setenv PATH /usr/bin:/bin --setenv HOME /home/alex --setenv USER alex --setenv LOGNAME alex \
        --setenv XDG_RUNTIME_DIR /run/user/"$(id -u)" \
        --setenv WORK "${WORK}" --setenv ID "${DISTRO_ID}" --setenv SCENE "${scene}" \
        --setenv LANG en_US.UTF-8 --setenv GRAB "${GRAB:?set GRAB to the built tests/gpu/grab-windows.so}" \
        --chdir /home/alex \
        timeout 150 dbus-run-session -- bash "${WORK}/tools/session.sh" \
        > "${WORK}/logs/${scene}.log" 2>&1 || echo "scene ${scene}: failed, see ${WORK}/logs/${scene}.log"
done
