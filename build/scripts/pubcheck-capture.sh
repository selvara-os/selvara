#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Captures the package state of a released system, once, for pubcheck.sh:
# boots a reflink copy of a VM disk, copies out the dpkg status, the apt
# extended states and /etc/apt (sources, preferences, configuration), and
# stops the VM. The disk is never modified.
#
# Usage: build/scripts/vm-slot.sh build/scripts/pubcheck-capture.sh NAME DISKDIR
#   NAME      the release the system is, e.g. 2.2 or 2.2.1
#   DISKDIR   folder with disk.qcow2 and efivars.fd
# The result is out/pubcheck/fixtures/NAME/{status,extended_states,etc-apt.tar,arch}.
# The status file lists packages only; it holds nothing about the user.
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

NAME="${1:?usage: pubcheck-capture.sh NAME DISKDIR}"
SRC="${2:?usage: pubcheck-capture.sh NAME DISKDIR}"
[[ "${NAME}" =~ ^[0-9][0-9.]*(-[a-z]+)?$ ]] || die "NAME '${NAME}' is a release number such as 2.2.1, or one with a word for a state of it (2.2.1-half)"
[[ -r "${SRC}/disk.qcow2" && -r "${SRC}/efivars.fd" ]] || die "no disk.qcow2 and efivars.fd in ${SRC}"

DEST="${OUT_DIR}/pubcheck/fixtures/${NAME}"
RUN="${OUT_DIR}/pubcheck/run-capture-${NAME}"
rm -rf "${RUN}"
install -d "${DEST}" "${RUN}"
cp --reflink=auto "${SRC}/disk.qcow2" "${SRC}/efivars.fd" "${RUN}/"
[[ ! -r "${SRC}/known_hosts" ]] || cp "${SRC}/known_hosts" "${RUN}/"
chmod 644 "${RUN}"/*

export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${RUN}" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
vm() { timeout 120 "${DEVVM}" ssh "$@"; }
cleanup() { "${DEVVM}" stop >/dev/null 2>&1 || true; rm -rf "${RUN}"; }
trap cleanup EXIT

"${DEVVM}" start >/dev/null
ready=0
for _ in $(seq 90); do
    if vm true 2>/dev/null; then ready=1; break; fi
    sleep 5
done
(( ready )) || die "the VM of ${SRC} did not answer"

vm "cat /var/lib/dpkg/status" > "${DEST}/status"
vm "cat /var/lib/apt/extended_states" > "${DEST}/extended_states"
vm "dpkg --print-architecture; dpkg --print-foreign-architectures" > "${DEST}/arch"
vm "sudo tar -C / -c etc/apt" > "${DEST}/etc-apt.tar"
vm "cat /etc/os-release; dpkg-query -W '${DISTRO_ID}-base' kwin-wayland" > "${DEST}/info.txt"
vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
log "captured ${NAME}: $(grep -c '^Package:' "${DEST}/status") packages, $(tr '\n' ' ' < "${DEST}/arch")"
