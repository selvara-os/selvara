#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs one script inside a graphical session of a VM and brings its output
# back: for investigations (a crash, a handler, a dialog) that need a real
# session of an installed system, not for pass/fail gates.
#
# The VM is a reflink copy of an installed system (the base is never
# written). Built packages of a folder can be installed first; the VM then
# restarts so that the new session code runs. The script runs as the test
# user with the session's environment (XDG_RUNTIME_DIR, WAYLAND_DISPLAY,
# DBUS_SESSION_BUS_ADDRESS); its output is log/probe.txt, and a screenshot
# taken at the end is log/probe.png (software GPU only).
#
# Usage (one VM slot):
#   PROBE_DIR=/scratch PROBE_BASE=/base PROBE_SCRIPT=/path/probe.sh \
#     [PROBE_DEBS=/debs] [PROBE_AFTER=SECONDS] VM_SLOTS=3 build/scripts/vm-slot.sh tests/vm/vm-probe.sh
# PROBE_BASE holds disk.qcow2 and efivars.fd. PROBE_DEBS: every .deb of that
# folder is installed with dpkg -i first. PROBE_UPLOAD: a folder whose files
# are copied to /tmp/upload in the guest for the script to use (nothing is
# installed). PROBE_AFTER: seconds to wait after
# the script before the screenshot (default 3).
# shellcheck disable=SC2016,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${PROBE_DIR:?PROBE_DIR: the scratch folder}"
BASE_DIR="${PROBE_BASE:?PROBE_BASE: folder with disk.qcow2 and efivars.fd}"
SCRIPT="${PROBE_SCRIPT:?PROBE_SCRIPT: the script to run in the session}"
DEBS="${PROBE_DEBS:-}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
[[ -r "${SCRIPT}" ]] || die "no script ${SCRIPT}"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*

vm() { timeout "${VM_TIMEOUT:-900}" "${DEVVM}" ssh "$@"; }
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

# A VM that is still shutting down in this slot: wait for it (up to 3 minutes).
for _ in $(seq 18); do
    timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1 || break
    sleep 10
done
if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
wait_session || die "the session did not start"
sleep 15

if [[ -n "${DEBS}" ]]; then
    vm "mkdir -p /tmp/probedebs"
    for deb in "${DEBS}"/*.deb; do
        "${DEVVM}" ssh "cat > /tmp/probedebs/$(basename "${deb}")" < "${deb}"
    done
    vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i /tmp/probedebs/*.deb" > "${LOG}/install.txt" 2>&1 || { tail -n 15 "${LOG}/install.txt"; die "the packages did not install"; }
    vm "sudo systemctl reboot" >/dev/null 2>&1
    sleep 30
    if ! wait_ssh || ! wait_session; then die "the VM did not come back"; fi
    sleep 25
fi

if [[ -n "${PROBE_UPLOAD:-}" ]]; then
    vm "mkdir -p /tmp/upload"
    for file in "${PROBE_UPLOAD}"/*; do
        "${DEVVM}" ssh "cat > /tmp/upload/$(basename "${file}")" < "${file}"
    done
fi
"${DEVVM}" ssh "cat > /tmp/probe.sh" < "${SCRIPT}"
vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; bash /tmp/probe.sh" > "${LOG}/probe.txt" 2>&1
echo "probe exit $?" >> "${LOG}/probe.txt"
# Pictures the script took inside the session (/tmp/shot-*.png) come back too.
for name in $(vm "ls /tmp | grep -E '^shot-.*[.]png$'" 2>/dev/null); do
    "${DEVVM}" ssh "cat /tmp/${name}" > "${LOG}/${name}"
done
sleep "${PROBE_AFTER:-3}"
"${DEVVM}" screenshot "${LOG}/probe.png" >/dev/null 2>&1
vm "sudo systemctl poweroff" >/dev/null 2>&1
for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
echo "done; output in ${LOG}/probe.txt"
