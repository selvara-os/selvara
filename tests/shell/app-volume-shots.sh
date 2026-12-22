#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures and a real-stream check of the Control Center's app volume page
# (ADR-0935), with the built package unpacked (nothing is installed) and
# everything in a throw-away session: its own virtual KWin (software
# drawing), its own D-Bus bus with no service folders (so no desktop service
# is ever started), its own PipeWire, WirePlumber (no sound card, no
# camera, no Bluetooth) and PulseAudio server with two null outputs, and
# silent test players that say they are applications. Nothing of the session
# of whoever runs this is read or changed.
#
# Usage: app-volume-shots.sh OUT NAME STEPS_JSON
# Environment: DEB (the shell package; default the newest in out/packages),
# THEME (dark or light), LANGUAGE_CODE (en or it), POSITION (bottom, top,
# left or right), PLAYERS (words "id:Name:role", underscores for spaces;
# default five), SETTLE (s before the first step, 25), RENDER (xvfb: KWin as a
# window of an X server in memory, drawn by Mesa; software and llvmpipe: KWin
# --virtual, which needs a card this user may write to; gpu: the host card),
# KWIN_COMPOSE (Q for the QPainter compositor), KWIN_LOG (QT_LOGGING_RULES),
# SETTINGS_DEB (the Settings package: its pages can then be opened with the
# driver step "run", e.g. ["run", ["kcmshell6", "kcm_selvara_battery"]]),
# FAKE_PROFILES (a state file for fake-power-profiles.py: the shell then reads
# the power mode from a stand-in power-profiles-daemon on that private system
# bus, which may be shared with FAKE_UPOWER; ADR-0945),
# FAKE_UPOWER (a state file for fake-upower.py: the shell then reads a power
# service on a system bus of its own, with the devices of the file, instead
# of the real system bus; the file can be changed while the steps run),
# AUDIO_SETUP (a script and its arguments, that make the sound devices
# instead of the two null outputs: sound-page-devices.sh; it runs in the
# private session).
# The default RENDER is xvfb. Steps are those of app-volume-driver.py.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${1:?usage: $0 OUT NAME STEPS_JSON}"
NAME="${2:?name}"
STEPS="${3:-[]}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"
THEME="${THEME:-dark}"
LANGUAGE_CODE="${LANGUAGE_CODE:-en}"
POSITION="${POSITION:-bottom}"
DEB="${DEB:-$(find "${OUT_DIR}/packages/distro-shell" -maxdepth 1 -name "${DISTRO_ID}-shell_*.deb" | sort | tail -n 1)}"
[[ -r "${DEB}" ]] || die "no shell package: set DEB"
PLAYERS="${PLAYERS-discord:Discord:communication vlc:VLC:video org.example.long:A_Very_Long_Application_Name_Which_Needs_Shortening:music org.example.quiet:Quiet_Player:music org.example.tones:Tone_Maker:music}"

work="$(mktemp -d "${TMPDIR:-/tmp}/avshots.XXXXXX")"
pkg="${work}/pkg"
mkdir -p "${pkg}" "${work}"/{config,cache,data/applications,state,home,gbm}
dpkg-deb -x "${DEB}" "${pkg}"
# A Settings page can be opened in the session (the driver step "run"): its
# package is unpacked beside, nothing is installed.
if [[ -n "${SETTINGS_DEB:-}" ]]; then
    mkdir -p "${work}/settings"
    dpkg-deb -x "${SETTINGS_DEB}" "${work}/settings"
fi
multiarch="$(gcc -print-multiarch)"
ln -sf "/usr/lib/${multiarch}/gbm/dri_gbm.so" "${work}/gbm/dri_gbm.so"
case "${LANGUAGE_CODE}" in en) locale="C.UTF-8" ;; it) locale="it_IT.UTF-8" ;; *) die "language ${LANGUAGE_CODE}" ;; esac
scheme="${DISTRO_NAME}Dark"
[[ "${THEME}" == light ]] && scheme="${DISTRO_NAME}Light"
cp "/usr/share/color-schemes/${scheme}.colors" "${work}/config/kdeglobals"

# The applications the players pretend to be: their desktop files, in the
# private data folder.
launchers=""
for player in ${PLAYERS}; do
    id="${player%%:*}"
    rest="${player#*:}"
    pname="${rest%%:*}"
    # The words may hold spaces: the list is split at the shell's words, so
    # names are given with underscores instead.
    pname="${pname//_/ }"
    [[ -e "/usr/share/applications/${id}.desktop" ]] && { launchers+="applications:${id}.desktop,"; continue; }
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nIcon=audio-x-generic\nCategories=AudioVideo;\n' "${pname}" \
        > "${work}/data/applications/${id}.desktop"
    launchers+="applications:${id}.desktop,"
done
{
    printf '[Appearance]\nAnimationLevel=Full\n\n[Dock]\nStyle=taskbar\nTaskbarLayout=true\n\n'
    printf '[Taskbar]\nPosition=%s\n\n[Island]\nEnabled=true\nAlwaysShow=true\n' "${POSITION}"
} > "${work}/config/selvararc"
# The pins are in the shell's own file, the rest in the system-wide one.
printf '[Dock]\nLaunchers=%s\n' "${launchers%,}" > "${work}/config/selvara-shellrc"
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
run="$(mktemp -d "/run/user/$(id -u)/avs.XXXXXX")"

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
        podman run --rm -d --name "avs-xvfb-$$" --network none --security-opt label=disable \
            --volume "${work}/x11:/tmp/.X11-unix" localhost/selvara-corners:trixie \
            Xvfb :7 -screen 0 1366x768x24 -nolisten tcp -nolisten inet6 > /dev/null
        for _ in $(seq 50); do [[ -S "${work}/x11/X7" ]] && break; sleep 0.2; done
        trap 'podman stop "avs-xvfb-$$" > /dev/null 2>&1 || true' EXIT
        export XDISPLAY="unix:${work}/x11/X7" ;;
esac
status=0
setsid --wait env -i PATH="${PATH}" LANG="${locale}" LANGUAGE="${LANGUAGE_CODE}" HOME="${work}/home" \
    XDG_CONFIG_HOME="${work}/config" XDG_CACHE_HOME="${work}/cache" XDG_DATA_HOME="${work}/data" XDG_STATE_HOME="${work}/state" \
    XDG_DATA_DIRS="${pkg}/usr/share:/usr/local/share:/usr/share" XDG_RUNTIME_DIR="${run}" XDG_CURRENT_DESKTOP=KDE \
    XDG_SESSION_TYPE=wayland DESKTOP_SESSION=selvara XDG_MENU_PREFIX=plasma- KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    ${KWIN_LOG:+QT_LOGGING_RULES=${KWIN_LOG}} "${mesa[@]}" ${KWIN_COMPOSE:+KWIN_COMPOSE=${KWIN_COMPOSE}} \
    XDISPLAY="${XDISPLAY:-}" WORK="${work}" PKG="${pkg}" OUTDIR="${OUT}" NAME="${NAME}" STEPS="${STEPS}" PLAYERS="${PLAYERS}" \
    FAKE_UPOWER="${FAKE_UPOWER:-}" FAKE_SERVICE="${REPO_ROOT}/tests/shell/fake-upower.py" FAKE_PROFILES="${FAKE_PROFILES:-}" MPRIS_ART="${MPRIS_ART:-}" SETTINGS_PKG="${work}/settings" FAKE_PROFILES_SERVICE="${REPO_ROOT}/tests/shell/fake-power-profiles.py" AUDIO_SETUP="${AUDIO_SETUP:-}" \
    SETTLE="${SETTLE:-25}" DRIVER="${REPO_ROOT}/tests/shell/app-volume-driver.py" \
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
        if [[ -n "${AUDIO_SETUP}" ]]; then
            # The devices of the scenario (sound-page-devices.sh).
            # The words of AUDIO_SETUP are a script and its arguments.
            bash ${AUDIO_SETUP} > "${OUTDIR}/${NAME}-devices.log" 2>&1
        else
            for sink in "Speakers:nullA" "Headphones:nullB"; do
                pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=${sink#*:} node.description=\"${sink%%:*}\" media.class=Audio/Sink object.linger=true audio.position=[FL FR] }" > /dev/null
            done
            sleep 1
            pactl set-default-sink nullA
        fi
        if [[ -n "${FAKE_UPOWER}${FAKE_PROFILES}" ]]; then
            # A system bus of its own that can start nothing, with only the
            # stand-in power services on it.
            dbus-daemon --config-file="${WORK}/bus.conf" --nofork --print-address > "${WORK}/system-bus-address" 2>/dev/null &
            audio+=($!)
            for _ in $(seq 50); do [[ -s "${WORK}/system-bus-address" ]] && break; sleep 0.1; done
            export DBUS_SYSTEM_BUS_ADDRESS="$(head -n 1 "${WORK}/system-bus-address")"
            if [[ -n "${FAKE_UPOWER}" ]]; then
                python3 -I "${FAKE_SERVICE}" "${FAKE_UPOWER}" > "${OUTDIR}/${NAME}-fake-upower.log" 2>&1 &
                audio+=($!)
            fi
            if [[ -n "${FAKE_PROFILES}" ]]; then
                python3 -I "${FAKE_PROFILES_SERVICE}" "${FAKE_PROFILES}" > "${OUTDIR}/${NAME}-fake-profiles.log" 2>&1 &
                audio+=($!)
            fi
            sleep 1
        fi
        backend=(--virtual)
        [[ -n "${XDISPLAY}" ]] && backend=(--x11-display "${XDISPLAY}")
        env -u QT_QPA_PLATFORM ${KWIN_COMPOSE:+KWIN_COMPOSE=${KWIN_COMPOSE}} ${XDISPLAY:+DISPLAY=${XDISPLAY}} kwin_wayland "${backend[@]}" --no-lockscreen --socket avs --width 1366 --height 768 > "${OUTDIR}/${NAME}-kwin.log" 2>&1 &
        kwin=$!
        export WAYLAND_DISPLAY=avs
        for _ in $(seq 100); do [[ -S "${XDG_RUNTIME_DIR}/avs" ]] && break; sleep 0.2; done
        QT_QUICK_CONTROLS_STYLE=org.selvara.controls MALLOC_ARENA_MAX=2 "${PKG}/usr/bin/selvara-shell" > "${OUTDIR}/${NAME}-shell.log" 2>&1 &
        shell=$!
        sleep "${SETTLE}"
        players=()
        for player in ${PLAYERS}; do
            id="${player%%:*}"
            rest="${player#*:}"
            role="${rest##*:}"
            pacat -p --raw --rate=44100 --channels=2 --format=s16le --client-name="Test ${id}" \
                --property=application.id="${id}" --property=media.role="${role}" /dev/zero &
            players+=($!)
        done
        sleep 4
        pactl get-sink-volume nullA > "${OUTDIR}/${NAME}-system-before.txt"
        pactl get-sink-mute nullA >> "${OUTDIR}/${NAME}-system-before.txt"
        python3 -I "${DRIVER}" "${OUTDIR}" "${NAME}" "${STEPS}"
        status=$?
        pactl get-sink-volume nullA > "${OUTDIR}/${NAME}-system-after.txt"
        pactl get-sink-mute nullA >> "${OUTDIR}/${NAME}-system-after.txt"
        pactl list sink-inputs > "${OUTDIR}/${NAME}-sink-inputs.txt" 2>&1
        kill "${players[@]}" "${shell}" "${kwin}" "${audio[@]}" 2>/dev/null
        wait 2>/dev/null
        exit "${status}"' || status=$?
# Whatever the private bus started goes with its session.
find "${run}" -maxdepth 1 -mindepth 1 -type s -delete 2>/dev/null || true
echo "exit ${status}; session files: ${work}"
exit "${status}"
