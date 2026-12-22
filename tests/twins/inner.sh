#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of run.sh that runs inside the throw-away image.
set -euo pipefail

# shellcheck disable=SC2046
g++ -O2 -shared -fPIC -std=c++20 -o /tmp/grab-windows.so /gpu/grab-windows.cpp \
    $(pkg-config --cflags --libs Qt6Quick Qt6Widgets Qt6Gui Qt6Core)

# The packages of this checkout, else the fallback ones (dpkg ignores the
# dependencies: the image has them).
for dir in distro-design distro-artwork distro-icons distro-fonts distro-twins distro-shell; do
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
[[ -f "/usr/share/${DISTRO_ID}/twins/twins.json" ]] || { echo "the list is not installed" >&2; exit 1; }

export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORMTHEME=kde
export KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6

# A fresh user for each run: the theme the way the session sets it.
new_user() {
    export HOME="/tmp/home-$1" XDG_CONFIG_HOME="/tmp/home-$1/.config" XDG_DATA_HOME="/tmp/home-$1/.local/share" XDG_RUNTIME_DIR=/tmp/xdg
    rm -rf "${HOME}"
    mkdir -p "${XDG_CONFIG_HOME}/Kvantum" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
    chmod 700 "${XDG_RUNTIME_DIR}"
    cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
    if [[ "${THEME}" == dark ]]; then
        printf '[Icons]\nTheme=WhiteSur-dark\n[KDE]\nwidgetStyle=kvantum\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
        printf '[General]\ntheme=%s-dark\n' "${DISTRO_NAME}" > "${XDG_CONFIG_HOME}/Kvantum/kvantum.kvconfig"
    else
        printf '[Icons]\nTheme=WhiteSur\n[KDE]\nwidgetStyle=kvantum\n' >> "${XDG_CONFIG_HOME}/kdeglobals"
        printf '[General]\ntheme=%s\n' "${DISTRO_NAME}" > "${XDG_CONFIG_HOME}/Kvantum/kvantum.kvconfig"
    fi
}

opener="${DISTRO_ID}-windows-app"

if [[ "${MODE}" == identify ]]; then
    new_user identify
    log="/shots/identify-log.txt"
    : > "${log}"
    failed=0
    while IFS=$'\t' read -r file want via; do
        got="$("${opener}" --identify "/programs/${file}" 2>/dev/null || true)"
        twin="${got#twin=}"; twin="${twin%% *}"
        gotvia=-
        [[ "${got}" == *"via=version"* ]] && gotvia=version
        [[ "${got}" == *"via=name"* ]] && gotvia=name
        if [[ "${twin}" == "${want}" && "${gotvia}" == "${via}" ]]; then
            echo "ok   ${file} -> ${twin} (${gotvia})" >> "${log}"
        else
            echo "FAIL ${file}: wanted ${want} (${via}), got '${got}'" >> "${log}"
            failed=$((failed + 1))
        fi
    done < /programs/expected.txt
    echo "files: $(wc -l < /programs/expected.txt), failed: ${failed}" >> "${log}"
    tail -1 "${log}"
    exit $(( failed > 0 ))
fi

# Pictures: the question of Twins, and what "Don't ask again" leaves.
prefix="/shots/twins"
run() {
    local scenario="$1"
    shift
    LD_PRELOAD=/tmp/grab-windows.so GRAB_WINDOWS="${prefix}-${scenario}-${THEME}-${LANGCODE}-" \
        GRAB_DELAY_MS=2500 GRAB_QUIT=1 GRAB_TEXTS=1 timeout 60 dbus-run-session -- "$@" 2>&1 \
        | grep -E 'grab-windows|QML|qml:|TypeError|ReferenceError|Binding loop|Could not|Cannot' | sed "s/^/${scenario}: /" >> "${prefix}-log-${THEME}-${LANGCODE}.txt" || true
}
: > "${prefix}-log-${THEME}-${LANGCODE}.txt"
mkdir -p /tmp/download
cp /programs/firefox.exe "/tmp/download/Firefox Setup 130.0.exe"

new_user offer
run offer "${opener}" "/tmp/download/Firefox Setup 130.0.exe"

# "Don't ask again" was ticked before: the older question follows, not the offer.
new_user dismissed
mkdir -p "${XDG_DATA_HOME}/${DISTRO_ID}"
echo firefox > "${XDG_DATA_HOME}/${DISTRO_ID}/twins-dismissed"
run dismissed "${opener}" "/tmp/download/Firefox Setup 130.0.exe"
