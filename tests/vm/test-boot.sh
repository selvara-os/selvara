#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Boots the live ISO in QEMU and checks that it reaches the desktop
# (docs/brief.md section 7, item 5). amd64 boots with UEFI and with BIOS, on
# KVM when available; arm64 boots with UEFI under emulation (slow).
# A boot passes when the serial console shows the login prompt (the system
# is up) and, a minute later, the screen is not blank (the session drew
# its surfaces). Logs and screenshots go to out/test/.
# Usage: tests/vm/test-boot.sh amd64|arm64 (or make test-boot ARCH=...)
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ARCH="${1:-amd64}"
ISO="${OUT_DIR}/iso/${DISTRO_ISO_NAME}-${ARCH}.iso"
TEST_DIR="${OUT_DIR}/test"
QMP_PY="${REPO_ROOT}/build/devvm/qmp.py"

[[ -f "${ISO}" ]] || die "no ISO at ${ISO}: build it with 'sudo make iso ARCH=${ARCH}'"
install -d "${TEST_DIR}"

first_file() {
    local candidate
    for candidate in "$@"; do
        [[ -r "${candidate}" ]] && { printf '%s\n' "${candidate}"; return 0; }
    done
    return 1
}

# Mean pixel deviation of a PPM screenshot: near 0 for a blank screen.
screen_variation() {
    python3 -I - "$1" <<'PY'
import sys
with open(sys.argv[1], "rb") as f:
    data = f.read()
parts = data.split(b"\n", 3)
pixels = parts[3]
step = max(1, len(pixels) // 200000)
values = pixels[::step]
mean = sum(values) / len(values)
print(int(sum(abs(v - mean) for v in values) / len(values)))
PY
}

boot() {
    local mode="$1" timeout="$2" serial qmp screenshot pid deadline
    local qemu firmware=() machine accel cpu_model gpu
    serial="${TEST_DIR}/${ARCH}-${mode}-serial.log"
    qmp="${TEST_DIR}/${ARCH}-${mode}.qmp"
    screenshot="${TEST_DIR}/${ARCH}-${mode}.ppm"
    rm -f "${serial}" "${qmp}" "${screenshot}"

    if [[ "${ARCH}" == amd64 ]]; then
        qemu="qemu-system-x86_64"
        machine="q35"
        accel=$([[ -w /dev/kvm ]] && echo kvm || echo tcg)
        if [[ "${mode}" == uefi ]]; then
            local code vars
            code="$(first_file /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/OVMF/OVMF_CODE_4M.fd)" || die "no OVMF firmware"
            vars="${TEST_DIR}/${ARCH}-vars.fd"
            cp "$(first_file /usr/share/edk2/x64/OVMF_VARS.4m.fd /usr/share/OVMF/OVMF_VARS_4M.fd)" "${vars}"
            firmware=(-drive "if=pflash,format=raw,unit=0,readonly=on,file=${code}" -drive "if=pflash,format=raw,unit=1,file=${vars}")
        fi
        cpu_model=$([[ "${accel}" == kvm ]] && echo host || echo max)
        # A plain VGA card drawn on with the CPU, like an old PC without 3D
        # drivers and the dev VM's software profile (ADR-0174).
        gpu=VGA
    else
        qemu="qemu-system-aarch64"
        machine="virt"
        accel=tcg
        local code
        code="$(first_file /usr/share/edk2/aarch64/QEMU_EFI.fd /usr/share/qemu-efi-aarch64/QEMU_EFI.fd)" || die "no aarch64 UEFI firmware (CachyOS: edk2-aarch64)"
        firmware=(-bios "${code}")
        cpu_model=max
        # The virt machine has no VGA.
        gpu=virtio-gpu-pci
    fi
    command -v "${qemu}" >/dev/null || die "${qemu} is not installed"

    log "booting ${ARCH} (${mode}, ${accel}), up to ${timeout} s"
    "${qemu}" -machine "${machine},accel=${accel}" -cpu "${cpu_model}" -smp 4 -m 4096 \
        "${firmware[@]}" \
        -drive "if=none,id=cd,format=raw,media=cdrom,readonly=on,file=${ISO}" \
        -device virtio-scsi-pci -device scsi-cd,drive=cd,bootindex=1 \
        -device "${gpu}" -device qemu-xhci -device usb-tablet -device usb-kbd \
        -netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
        -display none -serial "file:${serial}" \
        -qmp "unix:${qmp},server=on,wait=off" &
    pid=$!
    deadline=$((SECONDS + timeout))
    until grep -qE 'login: ?$|login:' "${serial}" 2>/dev/null; do
        if ! kill -0 "${pid}" 2>/dev/null; then
            die "QEMU exited before the system came up, see ${serial}"
        fi
        if (( SECONDS > deadline )); then
            kill "${pid}" 2>/dev/null || true
            die "no login prompt within ${timeout} s, see ${serial}"
        fi
        sleep 5
    done
    log "system up; waiting for the session"
    sleep 60
    python3 -I "${QMP_PY}" "${qmp}" screendump "{\"filename\": \"${screenshot}\"}" >/dev/null
    kill "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
    local variation
    variation="$(screen_variation "${screenshot}")"
    if (( variation < 4 )); then
        die "the screen is blank after boot (variation ${variation}), see ${screenshot}"
    fi
    log "pass: ${ARCH} ${mode} (screen variation ${variation}), screenshot ${screenshot}"
}

main() {
    if [[ "${ARCH}" == amd64 ]]; then
        boot uefi 600
        boot bios 600
    else
        boot uefi 5400
    fi
}

main "$@"
