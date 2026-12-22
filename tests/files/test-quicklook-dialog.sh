#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Quick Look in open and save dialogs, with the built packages and no virtual
# machine. The .debs are unpacked (nothing is installed) and everything runs in
# a throw-away session: its own virtual KWin, D-Bus session and XDG folders,
# never the session or the portal of whoever runs this. Real pointer and key
# input drives a file dialog in icon and list view, a save dialog, typing, and
# the desktop portal's own dialog.
#
# Usage: test-quicklook-dialog.sh [OUT]   (default out/test-ql/dialog)
#
# Needs out/packages/{distro-quicklook,distro-design} (QUICKLOOK_DEB and
# DESIGN_DEB name others), kwin_wayland, kdialog, spectacle, ImageMagick and
# xdg-desktop-portal-kde. Pictures are saved only where the private KWin can
# take them (it needs its OpenGL compositing).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${1:-${OUT_DIR}/test-ql/dialog}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
WORK="$(mktemp -d "${OUT}/work.XXXXXX")"
multiarch="$(gcc -print-multiarch)"
portal="/usr/lib/${multiarch}/libexec/xdg-desktop-portal-kde"

unpack() {
    local dir="$1" pattern="$2" deb="${3:-}"
    [[ -n "${deb}" ]] || deb="$(find "${OUT_DIR}/packages/${dir}" -maxdepth 1 -name "${pattern}" | sort | tail -n 1)"
    [[ -n "${deb}" ]] || die "${dir} is not built"
    mkdir -p "${WORK}/${dir}"
    dpkg-deb -x "${deb}" "${WORK}/${dir}"
    log "using $(basename "${deb}")"
}
unpack distro-quicklook "${DISTRO_ID}-quicklook_*.deb" "${QUICKLOOK_DEB:-}"
unpack distro-design "${DISTRO_ID}-design_*.deb" "${DESIGN_DEB:-}"
ql="${WORK}/distro-quicklook/usr"
design="${WORK}/distro-design"

files="${WORK}/files"
mkdir -p "${files}/a-folder"
echo "An invented line." > "${files}/b-list.txt"
printf 'Shopping\n\n- bread\n- apples\n' > "${files}/c-notes.txt"
magick -size 1200x800 gradient:'#2FAE85-#1C1C1E' "${files}/d-picture.png"
magick -size 800x600 gradient:'#E8B04B-#3A2A5A' "${files}/e-picture.png"

home="${WORK}/home"
mkdir -p "${home}/config/Kvantum" "${home}/cache" "${home}/data" "${home}/state" "${WORK}/services"
cp "/usr/share/color-schemes/${DISTRO_NAME}Dark.colors" "${home}/config/kdeglobals"
printf '[General]\ntheme=%s-dark\n' "${DISTRO_NAME}" > "${home}/config/Kvantum/kvantum.kvconfig"
printf '\n[Icons]\nTheme=WhiteSur-dark\n[KDE]\nwidgetStyle=kvantum\n' >> "${home}/config/kdeglobals"
# The one service the private bus may start: the Quick Look just unpacked.
printf '[D-BUS Service]\nName=org.%s.QuickLook\nExec=%s/bin/%s-quicklook --service\n' \
    "${DISTRO_ID}" "${ql}" "${DISTRO_ID}" > "${WORK}/services/org.${DISTRO_ID}.QuickLook.service"
sed "s|</busconfig>|  <servicedir>${WORK}/services</servicedir>\n</busconfig>|" \
    "${REPO_ROOT}/tests/files/quicklook-inwindow-bus.conf" > "${WORK}/bus.conf"
# The variable as the session builds it from the packaged file.
# shellcheck disable=SC2016 # expanded by the inner shell
plugins="$(env -i HOME="${home}" XDG_CONFIG_HOME="${WORK}/envd" sh -c '
    mkdir -p "$XDG_CONFIG_HOME/environment.d" && cp "$1" "$XDG_CONFIG_HOME/environment.d/"
    /usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator' _ \
    "${ql}/lib/environment.d/90-${DISTRO_ID}-quicklook-dialog.conf" | sed -n 's/^QT_QPA_GENERIC_PLUGINS=//p')"
[[ "${plugins}" == *"${DISTRO_ID}quicklookdialog" ]] || die "the environment file does not name the plugin: ${plugins}"
log "QT_QPA_GENERIC_PLUGINS=${plugins}"

# Mesa's software drawing for the compositor and the programs, with its own
# buffer backend also on a computer whose card brings one.
mkdir -p "${WORK}/gbm"
ln -sf "/usr/lib/${multiarch}/gbm/dri_gbm.so" "${WORK}/gbm/dri_gbm.so"

runtime="$(mktemp -d "/run/user/$(id -u)/ql.XXXXXX")"
status=0
# shellcheck disable=SC2016 # expanded by the shell of the session
env -i HOME="${home}" PATH=/usr/bin:/bin LANG=C.UTF-8 WAYLAND_DISPLAY=ql \
    XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${home}/config" XDG_CACHE_HOME="${home}/cache" \
    XDG_DATA_HOME="${home}/data" XDG_STATE_HOME="${home}/state" \
    XDG_CONFIG_DIRS="${design}/etc/xdg:/etc/xdg" XDG_DATA_DIRS="${ql}/share:${design}/usr/share:/usr/share" \
    XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 KDE_FULL_SESSION=true QT_QPA_PLATFORMTHEME=kde QT_QPA_PLATFORM=wayland \
    QT_FORCE_STDERR_LOGGING=1 QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls" \
    QT_LOGGING_RULES="org.${DISTRO_ID}.quicklook.dialog.info=true" \
    QT_PLUGIN_PATH="${ql}/lib/${multiarch}/qt6/plugins" QT_QPA_GENERIC_PLUGINS="${plugins}" \
    QML_IMPORT_PATH="${ql}/lib/${multiarch}/qt6/qml:${design}/usr/lib/${multiarch}/qt6/qml" \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 \
    MESA_LOADER_DRIVER_OVERRIDE=kms_swrast GBM_ALWAYS_SOFTWARE=1 GBM_BACKENDS_PATH="${WORK}/gbm" \
    timeout 580 dbus-run-session --config-file="${WORK}/bus.conf" -- bash -c '
        set -u
        env -u WAYLAND_DISPLAY -u QT_QPA_PLATFORM -u QT_QPA_GENERIC_PLUGINS \
            kwin_wayland --virtual --no-lockscreen --socket ql --width 1366 --height 768 > "$2/kwin.log" 2>&1 &
        kwin=$!
        for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/ql" ]] && break; sleep 0.2; done
        sleep 2
        python3 -I "$1" "$3" "$2" "$4" "$5"
        status=$?
        kill "${kwin}"
        wait "${kwin}" 2>/dev/null
        exit "${status}"' _ "${REPO_ROOT}/tests/files/quicklook-dialog-driver.py" "${OUT}" "${WORK}" "${files}" "${portal}" \
    || status=$?
find "${runtime}" -delete 2>/dev/null || log "left behind: ${runtime}"
log "exit ${status}"
exit "${status}"
