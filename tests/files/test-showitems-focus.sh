#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# "Show in folder" must bring the window of Selvara Files to the front
# (ADR-0943). Runs in a throw-away session: its own virtual KWin, D-Bus
# session (nothing starts on demand) and XDG folders, never the session of
# whoever runs this. Selvara Files is the installed program (or the one in
# FILES_ROOT, an unpacked package) and a small client
# (tests/files/showitems-client.cpp) stands in for Firefox: it opens a window,
# waits for it to be the active one, and asks for a file to be shown.
#
# Scenarios (SCENARIOS, default all):
#   window-empty   a Files window is open next to the daemon (the service
#                  Files has when started on demand), ShowItems comes with
#                  no token
#   owner-empty    no daemon: the open Files window owns the service, as in
#                  a session where Files was started by hand first
#   owner-token    the same, with a token
#   window-token   the same, with a token of the client's window
#   winportal-portal  a Files window is open next to the daemon; the client
#                  calls the portal's OpenURI.OpenDirectory with no options,
#                  as Firefox's Downloads panel does, and the portal (the
#                  only service started, with no backend) calls Files
#   none-empty     no Files window, only the daemon; empty startup id
#   none-token     the same, with a token
# The program prints the windows that were active, in order, and passes when
# the last one before the end is the Files window (the program of the client
# stays open, so the focus cannot fall back to Files by itself). Without the script of FRONT=1 the scenarios with an
# empty token and a Files window already open fail: that is the bug.
#
# Usage: test-showitems-focus.sh [OUT]   (default out/test-showitems)
# Needs: kwin_wayland, qdbus6 and the built client (CLIENT, default
# OUT/showitems-client; compile showitems-client.cpp in the build container
# with qt6-base-dev, libkf6windowsystem-dev and libei-dev, link with
# -lKF6WindowSystem -lei; libei.so.1 goes next to the client).
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${1:-${repo}/out/test-showitems}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
CLIENT="${CLIENT:-${OUT}/showitems-client}"
FILES_ROOT="${FILES_ROOT:-}"
SCENARIOS="${SCENARIOS:-window-empty window-token owner-empty owner-token winportal-portal none-empty none-token}"
# FSP_LEVEL: KWin's focus stealing prevention level of the session (0 none,
# 1 low is the default, 2 medium, 3 high, 4 extreme).
# FRONT=1: the KWin script of the distribution that brings Files to the front
# (packages/distro-base/kwin/files-front).
FSP_LEVEL="${FSP_LEVEL:-}"
FRONT="${FRONT:-}"
[[ -x "${CLIENT}" ]] || { echo "no client at ${CLIENT}"; exit 2; }

failures=0
mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1)
dolphin=/usr/bin/dolphin
extra=()
if [[ -n "${FILES_ROOT}" ]]; then
    multiarch="$(gcc -print-multiarch)"
    dolphin="${FILES_ROOT}/usr/bin/dolphin"
    extra=(LD_LIBRARY_PATH="${FILES_ROOT}/usr/lib/${multiarch}" QT_PLUGIN_PATH="${FILES_ROOT}/usr/lib/${multiarch}/qt6/plugins")
fi

run() { # name
    local end name="$1" mode="${1#*-}" kind="${1%%-*}" home runtime result
    home="$(mktemp -d "${OUT}/home.XXXXXX")"
    mkdir -p "${home}"/{config,cache,data,state,files/folder}
    echo "one" > "${home}/files/folder/target.txt"
    echo "two" > "${home}/files/folder/other.txt"
    if [[ -n "${FSP_LEVEL}" ]]; then
        printf '[Windows]\nFocusStealingPreventionLevel=%s\n' "${FSP_LEVEL}" > "${home}/config/kwinrc"
    fi
    if [[ -n "${FRONT}" ]]; then
        local package="${home}/data/kwin/scripts/selvara_files_front"
        mkdir -p "${package}"
        cp -r "${repo}/packages/distro-base/kwin/files-front/." "${package}/"
        sed -i -e 's/@DISTRO_ID@/selvara/g' -e 's/@DISTRO_MAINTAINER_NAME@/Test/g' -e 's/@DISTRO_MAINTAINER_EMAIL@/test@example.org/g' "${package}/metadata.json" "${package}/contents/code/main.js"
    fi
    runtime="$(mktemp -d "/run/user/$(id -u)/si.XXXXXX")"
    result="${OUT}/${name}"
    mkdir -p "${result}" "${result}/portal-dir"
    # The portal gets one backend declared so that OpenURI is exported; nothing
    # can start it, and OpenDirectory does not ask it anything.
    printf '[portal]\nDBusName=org.freedesktop.impl.portal.desktop.kde\nInterfaces=org.freedesktop.impl.portal.AppChooser\nUseIn=KDE\n' > "${result}/portal-dir/kde.portal"
    # shellcheck disable=SC2016 # expanded by the shell of the session
    env -i HOME="${home}" PATH=/usr/bin:/bin LANG=C.UTF-8 \
        XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${home}/config" XDG_CACHE_HOME="${home}/cache" \
        XDG_DATA_HOME="${home}/data" XDG_STATE_HOME="${home}/state" \
        XDG_DATA_DIRS="${FILES_ROOT:+${FILES_ROOT}/usr/share:}/usr/share" \
        XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 KDE_FULL_SESSION=true QT_QPA_PLATFORMTHEME=kde \
        KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 QT_LOGGING_RULES="kwin_scripting.debug=true;js.debug=true" \
        "${mesa[@]}" ${extra[@]+"${extra[@]}"} \
        dbus-run-session --config-file="${repo}/tests/files/quicklook-inwindow-bus.conf" -- bash -c '
            set -u
            portal=""
            out="$1" kind="$2" mode="$3" client="$4" dolphin="$5" files="$6" js="$7"
            kwin_wayland --virtual --no-lockscreen --socket si --width 1280 --height 720 > "${out}/kwin.log" 2>&1 &
            kwin=$!
            for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/si" ]] && break; sleep 0.2; done
            sleep 2
            export WAYLAND_DISPLAY=si QT_QPA_PLATFORM=wayland
            qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "${js}" siactive > "${out}/script-id" 2>&1
            qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start > /dev/null 2>&1
            "${dolphin}" --daemon > "${out}/daemon.log" 2>&1 &
            daemon=$!
            sleep 3
            if [[ "${kind}" == owner ]]; then
                kill "${daemon}" 2> /dev/null
                sleep 1
            fi
            if [[ "${mode}" == portal* ]]; then
                XDG_DESKTOP_PORTAL_DIR="${out}/portal-dir" /usr/libexec/xdg-desktop-portal > "${out}/portal.log" 2>&1 &
                portal=$!
                sleep 2
            fi
            if [[ "${kind}" == window || "${kind}" == winportal || "${kind}" == owner ]]; then
                "${dolphin}" --new-window "${files}/folder" > "${out}/files.log" 2>&1 &
                sleep 8
                # The user worked in the Files window before.
                LD_LIBRARY_PATH="$(dirname "${client}")" "${client}" click "${files}/folder/target.txt" > /dev/null 2>&1
                sleep 2
            fi
            LD_LIBRARY_PATH="$(dirname "${client}")" "${client}" "${mode}" "${files}/folder/target.txt" 3000 > "${out}/client.log" 2>&1 &
            client_pid=$!
            sleep 7
            # The token the program that Files started was given.
            for pid in $(pgrep -u "$(id -u)" -f "(^|/)dolphin --new-window --select"); do
                echo "newwindow: $(tr "\0" "\n" < "/proc/${pid}/environ" | grep "^XDG_ACTIVATION_TOKEN=" || echo "XDG_ACTIVATION_TOKEN not set")" >> "${out}/client.log"
            done
            sleep 7
            echo "SI-END $(date +%s%3N)" > "${out}/end"
            sleep 1
            kill "${client_pid}" "${daemon}" ${portal:+"${portal}"} 2> /dev/null
            pkill -u "$(id -u)" -f "${dolphin} --new-window" 2> /dev/null
            sleep 1
            kill "${kwin}"
            wait "${kwin}" 2> /dev/null
            true' _ "${result}" "${kind}" "${mode}" "${CLIENT}" "${dolphin}" "${home}/files" "${repo}/tests/files/showitems-active.js" || true
    find "${runtime}" -delete 2> /dev/null || echo "left behind: ${runtime}"
    echo "== ${name}"
    grep -h "^client:\|^newwindow:" "${result}/client.log" || true
    grep -h "SI-ACTIVE" "${result}/kwin.log" | sed 's/.*SI-ACTIVE/  active:/' || true
    local last
    end="$(sed 's/SI-END //' "${result}/end")"
    last="$(grep -h "SI-ACTIVE" "${result}/kwin.log" | awk -v end="${end}" '$3 < end' | tail -n 1 || true)"
    if [[ "${last}" == *target.txt* || "${last}" == *folder* ]]; then
        echo "ok   ${name}: the Files window is the active one at the end"
    else
        echo "FAIL ${name}: the last active window is not Files"
        failures=$((failures + 1))
    fi
}

for scenario in ${SCENARIOS}; do
    run "${scenario}"
done
((failures == 0)) || { echo "${failures} scenario(s) failed"; exit 1; }
echo "all scenarios passed"
