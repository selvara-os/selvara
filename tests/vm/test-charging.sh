#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Charging indicator (Nightly 3, item 1) on a copy of an installed system: a
# stand-in for UPower (tests/vm/charging/fake-upower.py) gives the session a
# battery and a mains adapter; the top bar and the control center are read
# through the accessibility tree and photographed for each state, in the
# light and the dark appearance, and at the three animation levels for the
# bolt's transition.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-charging.sh
#   CHG_DIR   scratch folder; its vm/ holds disk.qcow2 and efivars.fd (copies
#             of the installed system, never the golden ones)
#   CHG_BASE_DEBS  the packages of the night, installed first
#   CHG_DEBS  folder with the .deb files under test (default: out/packages)
# Logs and screens go to $CHG_DIR/log/.
# shellcheck disable=SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${CHG_DIR:?CHG_DIR: the scratch folder}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
NAMES="${REPO_ROOT}/tests/vm/update/names.py"
MOCK="${REPO_ROOT}/tests/vm/charging/fake-upower.py"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no disk in ${DIR}/vm"
install -d "${LOG}"
rm -f "${LOG}"/*

vm() { "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 20
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    "${DEVVM}" stop >/dev/null 2>&1 || true
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    return 1
}
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20

BASE_DEBS="${CHG_BASE_DEBS:-${MAIN_ROOT}/out/packages}"
DEBS="${CHG_DEBS:-${REPO_ROOT}/out/packages}"
vm "rm -rf /tmp/debs; mkdir /tmp/debs"
for deb in "${BASE_DEBS}"/*/*.deb "${DEBS}"/*/*.deb; do
    [[ "${deb}" == *dbgsym* ]] && continue
    vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" < "${deb}"
done
vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" > "${LOG}/dpkg.txt" 2>&1 || true
vm "sudo apt-get -y -f install" >> "${LOG}/dpkg.txt" 2>&1 || true
vm "mkdir -p /tmp/ui-test && cat > /tmp/ui-test/names.py" < "${NAMES}"
vm "sudo mkdir -p /opt/chg && sudo tee /opt/chg/fake-upower.py >/dev/null" < "${MOCK}"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" || true
vm "dpkg-query -W -f='\${Package} \${Version}\n' '${DISTRO_ID}-*'" > "${LOG}/versions.txt"

# Desktop without a battery first: the item is absent from the tree.
session "systemctl --user restart ${DISTRO_ID}-shell"
sleep 25
session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/names-nobattery.txt" 2>&1 || true
shot nobattery
check no-battery-no-item bash -c "! grep -q '^[a-z ]*.Battery [0-9]' '${LOG}/names-nobattery.txt'"

# The stand-in: battery on its own at 64 %, discharging.
setstate() { vm "echo '$1' | sudo tee /run/chg-state >/dev/null"; sleep 4; }
vm "echo '2 64 0' | sudo tee /run/chg-state >/dev/null; sudo systemctl stop upower.service; sudo systemctl mask --runtime upower.service >/dev/null 2>&1; sudo systemd-run --unit=fake-upower python3 /opt/chg/fake-upower.py /run/chg-state"
sleep 3
session "systemctl --user restart ${DISTRO_ID}-shell"
sleep 25

names() { session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/names-$1.txt" 2>&1 || true; }
cc_shot() {
    # The control center: a real click on its button at the right of the top
    # bar (CHG_CC_X, CHG_CC_Y), and again to close it.
    "${DEVVM}" pointer "${CHG_CC_X:-1732}" "${CHG_CC_Y:-14}" && sleep 1 && "${DEVVM}" click
    sleep 3
    shot "$1-controlcenter"
    "${DEVVM}" click
    sleep 2
}
cycle() {
    local scheme="$1"
    vm "plasma-apply-colorscheme ${DISTRO_NAME}${scheme}" >/dev/null 2>&1 || session "plasma-apply-colorscheme ${DISTRO_NAME}${scheme}" >/dev/null 2>&1 || true
    sleep 6
    setstate "2 64 0"; names "discharging-${scheme}"; shot "discharging-${scheme}"; cc_shot "discharging-${scheme}"
    setstate "1 64 1"; names "charging-${scheme}"; shot "charging-${scheme}"; cc_shot "charging-${scheme}"
    setstate "4 100 1"; names "full-${scheme}"; shot "full-${scheme}"; cc_shot "full-${scheme}"
    check "label-discharging-${scheme}" grep -q 'Battery 64%$' "${LOG}/names-discharging-${scheme}.txt"
    check "label-charging-${scheme}" grep -q 'Battery 64%, charging' "${LOG}/names-charging-${scheme}.txt"
    check "label-full-${scheme}" grep -q 'Battery 100%, plugged in' "${LOG}/names-full-${scheme}.txt"
}
cycle Dark
cycle Light

# The transition: frames of the unplugging at each animation level.
for level in Full Reduced Minimal; do
    vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel ${level}" || true
    session "systemctl --user restart ${DISTRO_ID}-shell"
    sleep 20
    setstate "1 64 1"
    vm "echo '2 64 0' | sudo tee /run/chg-state >/dev/null"
    sleep 0.1
    shot "unplug-${level}"
done

vm "sudo systemctl stop fake-upower; sudo systemctl unmask --runtime upower.service >/dev/null 2>&1" || true
finish
