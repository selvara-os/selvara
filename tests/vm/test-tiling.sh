#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Tiled windows (ADR-0795) in a real session of an installed system: the
# selvara-tiling, shell and settings packages of a folder are installed on a
# reflink copy of the base, the session restarts, and four terminal windows
# go through every action: on, focus (a real key press), move, resize,
# along a side, float and back, the Taskbar layout, off. Each step checks
# the windows' geometry reported by KWin (no overlap, the gap, inside the
# free area of the screen) and saves a screenshot. TILING_DISPLAYS=2 runs the
# same session on two displays (virtio-gpu with two outputs) and checks that
# a window moves to the other display and the two layouts stay apart.
#
# Usage (one VM slot):
#   TILING_DIR=/scratch TILING_BASE=/base TILING_DEBS=/debs \
#     [TILING_DISPLAYS=1|2] VM_SIZE=small build/scripts/vm-slot.sh tests/vm/test-tiling.sh
# TILING_BASE holds disk.qcow2 and efivars.fd; TILING_DEBS the .deb files.
# Results: TILING_DIR/log (steps.txt, geometry per step, PNG per step).
# shellcheck disable=SC2016,SC2094,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${TILING_DIR:?TILING_DIR: the scratch folder}"
BASE_DIR="${TILING_BASE:?TILING_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${TILING_DEBS:?TILING_DEBS: folder with the .deb files}"
DISPLAYS="${TILING_DISPLAYS:-1}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
if [[ "${DISPLAYS}" == 2 ]]; then
    # virtio-vga with two outputs shows KWin one output only: the second
    # monitor is a card of its own (devvm.sh DEVVM_SECOND_DISPLAY).
    export DEVVM_GPU=software DEVVM_SECOND_DISPLAY=1
else
    export DEVVM_GPU="${DEVVM_GPU:-software}"
fi
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OWN="${DISTRO_ID}"
FAILED=0
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"
}
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${DIR}/vm/disk.qcow2"
}
trap cleanup EXIT

result() {
    printf '%s %s\n' "$1" "$2" | tee -a "${LOG}/steps.txt"
    [[ "$1" == PASS ]] || FAILED=1
}
shot() {
    if [[ "${DISPLAYS}" == 2 ]]; then
        "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true
        "${DEVVM}" screenshot-head 1 "${LOG}/$1-display2.png" >/dev/null 2>&1 || true
    else
        "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true
    fi
}

# One-off KWin script (tiling-geometry.js): prints the geometry of the
# terminal windows, the active one and the free area of each screen as one
# JSON line in KWin's journal, which the host reads back.
geometry() {
    local name="$1"
    sed "s/@STEP@/${name}/" "${HERE}/tiling-geometry.js" | vm "cat > /tmp/tilingtest.js"
    session "id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/tilingtest.js tilingtest | awk '{print \$2}'); busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run >/dev/null; sleep 0.5; busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s tilingtest >/dev/null" || true
    sleep 0.5
    vm "journalctl --user -b -o cat --no-pager | grep -a 'TILINGTEST {\"step\":\"${name}\"' | tail -n 1 | sed 's/.*TILINGTEST //'" > "${LOG}/geometry-${name}.json"
}
check() {
    local name="$1" mode="$2"
    shift 2
    if python3 -I "${HERE}/tiling-check.py" "${mode}" "${LOG}" "${name}" "$@" > "${LOG}/check-${name}.txt" 2>&1; then
        result PASS "${name}: $(tail -n 1 "${LOG}/check-${name}.txt")"
    else
        result FAIL "${name}: $(tail -n 1 "${LOG}/check-${name}.txt")"
    fi
}
kwin_key() { session "busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s '$1'" >/dev/null; }
shell_key() { session "busctl --user call org.kde.kglobalaccel /component/${OWN//-/_}_shell org.kde.kglobalaccel.Component invokeShortcut s '$1'" >/dev/null; }
settle() { sleep "${TILING_SETTLE:-3}"; }
# On and off through the shell's key; TILING_TOGGLE=config writes the
# setting the way Settings does instead (a run without the new shell).
toggle() {
    if [[ "${TILING_TOGGLE:-key}" == config ]]; then
        local on
        on="$(session "kreadconfig6 --file kwinrc --group Script-${OWN}_tiling --key Enabled --default false")"
        on="$([[ "${on}" == true ]] && echo false || echo true)"
        session "kwriteconfig6 --file kwinrc --group Script-${OWN}_tiling --key Enabled ${on}; kwriteconfig6 --file kwinrc --group Plugins --key ${OWN}_tiling_motionEnabled ${on}; busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects $([[ "${on}" == true ]] && echo loadEffect || echo unloadEffect) s ${OWN}_tiling_motion >/dev/null; busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure"
    else
        shell_key toggle_tiled_windows
    fi
}

for _ in $(seq 18); do
    timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1 || break
    sleep 10
done
timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1 && die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
wait_session || die "the session did not start"
sleep 10

vm "mkdir -p /tmp/tilingdebs"
for deb in "${DEBS}"/*.deb; do
    [[ "${deb}" == *-dbgsym_* ]] && continue
    vm "cat > /tmp/tilingdebs/$(basename "${deb}")" < "${deb}"
done
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-downgrades /tmp/tilingdebs/*.deb" > "${LOG}/install.txt" 2>&1 \
    || { tail -n 15 "${LOG}/install.txt"; die "the packages did not install"; }
vm "dpkg-query -W '${OWN}-tiling' '${OWN}-shell' '${OWN}-settings' '${OWN}-base'" > "${LOG}/versions.txt"
# Rebuilt packages keep the file times of their changelog date: drop the
# compiled QML caches (devvm.sh install does the same).
vm 'rm -rf ~/.cache/*/qmlcache' 
vm "sudo systemctl restart sddm" >/dev/null 2>&1 || true
sleep 10
wait_session || die "the session did not come back"
sleep 20
# The restored session of the base has Settings (and the Welcome) open: they
# would be tiled too and take part of the area the four terminals must fill.
session "pkill -x ${OWN}-welcome; pkill -f '^/usr/bin/${OWN}-settings'; true" >/dev/null 2>&1
sleep 3
session "${OWN}-shell --version" >/dev/null 2>&1 || true

# The script is loaded and every key is registered, by nobody else.
if session "busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting isScriptLoaded s ${OWN}_tiling" | grep -q 'b true'; then
    result PASS "script loaded"
else
    result FAIL "script loaded"
fi
session "python3 -I - ${OWN}" < "${HERE}/tiling-keys.py" > "${LOG}/keys.txt" 2>&1
if [[ "$(tail -n 1 "${LOG}/keys.txt")" == "all keys registered once" ]]; then
    result PASS "keys: $(tail -n 1 "${LOG}/keys.txt")"
else
    result FAIL "keys: $(tail -n 1 "${LOG}/keys.txt") (see keys.txt)"
fi

# Four windows, tiling off.
for i in 1 2 3 4; do
    session "systemd-run --user --quiet --collect --unit=tiling-test-${i} alacritty --title 'Window ${i}'"
    sleep 3
done
settle
geometry off-before
shot 01-four-windows-off

toggle
settle
geometry on
shot 02-tiled
check on tiled 4

# Focus: a real key press, Super+Ctrl+H, moves the focus to the left.
"${DEVVM}" key meta_l-ctrl-h >/dev/null 2>&1
settle
geometry focus
shot 03-focus-left
check focus focus-left on

kwin_key "${OWN}-tiling-move-right"
settle
geometry move
shot 04-move-right
check move swapped focus

kwin_key "${OWN}-tiling-wider"
kwin_key "${OWN}-tiling-wider"
settle
geometry wider
shot 05-wider
check wider wider move

kwin_key "${OWN}-tiling-side-left"
settle
geometry side
shot 06-side-left
check side side-left 4

kwin_key "${OWN}-tiling-float"
settle
geometry float
shot 07-float
check float floating 3

kwin_key "${OWN}-tiling-float"
settle
geometry unfloat
shot 08-unfloat
check unfloat tiled 4

# The Taskbar layout: one bottom bar; the tiles end above it.
session "kwriteconfig6 --file ${OWN}rc --group Dock --key TaskbarLayout --notify true"
sleep 6
geometry taskbar
shot 09-taskbar
check taskbar tiled 4
session "kwriteconfig6 --file ${OWN}rc --group Dock --key TaskbarLayout --notify false"
sleep 6

if [[ "${DISPLAYS}" == 2 ]]; then
    kwin_key "${OWN}-tiling-side-right"
    settle
    for _ in 1 2 3; do
        kwin_key "${OWN}-tiling-move-right"
        sleep 2
    done
    settle
    geometry second-display
    shot 10-second-display
    check second-display two-displays
fi

toggle
settle
geometry off-after
shot 11-off
check off-after restored off-before

# The switch and the keys in Settings, the tile in the Control Center.
session "systemd-run --user --quiet --collect --unit=tiling-test-settings ${OWN}-settings kcm_landingpage"
sleep 8
shot 12-settings-general
session "systemctl --user stop tiling-test-settings.service" || true
sleep 2
session "systemd-run --user --quiet --collect --unit=tiling-test-settings ${OWN}-settings kcm_${OWN}_shortcuts"
sleep 8
shot 13-settings-keys
session "systemctl --user stop tiling-test-settings.service" || true
sleep 2
for i in 1 2 3 4; do
    session "systemctl --user stop tiling-test-${i}.service" || true
done
vm "cat > /tmp/guest.py" < "${REPO_ROOT}/tests/smoke/guest.py"
session "SMOKE_SHELL_APP=${OWN}-shell python3 -W ignore -I /tmp/guest.py enable" >/dev/null 2>&1 || true
sleep 3
session "SMOKE_SHELL_APP=${OWN}-shell python3 -W ignore -I /tmp/guest.py press 'Top Bar/Control Center'" >/dev/null 2>&1 || true
sleep 3
shot 14-control-center
if session "SMOKE_SHELL_APP=${OWN}-shell python3 -W ignore -I /tmp/guest.py showing 'Control Center/Tiled Windows'" >/dev/null 2>&1; then
    result PASS "Control Center tile shown"
else
    result FAIL "Control Center tile shown"
fi
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b false" >/dev/null 2>&1 || true

# Nothing crashed and KWin reported no error from the script or the effect.
vm "journalctl --user -b -o cat --no-pager | grep -a -i -E '${OWN}_tiling|tiling/contents|tiling_motion' | grep -a -v TILINGTEST" > "${LOG}/kwin-messages.txt" 2>&1 || true
vm "coredumpctl list --no-pager 2>/dev/null" > "${LOG}/coredumps.txt" 2>&1 || true
vm "for e in kwin_wayland ${OWN}-shell; do sudo coredumpctl info --no-pager \"/usr/bin/\${e}\" 2>/dev/null | head -n 120; done" > "${LOG}/coredump-info.txt" 2>&1 || true
if [[ -s "${LOG}/kwin-messages.txt" ]] && grep -a -q -i -E 'error|typeerror|referenceerror|unable' "${LOG}/kwin-messages.txt"; then
    result FAIL "KWin messages of the script (see kwin-messages.txt)"
else
    result PASS "no error from the script or the effect"
fi
if grep -q -E 'kwin_wayland|'"${OWN}"'-shell' "${LOG}/coredumps.txt"; then
    result FAIL "a crash of KWin or the shell (see coredumps.txt)"
else
    result PASS "no crash of KWin or the shell"
fi

echo "result: $([[ ${FAILED} == 0 ]] && echo PASS || echo FAIL)" | tee -a "${LOG}/steps.txt"
exit "${FAILED}"
