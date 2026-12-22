#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The removable boot fallback (Nightly 2, P0-4, ADR-0540) on an installed
# system in QEMU with Secure Boot: the cases of
# tests/vm/efi-fallback/guest.sh run inside the guest (created, foreign file
# left alone, hand copy adopted, shim update through the dpkg trigger,
# OpenCore stand-in), then the computer starts again with an empty
# firmware variable store, so the only way to the system is
# EFI/BOOT/BOOTX64.EFI, and must reach the login screen.
#
# Usage: tests/vm/test-efi-fallback.sh
#
# Needs the installed system EFIFB_BASE (default out/iso-test/uefi/vm/disk.qcow2
# of the main checkout, from make test-install), copied with reflinks into
# out/efifb/ and never written, its variable store EFIFB_VARS (default the
# one next to it), and the package distro-base in out/packages. Holds
# EFIFB_VM_LOCK (default the main checkout's out/.vm.lock).
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${OUT_DIR}/efifb"
MAIN_OUT="${EFIFB_MAIN_OUT:-$(dirname "$(git -C "${REPO_ROOT}" rev-parse --path-format=absolute --git-common-dir)")/out}"
BASE="${EFIFB_BASE:-${MAIN_OUT}/iso-test/uefi/vm/disk.qcow2}"
VARS="${EFIFB_VARS:-$(dirname "${BASE}")/efivars.fd}"
LOCK="${EFIFB_VM_LOCK:-${MAIN_OUT}/.vm.lock}"
STATE="${DEV_STATE_DIR}/iso-test"
PORT=2291
OVMF="${MAIN_OUT}/cache/ovmf"
SSH=(ssh -i "${STATE}/id_ed25519" -p "${PORT}" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -o LogLevel=ERROR -o ConnectTimeout=5 tester@127.0.0.1)

[[ -r "${BASE}" && -r "${VARS}" ]] || die "no installed system at ${BASE}"
compgen -G "${OUT_DIR}/packages/distro-base/${DISTRO_ID}-base_*_all.deb" >/dev/null || die "distro-base is not built"
install -d "${DIR}"
rm -f "${DIR}/disk.qcow2" "${DIR}/vars-"*.fd
cp --reflink=always "${BASE}" "${DIR}/disk.qcow2"
cp "${VARS}" "${DIR}/vars-installed.fd"
cp "${OVMF}/OVMF_VARS_4M.ms.fd" "${DIR}/vars-empty.fd"

boot() {
    local vars="$1"
    : > "${DIR}/serial.log"
    qemu-system-x86_64 -name efifb -machine q35,accel=kvm,smm=on -cpu host -smp 2 -m 4096 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=${OVMF}/OVMF_CODE_4M.secboot.fd" \
        -drive "if=pflash,format=raw,unit=1,file=${vars}" \
        -drive "if=none,id=d0,format=qcow2,file=${DIR}/disk.qcow2" -device virtio-blk-pci,drive=d0,bootindex=1 \
        -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:${PORT}-:22" -device virtio-net-pci,netdev=n0 \
        -device VGA,xres=1280,yres=800 -display none -qmp "unix:${DIR}/qmp.sock,server=on,wait=off" \
        -serial "file:${DIR}/serial.log" &
    QEMU_PID=$!
}

wait_ssh() {
    local waited=0
    until "${SSH[@]}" true 2>/dev/null; do
        kill -0 "${QEMU_PID}" 2>/dev/null || die "QEMU exited"
        sleep 5
        waited=$((waited + 5))
        (( waited < ${1:-300} )) || return 1
    done
}

stop() {
    "${SSH[@]}" 'sudo systemctl poweroff' 2>/dev/null || true
    wait "${QEMU_PID}" 2>/dev/null || true
}

run() {
    exec 9>"${LOCK}"
    flock 9
    boot "${DIR}/vars-installed.fd"
    wait_ssh || die "the installed system did not start"
    scp -q -i "${STATE}/id_ed25519" -P "${PORT}" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        "${OUT_DIR}/packages/distro-base/${DISTRO_ID}-base_"*_all.deb "${REPO_ROOT}/tests/vm/efi-fallback/guest.sh" tester@127.0.0.1:/tmp/
    "${SSH[@]}" 'sudo install -m 0755 /tmp/guest.sh /root/guest.sh; sudo cp /tmp/selvara-base_*_all.deb /root/' || die "copy failed"
    "${SSH[@]}" 'sudo bash /root/guest.sh' | tee "${DIR}/guest.log"
    grep -q '^RESULT: all ok$' "${DIR}/guest.log" || die "a guest case failed (${DIR}/guest.log)"
    stop

    log "starting again with an empty variable store: only the removable path can start the system"
    boot "${DIR}/vars-empty.fd"
    wait_ssh 400 || die "the system did not start through EFI/BOOT/BOOTX64.EFI"
    "${SSH[@]}" 'ls /sys/firmware/efi >/dev/null && echo "EFI boot, boot entry: $(sudo efibootmgr 2>/dev/null | grep -i BootCurrent)"'
    stop
    log "the removable boot fallback works"
}

run
