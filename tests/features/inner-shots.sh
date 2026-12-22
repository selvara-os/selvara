#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away image.
set -euo pipefail

dpkg -i --force-depends --force-confnew /packages/distro-features/*_all.deb \
    /packages/distro-welcome/selvara-welcome_*_amd64.deb \
    /packages/distro-installer/selvara-installer_*_amd64.deb >/dev/null 2>&1
# FEATURES_READY=1 (or on) offers every pending setting too, to see how the pages
# look once their features exist (the real list marks them pending).
if [[ -n "${FEATURES_READY:-}" ]]; then
    sed -i 's/"status": "pending"/"status": "ready"/' /usr/share/selvara/features/manifest.json
fi
# Test videos stand in for the real ones.
cp /testvideos/*.mp4 /usr/share/selvara/features/videos/ 2>/dev/null || true

export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
if [[ "${MODE}" == slides ]]; then
    # The installer always runs with the dark colour scheme of the
    # artwork package, as its launcher sets it up.
    export QT_QPA_PLATFORMTHEME=kde KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE \
        XDG_CONFIG_DIRS=/usr/share/selvara/dark-xdg:/etc/xdg
else
    cp "/usr/share/color-schemes/${SCHEME}.colors" "${XDG_CONFIG_HOME}/kdeglobals"
fi
# FEATURES_READY=on also turns the switches on, to see the choices that
# wait for them.
if [[ "${FEATURES_READY:-}" == on ]]; then
    printf '[Rings]\nHomeSnapshots=true\n' > "${XDG_CONFIG_HOME}/selvararc"
fi
# The offscreen screen is as large as the window to test, so the full-screen
# Welcome window has that size.
printf '{"screens":[{"width":%s,"height":%s}]}\n' "${SIZE%x*}" "${SIZE#*x}" > /tmp/offscreen.json
export QT_QPA_PLATFORM=offscreen:configfile=/tmp/offscreen.json QT_FORCE_STDERR_LOGGING=1
read -r -a args <<<"${ARGS}"

grab() {
    local prefix="$1" delay="$2"
    shift 2
    env LD_PRELOAD=/usr/local/lib/grab-windows.so GRAB_WINDOWS="/shots/${prefix}-" GRAB_DELAY_MS="${delay}" \
        GRAB_SIZE="${SIZE}" GRAB_QUIT=1 GRAB_TRUNCATED=1 "$@" 2>&1 | grep -E 'grab-windows: TRUNCATED|QML|qml:|TypeError|ReferenceError|Binding loop' | grep -v 'cannot be played: Could not open file' || true
}

case "${MODE}" in
    pages)
        timeout 60 dbus-run-session -- selvara-welcome --list-pages
        ;;
    slide-ids)
        QML_IMPORT_PATH=/tests/slideshow/stubs timeout 60 qml6 --apptype widget /tests/slideshow/harness.qml list 2>&1 \
            | sed -n 's/^qml: SLIDE //p'
        ;;
    welcome)
        for page in "${args[@]}"; do
            printf -v number '%02d' "${page}"
            grab "welcome-${THEME}-${LANGCODE}-${SIZE}-p${number}" 3000 \
                timeout 60 dbus-run-session -- selvara-welcome --page "${page}"
        done
        ;;
    slides)
        if [[ ${#args[@]} -eq 0 ]]; then
            QML_IMPORT_PATH=/tests/slideshow/stubs timeout 60 qml6 --apptype widget /tests/slideshow/harness.qml list 2>&1 \
                | sed -n 's/^qml: SLIDE //p' > /shots/slides.txt
            mapfile -t args < <(seq 1 "$(wc -l < /shots/slides.txt)")
        fi
        for index in "${args[@]}"; do
            printf -v number '%02d' "${index}"
            grab "slide-${THEME}-${LANGCODE}-${SIZE}-s${number}" 2500 \
                env QML_IMPORT_PATH=/tests/slideshow/stubs timeout 60 qml6 --apptype widget /tests/slideshow/harness.qml "${index}"
        done
        ;;
esac
