#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Guide walkthrough harness (Nightly 3, for Selvara Guide, Block 9 items 2 and 7).
#
# Replays the steps of guide files (tests/vm/walk/guides/*.md, format in
# walk.py) in a VM with real input and takes the screenshots, light and dark,
# English and Italian. A step that does not match the UI fails the run.
#
# Usage (always through build/scripts/vm-slot.sh, DEVVM_GPU=software for
# screenshots):
#   walk.sh start BASE_DIR WORK_DIR   copy BASE_DIR (disk.qcow2, efivars.fd,
#                                     known_hosts) into WORK_DIR/vm, boot it,
#                                     push the helpers
#   walk.sh run WORK_DIR OUT_DIR [walk.py options] GUIDE...
#   walk.sh stop WORK_DIR
#   walk.sh all BASE_DIR WORK_DIR OUT_DIR [walk.py options] GUIDE...
#                                     start, run, stop (stops also on failure)
# The VM is a copy: the base is never written.
set -euo pipefail

# shellcheck source=../../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config

HERE="${REPO_ROOT}/tests/vm/walk"
UPD="${REPO_ROOT}/tests/vm/update"
MIGTEST="${REPO_ROOT}/tests/migration"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
export DEVVM_INSTANCE=uefi ISOTEST_USER="${ISOTEST_USER:-tester}"

vm() { timeout 180 "${DEVVM}" ssh "$@"; }

cmd_start() {
    local base="${1:?BASE_DIR}" work="${2:?WORK_DIR}"
    [[ -r "${base}/disk.qcow2" && -r "${base}/efivars.fd" ]] || die "no disk in ${base}"
    export DEVVM_VM_DIR="${work}/vm"
    rm -rf "${work}/vm"
    install -d "${work}/vm"
    cp --reflink=auto "${base}/disk.qcow2" "${base}/efivars.fd" "${work}/vm/"
    [[ ! -r "${base}/known_hosts" ]] || cp "${base}/known_hosts" "${work}/vm/"
    chmod 644 "${work}"/vm/*
    "${DEVVM}" start
    local i
    for i in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    vm true 2>/dev/null || die "no SSH after boot"
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" > /dev/null 2>&1 && break
        sleep 3
    done
    vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" > /dev/null 2>&1 || die "no desktop session"
    sleep 20
    vm "mkdir -p /tmp/ui-test"
    local f
    for f in press.py names.py extents.py; do vm "cat > /tmp/ui-test/${f}" < "${UPD}/${f}"; done
    vm "cat > /tmp/ui-test/states.py" < "${HERE}/states.py"
    vm "cat > /tmp/ui-test/guest.py" < "${MIGTEST}/guest.py"
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
    echo "VM up: $(vm "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-base")"
}

cmd_run() {
    local work="${1:?WORK_DIR}" out="${2:?OUT_DIR}"
    shift 2
    export DEVVM_VM_DIR="${work}/vm"
    python3 -I "${HERE}/walk.py" --out "${out}" --devvm "${DEVVM}" --distro-id "${DISTRO_ID}" \
        --distro-name "${DISTRO_NAME}" --po-dir "${REPO_ROOT}/packages/distro-settings/po" \
        --user "${ISOTEST_USER}" "$@"
}

cmd_stop() {
    export DEVVM_VM_DIR="${1:?WORK_DIR}/vm"
    "${DEVVM}" stop > /dev/null 2>&1 || true
}

case "${1:-}" in
    start) shift; cmd_start "$@" ;;
    run) shift; cmd_run "$@" ;;
    stop) shift; cmd_stop "$@" ;;
    all)
        shift
        base="${1:?}" work="${2:?}" out="${3:?}"
        shift 3
        trap 'cmd_stop "${work}"' EXIT
        cmd_start "${base}" "${work}"
        cmd_run "${work}" "${out}" "$@"
        ;;
    *) sed -n 12,23p "${BASH_SOURCE[0]}" >&2; exit 2 ;;
esac
