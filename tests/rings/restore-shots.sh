#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the going-back safeguards (ADR-0949) in a private session: its
# own virtual KWin (in a container's Xvfb, drawn by llvmpipe), its own D-Bus
# bus that can start nothing, our shell (it serves the notifications), the
# Rings app and Settings > System Drivers, all from the built packages
# unpacked (nothing is installed). The rings are sample data in a folder of
# the session (RINGS_RUN_DIR) and a stand-in for pkexec only writes down what
# it was asked: no ring is made, scheduled or applied, and nothing of the
# computer's /.snapshots or /run is read or written.
#
# Usage: restore-shots.sh OUT NAME
# Environment: SHELL_DEB, RINGS_DEB, SETTINGS_DEB (default: the newest in
# out/packages), THEME (dark or light), LANGUAGE_CODE (en or it), SETTLE (s
# before the scenario, 25). The scenario is restore-driver.py.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${1:?usage: $0 OUT NAME}"
NAME="${2:?name}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
THEME="${THEME:-dark}"
LANGUAGE_CODE="${LANGUAGE_CODE:-en}"
newest() { find "${OUT_DIR}/packages/$1" -maxdepth 1 -name "${DISTRO_ID}-$2_*.deb" ! -name '*dbgsym*' | sort | tail -n 1; }
SHELL_DEB="${SHELL_DEB:-$(newest distro-shell shell)}"
RINGS_DEB="${RINGS_DEB:-$(newest distro-rings rings)}"
SETTINGS_DEB="${SETTINGS_DEB:-$(newest distro-settings settings)}"
for deb in "${SHELL_DEB}" "${RINGS_DEB}" "${SETTINGS_DEB}"; do [[ -r "${deb}" ]] || die "no package: ${deb}"; done

work="$(mktemp -d "${TMPDIR:-/tmp}/rgshots.XXXXXX")"
pkg="${work}/pkg"
mkdir -p "${pkg}" "${work}"/{config,cache,data/applications,state,home,bin,rings-run/changes}
for deb in "${SHELL_DEB}" "${RINGS_DEB}" "${SETTINGS_DEB}"; do dpkg-deb -x "${deb}" "${pkg}"; done
case "${LANGUAGE_CODE}" in en) locale="C.UTF-8" ;; it) locale="it_IT.UTF-8" ;; *) die "language ${LANGUAGE_CODE}" ;; esac
scheme="${DISTRO_NAME}Dark"
[[ "${THEME}" == light ]] && scheme="${DISTRO_NAME}Light"
cp "/usr/share/color-schemes/${scheme}.colors" "${work}/config/kdeglobals"
printf '[Appearance]\nAnimationLevel=Full\n\n[Dock]\nStyle=taskbar\nTaskbarLayout=true\n\n[Taskbar]\nPosition=bottom\n\n[Island]\nEnabled=true\nAlwaysShow=true\n' > "${work}/config/selvararc"
printf '#!/bin/sh\necho "$@" >> "%s/pkexec.log"\nexit 0\n' "${work}" > "${work}/bin/pkexec"
chmod +x "${work}/bin/pkexec"
: > "${work}/pkexec.log"

# Sample rings: the incident's two (11 December, and the way back).
run_dir="${work}/rings-run"
{
    printf 'ring-20261209-180000\t%s\tupdate\t1\t1\t\t\n' "$(date -d '2026-12-09 18:00' +%s)"
    printf 'ring-20261211-235141\t%s\tdriver\t0\t1\t\tnvidia\n' "$(date -d '2026-12-11 23:51:41' +%s)"
    printf 'ring-20261213-004958\t%s\tway-back\t0\t1\tring-20261211-235141\t\n' "$(date -d '2026-12-13 00:49:58' +%s)"
} > "${run_dir}/list"
{
    printf 'against\tring-20261213-004958\n'
    for p in libc6 openssl tzdata; do printf 'updated\t%s\t1.0\t1.1\n' "${p}"; done
    printf 'added\tkrita\t5.2\napp-added\torg.kde.krita.desktop\t\tKrita\n'
    printf 'setting-changed\t/etc/default/grub\nsetting-added\t/etc/cups/printers.conf\n'
} > "${run_dir}/changes/ring-20261211-235141"
printf 'against\tnow\n' > "${run_dir}/changes/ring-20261213-004958"
printf 'against\tring-20261211-235141\n' > "${run_dir}/changes/ring-20261209-180000"
printf '<busconfig><type>session</type><listen>unix:dir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>\n' > "${work}/bus.conf"
run="$(mktemp -d "/run/user/$(id -u)/rgs.XXXXXX")"
mkdir -p "${work}/x11"
podman run --rm -d --name "rgs-xvfb-$$" --network none --security-opt label=disable \
    --volume "${work}/x11:/tmp/.X11-unix" localhost/selvara-corners:trixie \
    Xvfb :7 -screen 0 1366x768x24 -nolisten tcp -nolisten inet6 > /dev/null
for _ in $(seq 50); do [[ -S "${work}/x11/X7" ]] && break; sleep 0.2; done
trap 'podman stop "rgs-xvfb-$$" > /dev/null 2>&1 || true' EXIT
multiarch="$(gcc -print-multiarch)"
status=0
setsid --wait env -i PATH="${work}/bin:${PATH}" LANG="${locale}" LANGUAGE="${LANGUAGE_CODE}" HOME="${work}/home" \
    XDG_CONFIG_HOME="${work}/config" XDG_CACHE_HOME="${work}/cache" XDG_DATA_HOME="${work}/data" XDG_STATE_HOME="${work}/state" \
    XDG_DATA_DIRS="${pkg}/usr/share:/usr/local/share:/usr/share" XDG_RUNTIME_DIR="${run}" XDG_CURRENT_DESKTOP=KDE \
    XDG_SESSION_TYPE=wayland DESKTOP_SESSION=selvara XDG_MENU_PREFIX=plasma- KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 MESA_LOADER_DRIVER_OVERRIDE=swrast \
    GALLIUM_DRIVER=llvmpipe LIBGL_DRI3_DISABLE=1 QT_X11_NO_MITSHM=1 XDISPLAY="unix:${work}/x11/X7" \
    QT_PLUGIN_PATH="${pkg}/usr/lib/${multiarch}/qt6/plugins" QML_IMPORT_PATH="${pkg}/usr/lib/${multiarch}/qt6/qml" \
    GO_BACK_AT="${GO_BACK_AT:-}" RINGS_RUN_DIR="${run_dir}" SETTINGS_PKG="${pkg}" WORK="${work}" PKG="${pkg}" OUTDIR="${OUT}" NAME="${NAME}" \
    SETTLE="${SETTLE:-25}" DRIVER="${REPO_ROOT}/tests/rings/restore-driver.py" BASE_DRIVER="${REPO_ROOT}/tests/shell/app-volume-driver.py" \
    dbus-run-session --config-file="${work}/bus.conf" -- bash -c '
        set -u
        cd "${OUTDIR}"
        export QT_QPA_PLATFORM=wayland
        env -u QT_QPA_PLATFORM DISPLAY="${XDISPLAY}" kwin_wayland --x11-display "${XDISPLAY}" --no-lockscreen --socket rgs --width 1366 --height 768 > "${OUTDIR}/${NAME}-kwin.log" 2>&1 &
        kwin=$!
        export WAYLAND_DISPLAY=rgs
        for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/rgs" ]] && break; sleep 0.2; done
        QT_QUICK_CONTROLS_STYLE=org.selvara.controls MALLOC_ARENA_MAX=2 "${PKG}/usr/bin/selvara-shell" > "${OUTDIR}/${NAME}-shell.log" 2>&1 &
        shell=$!
        sleep "${SETTLE}"
        sleep 4
        export QT_QUICK_CONTROLS_STYLE=org.selvara.controls
        python3 -I "${DRIVER}" "${OUTDIR}" "${NAME}"
        status=$?
        kill "${shell}" "${kwin}" 2>/dev/null
        wait 2>/dev/null
        exit "${status}"' || status=$?
find "${run}" -maxdepth 1 -mindepth 1 -type s -delete 2>/dev/null || true
echo "exit ${status}; pkexec asked: $(wc -l < "${work}/pkexec.log") time(s); session files: ${work}"
exit "${status}"
