#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of Bluetooth in the taskbar's status capsule (ADR-0947), with the
# built package unpacked (nothing is installed) and everything in a
# throw-away session, as in app-volume-shots.sh: its own virtual KWin
# (software drawing), its own D-Bus bus with no service folders (so no
# desktop service is ever started), its own PipeWire with two null outputs,
# and a system bus of its own that carries only a stand-in for BlueZ
# (fake-bluez.py; and optionally for UPower, FAKE_UPOWER). Nothing of the
# session of whoever runs this is read or changed, with one exception that
# cannot be walled off: the shell's Bluetooth library reads (and, if the
# Bluetooth switch were pressed, would write) the kernel's /dev/rfkill. No
# step of this scenario presses a Bluetooth switch; do not add one.
#
# Usage: bluetooth-capsule-shots.sh OUT NAME
# Environment: DEB (the shell package; default the newest in out/packages),
# THEME (dark or light), LANGUAGE_CODE (en or it), POSITION (bottom, top,
# left or right), RENDER (xvfb, the default; see app-volume-shots.sh),
# SETTLE (s before the scenario, 25), FAKE_UPOWER (a state file).
# The scenario is bluetooth-capsule-driver.py.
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
POSITION="${POSITION:-bottom}"
DEB="${DEB:-$(find "${OUT_DIR}/packages/distro-shell" -maxdepth 1 -name "${DISTRO_ID}-shell_*.deb" | sort | tail -n 1)}"
[[ -r "${DEB}" ]] || die "no shell package: set DEB"

work="$(mktemp -d "${TMPDIR:-/tmp}/btshots.XXXXXX")"
pkg="${work}/pkg"
mkdir -p "${pkg}" "${work}"/{config,cache,data/applications,state,home,gbm}
: > "${work}/bluez-state.json"
dpkg-deb -x "${DEB}" "${pkg}"
multiarch="$(gcc -print-multiarch)"
ln -sf "/usr/lib/${multiarch}/gbm/dri_gbm.so" "${work}/gbm/dri_gbm.so"
case "${LANGUAGE_CODE}" in en) locale="C.UTF-8" ;; it) locale="it_IT.UTF-8" ;; *) die "language ${LANGUAGE_CODE}" ;; esac
scheme="${DISTRO_NAME}Dark"
[[ "${THEME}" == light ]] && scheme="${DISTRO_NAME}Light"
cp "/usr/share/color-schemes/${scheme}.colors" "${work}/config/kdeglobals"

{
    printf '[Appearance]\nAnimationLevel=Full\n\n[Dock]\nStyle=taskbar\nTaskbarLayout=true\n\n'
    printf '[Taskbar]\nPosition=%s\n\n[Island]\nEnabled=true\nAlwaysShow=true\n' "${POSITION}"
} > "${work}/config/selvararc"
mkdir -p "${work}/config/wireplumber/wireplumber.conf.d"
cat > "${work}/config/wireplumber/wireplumber.conf.d/10-private.conf" <<'EOC'
wireplumber.profiles = {
  main = {
    monitor.alsa = disabled
    monitor.alsa-midi = disabled
    monitor.bluez = disabled
    monitor.bluez-midi = disabled
    monitor.libcamera = disabled
    monitor.v4l2 = disabled
  }
}
wireplumber.settings = {
  node.stream.restore-props = false
  node.stream.restore-target = false
}
EOC
# A bus that can start nothing.
printf '<busconfig><type>session</type><listen>unix:dir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>\n' > "${work}/bus.conf"
run="$(mktemp -d "/run/user/$(id -u)/bts.XXXXXX")"

mesa=()
case "${RENDER:-xvfb}" in
    software) mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1
        MESA_LOADER_DRIVER_OVERRIDE=kms_swrast GBM_ALWAYS_SOFTWARE=1 GBM_BACKENDS_PATH="${work}/gbm") ;;
    llvmpipe) mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 MESA_LOADER_DRIVER_OVERRIDE=swrast GALLIUM_DRIVER=llvmpipe) ;;
    gpu) ;;
    # An X server in memory in a container (this computer's card cannot be
    # shared with a private KWin, and Mesa's software buffers need a card
    # this user may not write to), with KWin as a window of it, drawn by
    # Mesa's llvmpipe. Its socket is a file in the session folder.
    xvfb)
        mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 MESA_LOADER_DRIVER_OVERRIDE=swrast
            GALLIUM_DRIVER=llvmpipe LIBGL_DRI3_DISABLE=1 QT_X11_NO_MITSHM=1)
        mkdir -p "${work}/x11"
        podman run --rm -d --name "bts-xvfb-$$" --network none --security-opt label=disable \
            --volume "${work}/x11:/tmp/.X11-unix" localhost/selvara-corners:trixie \
            Xvfb :7 -screen 0 1366x768x24 -nolisten tcp -nolisten inet6 > /dev/null
        for _ in $(seq 50); do [[ -S "${work}/x11/X7" ]] && break; sleep 0.2; done
        trap 'podman stop "bts-xvfb-$$" > /dev/null 2>&1 || true' EXIT
        export XDISPLAY="unix:${work}/x11/X7" ;;
esac
status=0
setsid --wait env -i PATH="${PATH}" LANG="${locale}" LANGUAGE="${LANGUAGE_CODE}" HOME="${work}/home" \
    XDG_CONFIG_HOME="${work}/config" XDG_CACHE_HOME="${work}/cache" XDG_DATA_HOME="${work}/data" XDG_STATE_HOME="${work}/state" \
    XDG_DATA_DIRS="${pkg}/usr/share:/usr/local/share:/usr/share" XDG_RUNTIME_DIR="${run}" XDG_CURRENT_DESKTOP=KDE \
    XDG_SESSION_TYPE=wayland DESKTOP_SESSION=selvara XDG_MENU_PREFIX=plasma- KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    ${KWIN_LOG:+QT_LOGGING_RULES=${KWIN_LOG}} "${mesa[@]}" ${KWIN_COMPOSE:+KWIN_COMPOSE=${KWIN_COMPOSE}} \
    XDISPLAY="${XDISPLAY:-}" WORK="${work}" PKG="${pkg}" OUTDIR="${OUT}" NAME="${NAME}" POSITION="${POSITION}" \
    BLUEZ_STATE="${work}/bluez-state.json" FAKE_BLUEZ="${REPO_ROOT}/tests/shell/fake-bluez.py" \
    FAKE_UPOWER="${FAKE_UPOWER:-}" FAKE_SERVICE="${REPO_ROOT}/tests/shell/fake-upower.py" \
    SETTLE="${SETTLE:-25}" DRIVER="${REPO_ROOT}/tests/shell/bluetooth-capsule-driver.py" BASE_DRIVER="${REPO_ROOT}/tests/shell/app-volume-driver.py" \
    dbus-run-session --config-file="${work}/bus.conf" -- bash -c '
        set -u
        cd "${OUTDIR}"
        export QT_QPA_PLATFORM=wayland
        pipewire > "${OUTDIR}/${NAME}-pipewire.log" 2>&1 &
        audio=($!)
        sleep 1
        wireplumber > "${OUTDIR}/${NAME}-wireplumber.log" 2>&1 &
        audio+=($!)
        sleep 1
        pipewire-pulse > "${OUTDIR}/${NAME}-pulse.log" 2>&1 &
        audio+=($!)
        sleep 1
        for sink in "Speakers:nullA" "Headphones:nullB"; do
            pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=${sink#*:} node.description=\"${sink%%:*}\" media.class=Audio/Sink object.linger=true audio.position=[FL FR] }" > /dev/null
        done
        sleep 1
        pactl set-default-sink nullA
        # A system bus of its own that can start nothing, with only the
        # stand-ins on it: the shell never sees the real system bus.
        dbus-daemon --config-file="${WORK}/bus.conf" --nofork --print-address > "${WORK}/system-bus-address" 2>/dev/null &
        audio+=($!)
        for _ in $(seq 50); do [[ -s "${WORK}/system-bus-address" ]] && break; sleep 0.1; done
        export DBUS_SYSTEM_BUS_ADDRESS="$(head -n 1 "${WORK}/system-bus-address")"
        [[ "${DBUS_SYSTEM_BUS_ADDRESS}" == unix:* ]] || { echo "no private system bus" >&2; exit 70; }
        printf "{\"adapter\": false}\n" > "${BLUEZ_STATE}"
        python3 -I "${FAKE_BLUEZ}" "${BLUEZ_STATE}" > "${OUTDIR}/${NAME}-fake-bluez.log" 2>&1 &
        audio+=($!)
        if [[ -n "${FAKE_UPOWER}" ]]; then
            python3 -I "${FAKE_SERVICE}" "${FAKE_UPOWER}" > "${OUTDIR}/${NAME}-fake-upower.log" 2>&1 &
            audio+=($!)
        fi
        sleep 1
        backend=(--virtual)
        [[ -n "${XDISPLAY}" ]] && backend=(--x11-display "${XDISPLAY}")
        env -u QT_QPA_PLATFORM ${KWIN_COMPOSE:+KWIN_COMPOSE=${KWIN_COMPOSE}} ${XDISPLAY:+DISPLAY=${XDISPLAY}} kwin_wayland "${backend[@]}" --no-lockscreen --socket bts --width 1366 --height 768 > "${OUTDIR}/${NAME}-kwin.log" 2>&1 &
        kwin=$!
        export WAYLAND_DISPLAY=bts
        for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/bts" ]] && break; sleep 0.2; done
        QT_QUICK_CONTROLS_STYLE=org.selvara.controls MALLOC_ARENA_MAX=2 "${PKG}/usr/bin/selvara-shell" > "${OUTDIR}/${NAME}-shell.log" 2>&1 &
        shell=$!
        sleep "${SETTLE}"
        sleep 4
        python3 -I "${DRIVER}" "${OUTDIR}" "${NAME}"
        status=$?
        kill "${shell}" "${kwin}" "${audio[@]}" 2>/dev/null
        wait 2>/dev/null
        exit "${status}"' || status=$?
# Whatever the private bus started goes with its session.
find "${run}" -maxdepth 1 -mindepth 1 -type s -delete 2>/dev/null || true
echo "exit ${status}; session files: ${work}"
exit "${status}"
