#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Sound muted at every boot (ADR-0941), reproduced and checked in a private
# sound server. Nothing of the running session is used or touched: its own
# runtime folder, session bus (it can start nothing), PipeWire, WirePlumber,
# PipeWire's PulseAudio server and the real kded module of Plasma's audio keys
# (plasma-pa), with null outputs named like the ones of the computer the bug
# was found on. WirePlumber's device monitors are off, so no real card is
# opened.
#
# Run 1 (control): plasmaparc says GlobalMute=true, as it did on that
#   computer, and the module is loaded as in a stock session. Every output
#   that appears after the module is loaded (the USB adapter, which
#   enumerates late) is muted. This is the bug. An output that was already
#   there (the monitor's) is not touched live; it stays muted only through
#   what WirePlumber saved for it earlier, which audio-stale-mute clears.
# Run 2 (fix): the configuration path of the @DISTRO_NAME@ session (the
#   folder of packages/distro-base/audio/xdg first), as the session script
#   audio-keys.sh builds it. The module is not loaded and no output is muted.
# Also checked: with the saved default outputs of that computer, the USB
#   adapter becomes the default as soon as it appears, whatever the HDMI
#   output starting first looks like.
#
# Usage: tests/audio/test-global-mute.sh        (exits 1 on a failed check)
#   AUDIO_TEST_DIR=folder   keep the work folder there (default: a new one
#                           under $TMPDIR, kept)
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
base="${AUDIO_TEST_DIR:-${TMPDIR:-/tmp}}"
mkdir -p "${base}"
work="$(mktemp -d "${base}/audio-mute.XXXXXX")"
echo "work folder: ${work}"

HDMI=alsa_output.pci-0000_01_00.1.hdmi-stereo
USB=alsa_output.usb-C-Media_Electronics_Inc._USB_Audio_Device-00.analog-stereo
failures=0
pids=()

check() { # description, command...
    local what="$1"
    shift
    if "$@"; then
        echo "ok   ${what}"
    else
        echo "FAIL ${what}"
        failures=$((failures + 1))
    fi
}

stop_all() {
    local pid
    for pid in ${pids[@]+"${pids[@]}"}; do
        kill "${pid}" 2> /dev/null || true
    done
    for pid in ${pids[@]+"${pids[@]}"}; do
        wait "${pid}" 2> /dev/null || true
    done
    pids=()
}
trap stop_all EXIT

# One private world per run: $1 = name, $2 = fix (1) or control (0).
setup_world() {
    local name="$1" fixed="$2"
    w="${work}/${name}"
    # Sockets need a short path, so the runtime folder is a short one of its own.
    r="$(mktemp -d /tmp/amute.XXXXXX)"
    mkdir -p "${r}/pulse" "${w}/config/wireplumber/wireplumber.conf.d" "${w}/state/wireplumber" "${w}/data" "${w}/home" "${w}/etc"
    cat > "${r}/bus.conf" <<BUS
<busconfig>
  <type>session</type>
  <listen>unix:path=${r}/bus</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
BUS
    # No device monitors: only the null outputs this test makes exist.
    cat > "${w}/config/wireplumber/wireplumber.conf.d/10-private.conf" <<'WP'
wireplumber.profiles = {
  main = {
    monitor.alsa = disabled
    monitor.alsa-midi = disabled
    monitor.bluez = disabled
    monitor.bluez-midi = disabled
    monitor.v4l2 = disabled
    monitor.libcamera = disabled
  }
}
WP
    # The saved default outputs of the computer of the report.
    cat > "${w}/state/wireplumber/default-nodes" <<STATE
[default-nodes]
default.configured.audio.sink=${USB}
default.configured.audio.sink.0=${HDMI}
STATE
    # The leftover of Plasma's mute key, as found there.
    printf '[General]\nGlobalMute=true\n' > "${w}/config/plasmaparc"
    # Every kded module but the audio keys is off, so nothing else starts.
    : > "${w}/config/kded5rc"
    local plugin id
    for plugin in /usr/lib/x86_64-linux-gnu/qt6/plugins/kf6/kded/*.so; do
        id="$(basename "${plugin}" .so)"
        [[ "${id}" == audioshortcutsservice ]] && continue
        printf '[Module-%s]\nautoload=false\n\n' "${id}" >> "${w}/config/kded5rc"
    done
    local dirs="${w}/etc"
    if [[ "${fixed}" == 1 ]]; then
        # What audio-keys.sh does in the session of the distribution.
        mkdir -p "${w}/session-xdg"
        cp "${repo}/packages/distro-base/audio/xdg/kded5rc" "${w}/session-xdg/kded5rc"
        dirs="${w}/session-xdg:${w}/etc"
    fi
    export_world "${dirs}"
}

export_world() {
    world_env=(
        env -i
        PATH="${PATH}" LANG=C.UTF-8 HOME="${w}/home"
        XDG_RUNTIME_DIR="${r}" XDG_CONFIG_HOME="${w}/config" XDG_STATE_HOME="${w}/state"
        XDG_DATA_HOME="${w}/data" XDG_CONFIG_DIRS="$1" XDG_DATA_DIRS=/usr/share
        DBUS_SESSION_BUS_ADDRESS="unix:path=${r}/bus"
        PULSE_RUNTIME_PATH="${r}/pulse" PULSE_SERVER="unix:${r}/pulse/native"
        QT_QPA_PLATFORM=offscreen
        # kded6 only autoloads its modules in what looks like a KDE session.
        KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 KDE_SESSION_UID="$(id -u)"
        XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=KDE
    )
}

start() { # logname, command...
    local log="$1"
    shift
    "${world_env[@]}" "$@" > "${w}/${log}.log" 2>&1 &
    pids+=("$!")
}

wait_for() { # seconds, command...
    local seconds="$1" i
    shift
    for ((i = 0; i < seconds * 10; i++)); do
        "$@" > /dev/null 2>&1 && return 0
        sleep 0.1
    done
    return 1
}

pw() { "${world_env[@]}" "$@"; }

make_sink() { # name, priority
    pw pw-cli create-node adapter "{ factory.name=support.null-audio-sink node.name=$1 node.description=$1 media.class=Audio/Sink object.linger=true audio.position=[FL FR] priority.session=$2 priority.driver=$2 }" > /dev/null
}

sink_muted() { # name -> prints yes or no
    pw pactl get-sink-mute "$1" | awk '{print $2}'
}

default_sink() {
    pw pw-metadata -n default 0 default.audio.sink 2> /dev/null | sed -n "s/.*value:'{\"name\":\"\([^\"]*\)\"}'.*/\1/p"
}

loaded() { [[ "$1" == *audioshortcutsservice* ]]; }
not_loaded() { ! loaded "$1"; }

kded_modules() {
    pw qdbus6 org.kde.kded6 /kded org.kde.kded6.loadedModules
}

run_world() { # name, fixed
    local name="$1" fixed="$2"
    echo "== ${name}"
    setup_world "${name}" "${fixed}"
    pw dbus-daemon --config-file="${r}/bus.conf" --nofork --nopidfile --address="unix:path=${r}/bus" > "${w}/dbus.log" 2>&1 &
    pids+=("$!")
    wait_for 5 test -S "${r}/bus"
    start pipewire pipewire
    wait_for 10 pw pw-cli info 0
    start wireplumber wireplumber
    start pipewire-pulse pipewire-pulse
    wait_for 10 test -S "${r}/pulse/native"
    wait_for 10 pw pactl info

    # The monitor's output exists first, as on the computer.
    make_sink "${HDMI}" 696
    wait_for 5 pw pactl get-sink-mute "${HDMI}"
    check "${name}: the monitor's output is the default while it is the only one" test "$(default_sink)" = "${HDMI}"

    start kded6 kded6
    wait_for 15 pw qdbus6 org.kde.kded6 /kded org.kde.kded6.loadedModules
    sleep 2

    # The USB adapter appears a little later.
    make_sink "${USB}" 1009
    wait_for 5 pw pactl get-sink-mute "${USB}"
    sleep 2

    check "${name}: the USB adapter becomes the default when it appears" test "$(default_sink)" = "${USB}"
    modules="$(kded_modules | tr '\n' ' ')"
    echo "     kded modules loaded: ${modules}"
    echo "     monitor muted: $(sink_muted "${HDMI}"), USB muted: $(sink_muted "${USB}")"
    if [[ "${fixed}" == 1 ]]; then
        check "${name}: the audio shortcut service is not loaded" not_loaded "${modules}"
        check "${name}: the monitor's output is not muted" test "$(sink_muted "${HDMI}")" = no
        check "${name}: the USB adapter is not muted" test "$(sink_muted "${USB}")" = no
    else
        check "control: the audio shortcut service is loaded" loaded "${modules}"
        check "control: the output that appeared later was muted too" test "$(sink_muted "${USB}")" = yes
    fi
    stop_all
}

run_world control 0
run_world fixed 1

if ((failures > 0)); then
    echo "${failures} check(s) failed; logs in ${work}"
    exit 1
fi
echo "all checks passed; logs in ${work}"
