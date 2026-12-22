#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs a driver script against the built Store package in a throw-away session:
# its own virtual KWin, session bus, system bus (with a fake PackageKit when
# the driver asks for one), XDG folders and home, never the session, the bus or
# the package service of whoever runs this. The package is unpacked, nothing is
# installed, and nothing reaches the network.
#
# Usage: session.sh DRIVER OUT [dark|light] [LANGUAGE]
#
# The driver (python3) gets: OUT, WORK, the folder of the unpacked Store
# package, a folder of fixtures and the theme. Needs out/packages/distro-store
# and out/packages/distro-design built (STORE_DEB and DESIGN_DEB name others),
# kwin_wayland (with the computer's own graphics, for the pictures) and
# spectacle.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DRIVER="$(realpath "${1:?usage: session.sh DRIVER OUT [dark|light] [LANGUAGE]}")"
OUT="${2:?usage: session.sh DRIVER OUT [dark|light] [LANGUAGE]}"
THEME="${3:-dark}"
LANGUAGE_CODE="${4:-en}"
FIXTURES="${FIXTURES:-${OUT_DIR}/test-f54/fixtures}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
WORK="$(mktemp -d "${OUT}/work.XXXXXX")"
multiarch="$(gcc -print-multiarch)"

unpack() {
    local dir="$1" pattern="$2" deb="${3:-}"
    if [[ -z "${deb}" ]]; then
        deb="$(find "${OUT_DIR}/packages/${dir}" -maxdepth 1 -name "${pattern}" ! -name '*dbgsym*' | sort | tail -n 1)"
    fi
    [[ -n "${deb}" ]] || die "${dir} is not built"
    mkdir -p "${WORK}/${dir}"
    dpkg-deb -x "${deb}" "${WORK}/${dir}"
    log "using $(basename "${deb}")"
}
unpack distro-store "${DISTRO_ID}-store_*.deb" "${STORE_DEB:-}"
unpack distro-design "${DISTRO_ID}-design_*.deb" "${DESIGN_DEB:-}"
store="${WORK}/distro-store/usr"
design="${WORK}/distro-design"

home="${WORK}/home"
mkdir -p "${home}/config" "${home}/cache" "${home}/data" "${home}/state" "${home}/Downloads"
scheme="${DISTRO_NAME}Dark"
[[ "${THEME}" == light ]] && scheme="${DISTRO_NAME}Light"
cp "/usr/share/color-schemes/${scheme}.colors" "${home}/config/kdeglobals"
printf '\n[General]\nColorScheme=%s\n[Icons]\nTheme=WhiteSur-dark\n' "${scheme}" >> "${home}/config/kdeglobals"
[[ "${THEME}" == light ]] && sed -i 's/WhiteSur-dark/WhiteSur-light/' "${home}/config/kdeglobals"

# A system bus of its own: whatever the programs ask the package service goes
# to the fake (or to nothing), never to the computer's.
runtime="$(mktemp -d "/run/user/$(id -u)/stor.XXXXXX")"
cat > "${WORK}/system-bus.conf" <<CONF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=${runtime}/system-bus.sock</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
CONF
cp "${REPO_ROOT}/tests/files/quicklook-inwindow-bus.conf" "${WORK}/bus.conf"

# Programs the installer asks about the computer's apps: made-up answers the
# driver can put here (fakebin comes first in PATH).
mkdir -p "${WORK}/fakebin"
status=0
# shellcheck disable=SC2016,SC2086 # expanded by the inner shell; GRAPHICS_ENV is a list of settings
env -i HOME="${home}" PATH="${WORK}/fakebin:/usr/bin:/bin" LANG=C.UTF-8 LANGUAGE="${LANGUAGE_CODE}" WAYLAND_DISPLAY=stor \
    XDG_RUNTIME_DIR="${runtime}" XDG_CONFIG_HOME="${home}/config" XDG_CACHE_HOME="${home}/cache" \
    XDG_DATA_HOME="${home}/data" XDG_STATE_HOME="${home}/state" \
    XDG_CONFIG_DIRS="${design}/etc/xdg:/etc/xdg" XDG_DATA_DIRS="${store}/share:${design}/usr/share:/usr/share" \
    XDG_CURRENT_DESKTOP=KDE KDE_SESSION_VERSION=6 KDE_FULL_SESSION=true QT_QPA_PLATFORMTHEME=kde QT_QPA_PLATFORM=wayland \
    QT_FORCE_STDERR_LOGGING=1 QT_QUICK_CONTROLS_STYLE="org.${DISTRO_ID}.controls" \
    QML_IMPORT_PATH="${design}/usr/lib/${multiarch}/qt6/qml" QT_PLUGIN_PATH="${design}/usr/lib/${multiarch}/qt6/plugins" \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    ${GRAPHICS_ENV:-} SELVARA_AUDIT_PICTURES="${SELVARA_AUDIT_PICTURES:-0}" \
    SELVARA_AUDIT_FIXTURES="${FIXTURES}" \
    timeout 900 dbus-run-session --config-file="${WORK}/bus.conf" -- bash -c '
        set -u
        dbus-daemon --config-file="$2/system-bus.conf" --nofork --nopidfile &
        sysbus=$!
        for _ in $(seq 50); do [[ -S "${XDG_RUNTIME_DIR}/system-bus.sock" ]] && break; sleep 0.1; done
        export DBUS_SYSTEM_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/system-bus.sock"
        env -u WAYLAND_DISPLAY -u QT_QPA_PLATFORM \
            kwin_wayland --virtual --no-lockscreen --socket stor --width 1366 --height 768 > "$2/kwin.log" 2>&1 &
        kwin=$!
        for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/stor" ]] && break; sleep 0.2; done
        sleep 2
        python3 -I "$1" "$3" "$2" "$4" "$5" "$6"
        status=$?
        kill "${kwin}" "${sysbus}" 2>/dev/null
        wait 2>/dev/null
        exit "${status}"' _ "${DRIVER}" "${WORK}" "${OUT}" "${store}" "${FIXTURES}" "${THEME}" \
    || status=$?
find "${runtime}" -delete 2>/dev/null || log "left behind: ${runtime}"
log "exit ${status}; work folder ${WORK}"
exit "${status}"
