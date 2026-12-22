#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Installation next to another boot manager (spec 4.3, ADR-0320, ADR-0324).
# For each case, on a disk with a stand-in boot manager that prints who it
# is on the serial port (tests/vm/dualboot/fixture.py), in QEMU with OVMF:
#   1. boots the live ISO, gives the stand-in its firmware entry as its own
#      installer would, records the entries and the EFI system partition;
#   2. installs through the installer's pages, sharing that partition;
#   3. starts the disk without the ISO and without a QEMU boot index, so
#      that the firmware follows its own boot order, and checks that the
#      other boot manager starts by default, that its files are byte for
#      byte as before, that our entry exists, comes after it and starts us
#      (from the other boot manager's menu and from the firmware), that
#      GRUB has "Other systems", and that what GRUB and shim updates run
#      (their postinst scripts) changes neither the order nor the
#      removable media path.
# Cases: opencore-entry, opencore-removable, windows (Secure Boot off: the
# stand-ins are not signed, as OpenCore usually is not), none (Secure Boot
# on: our behaviour without another system, unchanged).
# Results, screenshots and logs: out/dualboot/<case>/, summary in
# out/dualboot/report.txt.
# Usage: tests/vm/test-dualboot.sh [CASE...]
#        tests/vm/test-dualboot.sh fixtures [CASE...]   only make the disks
# DUALBOOT_HELPER_FROM_TREE=1 tests the tree's installer helper
# boot-entries with the ISO's installer.
# DUALBOOT_CHECK_ONLY=1 checks the systems the last run installed.
# DUALBOOT_GRUB_SHOTS=1 also photographs GRUB's Other systems submenu in
# English and Italian (opencore-entry and windows).
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DUALBOOT="${REPO_ROOT}/tests/vm/dualboot"
RESULTS="${OUT_DIR}/dualboot"
STATE="${DEV_STATE_DIR}/iso-test"
ISOTEST_ISO="${ISOTEST_ISO:-${OUT_DIR}/iso/${DISTRO_ISO_NAME}-amd64.iso}"
ISOTEST_USER="tester"
export ISOTEST_ISO ISOTEST_USER DISTRO_ID

"${REPO_ROOT}/tests/vm/ovmf.sh"
OVMF="${OUT_DIR}/cache/ovmf"
OVMF_DEB="${OUT_DIR}/cache/ovmf-deb/root/usr/share/OVMF"
# Firmware variables without keys: Secure Boot off.
[[ -r "${OVMF}/OVMF_VARS_4M.fd" ]] || cp -L "${OVMF_DEB}/OVMF_VARS_4M.fd" "${OVMF}/"
export ISOTEST_OVMF_CODE="${OVMF}/OVMF_CODE_4M.secboot.fd"

# The tree's boot-entries replaces the ISO's in the live system, so that a
# change to it is tested without a new ISO (DUALBOOT_HELPER_FROM_TREE=1).
if [[ -n "${DUALBOOT_HELPER_FROM_TREE:-}" ]]; then
    install -d "${RESULTS}"
    sed -e "s/@DISTRO_ID@/${DISTRO_ID}/g" -e "s/@DISTRO_NAME@/${DISTRO_NAME}/g" \
        -e "s/@DISTRO_MAINTAINER@/${DISTRO_MAINTAINER_NAME}/g" \
        "${REPO_ROOT}/packages/distro-installer/helpers/boot-entries" > "${RESULTS}/boot-entries"
    export DUALBOOT_HELPER="${RESULTS}/boot-entries"
fi

install -d -m 0700 "${STATE}"
[[ -f "${STATE}/user-password" ]] || (umask 077 && openssl rand -hex 8 > "${STATE}/user-password")
ISOTEST_PASSWORD="$(cat "${STATE}/user-password")"
ISOTEST_SSH_PUBKEY=""
export ISOTEST_PASSWORD ISOTEST_SSH_PUBKEY

# The fixtures are made once in the build container, with its own apt
# state (no build lock needed), and kept while fixture.py is unchanged.
make_fixture() {
    local case="$1" dir="${RESULTS}/$1/fixture"
    local stamp
    stamp="$(sha256sum "${DUALBOOT}/fixture.py" | cut -d' ' -f1)"
    if [[ -f "${dir}/disk.raw" && "$(cat "${dir}/stamp" 2>/dev/null)" == "${stamp}" ]]; then
        return 0
    fi
    rm -rf "${dir}"
    install -d "${dir}"
    # shellcheck disable=SC2016  # expanded by the container's bash
    "${REPO_ROOT}/build/scripts/container.sh" run env DISTRO_ID="${DISTRO_ID}" bash -c '
        set -euo pipefail
        mkdir -p /tmp/apt-state/lists/partial /tmp/apt-cache/archives/partial
        apt() { apt-get -q -o Dir::State=/tmp/apt-state -o Dir::Cache=/tmp/apt-cache \
            -o Dir::State::status=/var/lib/dpkg/status "$@"; }
        apt update -qq
        DEBIAN_FRONTEND=noninteractive apt install -y -qq --no-install-recommends \
            grub-efi-amd64-bin dosfstools gdisk mtools >/dev/null
        python3 /src/tests/vm/dualboot/fixture.py "$1" "$2"' fixture "${case}" "/src/out/dualboot/${case}/fixture"
    printf '%s\n' "${stamp}" > "${dir}/stamp"
}

# Secure Boot off for the unsigned stand-ins, on (Microsoft keys) without
# another system.
set_firmware() {
    if [[ "$1" == none ]]; then
        export ISOTEST_OVMF_VARS="${OVMF}/OVMF_VARS_4M.ms.fd"
    else
        export ISOTEST_OVMF_VARS="${OVMF}/OVMF_VARS_4M.fd"
    fi
}

results=()
record() {
    results+=("$(printf '%-20s %-4s %s' "$1" "$2" "$3")")
}

run_case() {
    local case="$1" dir="${RESULTS}/$1"
    # DUALBOOT_CHECK_ONLY=1 checks the system the last run installed (same
    # disk and firmware variables) without installing again.
    if [[ -n "${DUALBOOT_CHECK_ONLY:-}" && -f "${dir}/disk.qcow2" && -d "${dir}/uefi/vm" ]]; then
        set_firmware "${case}"
        export DUALBOOT_DIR="${dir}"
        if ! python3 -I "${DUALBOOT}/dualboot.py" check "${case}"; then
            record "${case}" FAIL "installed system (see ${dir})"
            return 1
        fi
        record "${case}" ok "it starts by default; ours from it and from the firmware; updates keep the order"
        return 0
    fi
    make_fixture "${case}"
    # A fresh disk and fresh firmware variables for every run.
    rm -rf "${dir}/uefi" "${dir}"/*.txt "${dir}"/*.log "${dir}/disk.qcow2"
    install -d "${dir}/uefi/vm"
    qemu-img convert -q -O qcow2 "${dir}/fixture/disk.raw" "${dir}/disk.qcow2"
    cp "${dir}/fixture/fixture.json" "${dir}/"
    set_firmware "${case}"
    export DUALBOOT_DIR="${dir}"
    if ! python3 -I "${DUALBOOT}/dualboot.py" install "${case}"; then
        record "${case}" FAIL "install (see ${dir})"
        return 1
    fi
    record "${case}" ok "installed next to it; its files unchanged"
    # DUALBOOT_EXPLORE=disk stops at the disk page (to measure its places).
    [[ -z "${DUALBOOT_EXPLORE:-}" ]] || return 0
    if ! python3 -I "${DUALBOOT}/dualboot.py" check "${case}"; then
        record "${case}" FAIL "installed system (see ${dir})"
        return 1
    fi
    record "${case}" ok "it starts by default; ours from it and from the firmware; updates keep the order"
}

only_fixtures=""
if [[ "${1:-}" == fixtures ]]; then
    only_fixtures=1
    shift
fi
cases=("$@")
(( ${#cases[@]} > 0 )) || cases=(opencore-entry opencore-removable windows none)
if [[ -n "${only_fixtures}" ]]; then
    for case in "${cases[@]}"; do
        make_fixture "${case}"
    done
    exit 0
fi
[[ -f "${ISOTEST_ISO}" ]] || die "no ISO at ${ISOTEST_ISO}: run make iso ARCH=amd64"
status=0
install -d "${RESULTS}"
for case in "${cases[@]}"; do
    run_case "${case}" || status=1
done
printf '%s\n' "${results[@]}" | tee -a "${RESULTS}/report.txt"
exit "${status}"
