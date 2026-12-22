#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of shots.sh that runs inside the throw-away system image.
set -euo pipefail

# The design package (the module the QML imports), its artwork, icons and
# fonts: of this checkout, else the fallback ones (dpkg ignores the
# dependencies: the image has them).
for dir in distro-design distro-artwork distro-icons distro-fonts; do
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

export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORMTHEME=kde
export KDE_FULL_SESSION=true XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_DATA_HOME=/tmp/home/.local/share XDG_RUNTIME_DIR=/tmp/xdg
export XDG_DATA_DIRS="/stage:/usr/local/share:/usr/share"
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

shot() {
    timeout 60 dbus-run-session -- /stage/whisper-shots /stage/qml "${DISTRO_ID}-shell" "$1" "$2" 2>&1 \
        | grep -E 'QML|qml:|TypeError|ReferenceError|Binding loop|Could not|Cannot|module .* is not installed|Error' || true
}

if [[ "${MODE}" == keys || "${MODE}" == wheel ]]; then
    timeout 60 dbus-run-session -- /stage/whisper-shots /stage/qml "${DISTRO_ID}-shell" "${MODE}" /dev/null 2>&1
    exit 0
fi

: > "/shots/log-${THEME}-${LANGCODE}.txt"
for scene in level menu menu-muted; do
    shot "${scene}" "/shots/${scene}-${THEME}-${LANGCODE}.png" >> "/shots/log-${THEME}-${LANGCODE}.txt"
done
cat "/shots/log-${THEME}-${LANGCODE}.txt"
