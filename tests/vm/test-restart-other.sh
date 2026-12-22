#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# "Restart into Windows" on an installed system in QEMU (ADR-0483): UEFI
# with the dual-boot test's stand-ins of Windows Boot Manager and OpenCore,
# BIOS with a stand-in of Windows that os-prober finds, and without another
# system; each check also run once against a deliberately broken case
# (tests/vm/restart-other/restart.py has the details).
#
# Usage: tests/vm/test-restart-other.sh [STAGE...]
#        (default: uefi uefi-broken uefi-none bios-none bios)
#
# Needs an installed system: RESTART_BASE (default
# out/iso-test/uefi/vm/disk.qcow2 of the main checkout, from make
# test-install), never written: it is copied with reflinks (Btrfs) or read
# through a qcow2 overlay of that copy, both in out/restart/, which are
# deleted when every stage passed. Needs the packages distro-base,
# distro-design, distro-shell and distro-artwork in out/packages, and
# out/beta1/shots/restart-windows/greeter-clicks.txt (or RESTART_CLICKS) from
# tests/restart-other/shots.sh (where the login screen's button is).
# Every virtual machine holds RESTART_VM_LOCK (default the main checkout's
# out/.vm.lock), as the other tests do.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${OUT_DIR}/restart"
MAIN_OUT="${RESTART_MAIN_OUT:-$(dirname "$(git -C "${REPO_ROOT}" rev-parse --path-format=absolute --git-common-dir)")/out}"
BASE="${RESTART_BASE:-${MAIN_OUT}/iso-test/uefi/vm/disk.qcow2}"
LOCK="${RESTART_VM_LOCK:-${MAIN_OUT}/.vm.lock}"
STATE="${DEV_STATE_DIR}/iso-test"
stages=("$@")
(( ${#stages[@]} > 0 )) || stages=(uefi uefi-broken uefi-none bios-none bios)

[[ -r "${BASE}" ]] || die "no installed system at ${BASE}"
clicks="${RESTART_CLICKS:-${OUT_DIR}/beta1/shots/restart-windows/greeter-clicks.txt}"
[[ -r "${clicks}" ]] || die "no ${clicks}: run tests/restart-other/shots.sh first"
for package in base design shell artwork; do
    compgen -G "${OUT_DIR}/packages/distro-${package}/${DISTRO_ID}-${package}_*_*.deb" >/dev/null \
        || die "distro-${package} is not built"
done

"${REPO_ROOT}/tests/vm/ovmf.sh"
OVMF="${OUT_DIR}/cache/ovmf"
[[ -r "${OVMF}/OVMF_VARS_4M.fd" ]] || cp -L "${OUT_DIR}/cache/ovmf-deb/root/usr/share/OVMF/OVMF_VARS_4M.fd" "${OVMF}/"
# Secure Boot off: the stand-ins are not signed.
export ISOTEST_OVMF_CODE="${OVMF}/OVMF_CODE_4M.secboot.fd" ISOTEST_OVMF_VARS="${OVMF}/OVMF_VARS_4M.fd"
export ISOTEST_USER="tester" DISTRO_ID RESTART_DIR="${DIR}"
ISOTEST_PASSWORD="$(cat "${STATE}/user-password")"
export ISOTEST_PASSWORD
install -d "${DIR}"
cp "${clicks}" "${DIR}/"

# The other systems' disks and the disk of packages, made in the build
# container with a private apt state.
if [[ ! -f "${DIR}/files.img" || ! -f "${DIR}/other-uefi.raw" || -n "${RESTART_NEW_FIXTURES:-}" ]]; then
    rm -rf "${DIR}/debs"
    install -d "${DIR}/debs"
    for package in base design shell artwork; do
        find "${OUT_DIR}/packages/distro-${package}" -maxdepth 1 -name "${DISTRO_ID}-${package}_*.deb" -exec cp {} "${DIR}/debs/" \;
    done
    # shellcheck disable=SC2016  # expanded by the container's bash
    "${REPO_ROOT}/build/scripts/container.sh" run env DISTRO_ID="${DISTRO_ID}" bash -c '
        set -euo pipefail
        mkdir -p /tmp/apt-state/lists/partial /tmp/apt-cache/archives/partial
        apt() { apt-get -q -o Dir::State=/tmp/apt-state -o Dir::Cache=/tmp/apt-cache \
            -o Dir::State::status=/var/lib/dpkg/status "$@"; }
        apt update -qq
        DEBIAN_FRONTEND=noninteractive apt install -y -qq --no-install-recommends \
            grub-efi-amd64-bin dosfstools gdisk mtools e2fsprogs fdisk >/dev/null
        cd /src/out/restart/debs
        apt download gdisk grub-pc-bin os-prober pkexec >/dev/null
        python3 /src/tests/vm/restart-other/fixture.py /src/out/restart /src/out/restart/debs'
fi

# The installed system: a reflink copy (nothing written to the original,
# whatever runs on it later), read through an overlay.
if [[ ! -f "${DIR}/overlay.qcow2" ]]; then
    flock "${LOCK}" cp --reflink=always "${BASE}" "${DIR}/base.qcow2"
    qemu-img create -q -f qcow2 -b "${DIR}/base.qcow2" -F qcow2 "${DIR}/overlay.qcow2"
    rm -rf "${DIR}"/uefi "${DIR}"/bios "${DIR}/report.txt"
fi

wait_for_builds() {
    while podman ps --format '{{.Command}}' | grep -v 'sleep infinity' | grep -q .; do
        log "a build or lint container runs: waiting"
        sleep 20
    done
}

status=0
for stage in "${stages[@]}"; do
    wait_for_builds
    log "stage ${stage}"
    if ! flock "${LOCK}" python3 -I "${REPO_ROOT}/tests/vm/restart-other/restart.py" "${stage}"; then
        status=1
    fi
    pgrep -f "qemu-system.*${DIR}/" >/dev/null && die "a virtual machine of the test is still running"
done
cat "${DIR}/report.txt"
if (( status == 0 )) && [[ -z "${RESTART_KEEP:-}" ]]; then
    rm -f "${DIR}/overlay.qcow2" "${DIR}/base.qcow2"
fi
exit "${status}"
