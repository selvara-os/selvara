#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Is the held-stack pin (ADR-0711) active on a system that was updated step by
# step from an old release, the way testers' systems were? (Davide, 22 Nov: on
# his real system `apt policy libkwin6` read "4:6.3.6-1+deb13u1 500".)
#
# From a real installed system (a reflink copy), each published nightly build
# in turn is offered as the only source of ours, and the system is updated to
# it from Settings > Software Update like a person (Restart and Update), or,
# when the release's page has no such button, with apt-get full-upgrade. After
# every step the run records the release, the preference files, what dpkg
# knows of the pin's conffile and what apt says of KWin.
#
# Usage (one big VM slot):
#   W_DIR=/scratch W_BASE=/folder/with/disk.qcow2 W_BUILDS="DIR..." \
#     VM_SIZE=big build/scripts/vm-slot.sh tests/vm/test-pin-walk.sh
#   W_BUILDS  build folders (out/updates/builds/nightly/<stamp>), oldest first
# Result: W_DIR/log/step-N-*.txt and W_DIR/log/result.txt; exit 1 when the pin
# is not active at the end.
# shellcheck disable=SC2016,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${W_DIR:?W_DIR: the scratch folder}"
BASE_DIR="${W_BASE:?W_BASE: the folder with disk.qcow2 and efivars.fd}"
BUILDS="${W_BUILDS:?W_BUILDS: the build folders, oldest first}"
LOG="${DIR}/log"
HTTP_PORT=$((8680 + ${DEVVM_SLOT:-1}))
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}" DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
UPD="${REPO_ROOT}/tests/vm/update"
ID="${DISTRO_ID}"
rm -rf "${DIR}/vm" "${LOG}" "${DIR}/www"
install -d "${DIR}/vm" "${LOG}" "${DIR}/www"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*

vm() { timeout 600 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
press() { session "python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-60}"; }
names() { session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null; }
wait_ssh() { for _ in $(seq 120); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_down() { for _ in $(seq 150); do vm true 2>/dev/null || return 0; sleep 2; done; return 1; }
wait_session() { for _ in $(seq 80); do vm "pgrep -u ${ISOTEST_USER} -x ${ID}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }
push_helpers() {
    vm "mkdir -p /tmp/ui-test"
    local f
    for f in press.py names.py; do vm "cat > /tmp/ui-test/${f}" < "${UPD}/${f}"; done
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
}
record() { # record TAG
    vm "grep ^VERSION= /etc/os-release; dpkg-query -W ${ID}-base kwin-wayland libkwin6 ${ID}-decoration
        echo '-- preferences.d'; ls -la /etc/apt/preferences.d/; cat /etc/apt/preferences 2>/dev/null
        echo '-- conffiles of ${ID}-base'; dpkg-query -W -f='\${Conffiles}\n' ${ID}-base | grep -i 'pref\|preferences' || echo none
        echo '-- dpkg log of the pin'; grep -h 'held-stack\|preferences' /var/log/dpkg.log* 2>/dev/null | tail -n 5
        echo '-- apt policy'; LC_ALL=C apt-cache policy libkwin6 kwin-wayland 2>&1 | head -n 16" > "${LOG}/step-$1.txt" 2>&1
}
cleanup() { "${DEVVM}" stop >/dev/null 2>&1 || true; kill "${SERVER:-0}" 2>/dev/null || true; rm -f "${DIR}/vm/disk.qcow2"; }
trap cleanup EXIT

python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${DIR}/www" > "${LOG}/http.log" 2>&1 &
SERVER=$!
"${DEVVM}" start
wait_ssh || { echo "FAIL boot" | tee "${LOG}/result.txt"; exit 1; }
wait_session || true
sleep 20
record 0-base
step=0
for build in ${BUILDS}; do
    step=$((step + 1))
    name="${build##*/}"
    # A flat repository of exactly that build, trusted for this test.
    install -d "${DIR}/www/${name}"
    cp --reflink=auto "${build}"/*.deb "${DIR}/www/${name}/"
    rm -f "${DIR}/www/${name}"/*-dbgsym_*.deb
    CONTAINER_VOLUMES="${DIR}/www/${name}:/repo" "${REPO_ROOT}/build/scripts/container.sh" run \
        bash -c 'cd /repo && apt-ftparchive packages . > Packages' > "${LOG}/step-${step}-repo.txt" 2>&1
    vm "sudo sh -c 'for f in /etc/apt/sources.list.d/${ID}*.sources; do [ -e \"\$f\" ] || continue; grep -q \"^Enabled: no\" \"\$f\" || echo \"Enabled: no\" >> \"\$f\"; done
        echo \"deb [trusted=yes] http://10.0.2.2:${HTTP_PORT}/${name}/ ./\" > /etc/apt/sources.list.d/walk.list'
        sudo apt-get update -q; LC_ALL=C apt-get -s full-upgrade | grep -E '^(Remv|Inst ${ID})|upgraded'" > "${LOG}/step-${step}-sim.txt" 2>&1
    push_helpers
    session "systemctl --user stop walk-updates.service" >/dev/null 2>&1
    session "systemd-run --user --quiet --collect --unit=walk-updates ${ID}-settings kcm_${ID}_updates" >/dev/null 2>&1
    sleep 15
    how=apt
    for _ in $(seq 20); do
        if names | grep -q $'^button\tRestart and Update$'; then how=gui; break; fi
        sleep 3
    done
    if [[ "${how}" == gui ]]; then
        press "Restart and Update" >/dev/null 2>&1; sleep 3; press "Restart and Update" >/dev/null 2>&1
        if wait_down; then
            wait_ssh; wait_session || true; sleep 25
        else
            how="gui-no-restart"
        fi
    fi
    if [[ "${how}" != gui ]]; then
        vm "sudo DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold full-upgrade" > "${LOG}/step-${step}-apt.txt" 2>&1
        vm "sudo systemctl reboot" >/dev/null 2>&1
        wait_down; wait_ssh; wait_session || true; sleep 25
    fi
    echo "step ${step} ${name}: ${how}" >> "${LOG}/steps.txt"
    record "${step}-${name}"
done
if grep -A4 '^libkwin6:' "${LOG}/step-${step}-${name}.txt" | grep -Eq '^ +(\*\*\* )?4:6\.3\.6-1\+deb13u1 990'; then
    echo "PASS pin active after ${step} steps" | tee "${LOG}/result.txt"
    exit 0
fi
echo "FAIL pin not active after ${step} steps" | tee "${LOG}/result.txt"
exit 1
