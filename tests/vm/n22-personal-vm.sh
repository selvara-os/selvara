#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Keeps one test VM of the installed system (a reflink copy of the golden
# disk) up for Nightly 2.2 "personal" checks. Run it through
# build/scripts/vm-slot.sh; it installs the .deb files given in N22_DEBS,
# writes env.sh (the variables tests/vm/n22-personal-checks.sh sources) and
# stays until the file "stop" appears in N22_DIR.
#   N22_DIR   scratch folder (vm/ is made in it)
#   N22_DEBS  the .deb files to install, separated by spaces
set -uo pipefail
# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config
DIR="${N22_DIR:?N22_DIR}"
GOLD="${MAIN_ROOT}/out/iso-test/uefi/vm"
rm -rf "${DIR}/vm" "${DIR}/stop"
install -d "${DIR}/vm"
cp --reflink=auto "${GOLD}/disk.qcow2" "${GOLD}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
cleanup() { "${DEVVM}" stop >/dev/null 2>&1 || true; rm -f "${DIR}/env.sh"; }
trap cleanup EXIT
"${DEVVM}" start
for _ in $(seq 90); do timeout 20 "${DEVVM}" ssh true 2>/dev/null && break; sleep 5; done
# shellcheck disable=SC2086
"${DEVVM}" install ${N22_DEBS} > "${DIR}/install.log" 2>&1
cat > "${DIR}/env.sh" <<ENV
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" DEVVM_SLOT="${DEVVM_SLOT:-1}" ISOTEST_USER="${ISOTEST_USER}"
ENV
while [[ ! -e "${DIR}/stop" ]]; do sleep 5; done
