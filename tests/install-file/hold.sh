#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Starts a copy of the installed system in the dev VM, installs the given
# .deb files on it and keeps the VM (and the VM slot) until the file
# $HOLD_DIR/release exists; then it stops the VM and deletes the copy.
# Run it through build/scripts/vm-slot.sh. While it runs, drive the VM with
# the slot it writes to $HOLD_DIR/slot:
#   DEVVM_SLOT=$(cat $HOLD_DIR/slot) DEVVM_INSTANCE=uefi DEVVM_VM_DIR=$HOLD_DIR build/devvm/devvm.sh ssh CMD
#
# Usage: HOLD_DIR=DIR hold.sh DEB...    (DIR holds disk.qcow2 and efivars.fd)
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

: "${HOLD_DIR:?set HOLD_DIR}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${HOLD_DIR}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
printf '%s\n' "${DEVVM_SLOT:-1}" > "${HOLD_DIR}/slot"
rm -f "${HOLD_DIR}/release" "${HOLD_DIR}/ready"

cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1 || true
    rm -f "${HOLD_DIR}"/*.qcow2
}
trap cleanup EXIT

"${DEVVM}" start >/dev/null
waited=0
until "${DEVVM}" ssh true >/dev/null 2>&1; do
    sleep 5
    waited=$((waited + 5))
    (( waited < 600 )) || { echo "no SSH in 600 s" > "${HOLD_DIR}/failed"; exit 1; }
done
"${DEVVM}" ssh "timeout 300 systemctl is-system-running --wait" >/dev/null 2>&1 || true
if (( $# > 0 )); then
    "${DEVVM}" install "$@" > "${HOLD_DIR}/install.log" 2>&1 || { echo "install failed" > "${HOLD_DIR}/failed"; exit 1; }
    "${DEVVM}" ssh "sudo systemctl restart sddm" >/dev/null 2>&1 || true
    sleep 10
    until "${DEVVM}" ssh true >/dev/null 2>&1; do sleep 5; done
fi
touch "${HOLD_DIR}/ready"
until [[ -e "${HOLD_DIR}/release" ]]; do sleep 5; done
