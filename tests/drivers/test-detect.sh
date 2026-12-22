#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Unit test of the graphics card detection (ADR-0310, ADR-0314): runs
# gpu-detect and graphics-check from packages/distro-base/drivers against
# fake /sys trees, one per machine below, and checks their answers. Needs no
# root, no virtual machine and no container.
#
# Usage: tests/drivers/test-detect.sh        (exit status 1 on any failure)
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
. "${repo}/branding.env"
drivers="${repo}/packages/distro-base/drivers"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failed=0

# The scripts with the branding filled in, as the package build does.
mkdir -p "${work}/bin" "${work}/lists" "${work}/stub"
for script in gpu-detect graphics-check; do
    sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g" "${drivers}/${script}" > "${work}/bin/${script}"
    chmod +x "${work}/bin/${script}"
done
cp "${drivers}/nvidia-470.ids" "${drivers}/nvidia-newer.ids" "${work}/lists/"

# Stand-ins for the tools the scripts call. VIRT says what
# systemd-detect-virt answers; kwriteconfig6 and notify-send record their
# arguments.
cat > "${work}/stub/systemd-detect-virt" <<'STUB'
#!/bin/sh
for a in "$@"; do [ "$a" = --quiet ] && { [ "${VIRT:-none}" != none ]; exit; }; done
echo "${VIRT:-none}"; [ "${VIRT:-none}" != none ]
STUB
cat > "${work}/stub/kreadconfig6" <<'STUB'
#!/bin/sh
exit 0
STUB
cat > "${work}/stub/kwriteconfig6" <<'STUB'
#!/bin/sh
echo "kwriteconfig6 $*" >> "${CALLS}"
STUB
cat > "${work}/stub/notify-send" <<'STUB'
#!/bin/sh
echo "notify-send $*" >> "${CALLS}"
STUB
chmod +x "${work}/stub/"*

check() {
    # check NAME EXPECTED ACTUAL
    if [[ "$2" == "$3" ]]; then
        printf 'ok   %s\n' "$1"
    else
        printf 'FAIL %s: expected %s, got %s\n' "$1" "$2" "$3"
        failed=1
    fi
}

# machine NAME CARD...: a fresh fake tree; each CARD is
# slot,vendor:device,driver,boot_vga (driver "-" for none).
machine() {
    root="${work}/m-$1"
    shift
    rm -rf "${root}"
    mkdir -p "${root}/sys/bus/pci/devices" "${root}/sys/class/drm" "${root}/proc"
    echo "BOOT_IMAGE=/vmlinuz root=UUID=0 ro quiet" > "${root}/proc/cmdline"
    local n=0 card slot id drv boot dev
    for card in "$@"; do
        IFS=, read -r slot id drv boot <<< "${card}"
        dev="${root}/sys/bus/pci/devices/${slot}"
        mkdir -p "${dev}"
        echo 0x030000 > "${dev}/class"
        echo "0x${id%%:*}" > "${dev}/vendor"
        echo "0x${id#*:}" > "${dev}/device"
        echo "${boot}" > "${dev}/boot_vga"
        if [[ "${drv}" != - ]]; then
            mkdir -p "${root}/sys/bus/pci/drivers/${drv}"
            ln -s "${root}/sys/bus/pci/drivers/${drv}" "${dev}/driver"
            # Every driver except a missing one gives a DRM card.
            mkdir -p "${root}/sys/class/drm/card${n}"
            ln -s "${dev}" "${root}/sys/class/drm/card${n}/device"
            n=$((n + 1))
        fi
    done
}

detect() {
    # detect FIELD...: gpu-detect's answer in the current fake tree.
    local out
    out="$(env -i PATH="${work}/stub:/usr/bin:/bin" VIRT="${VIRT:-none}" \
        GPU_DETECT_TEST_ROOT="${root}" GPU_DETECT_TEST_LISTS="${work}/lists" "${work}/bin/gpu-detect")"
    eval "${out}"
    local field values=()
    for field in "$@"; do
        values+=("${!field}")
    done
    echo "${values[*]}"
}

effects() {
    # The profile graphics-check starts the user with: always full, the
    # animation level is never lowered automatically (ADR-0172); "offered"
    # when it offers to reduce the effects (no acceleration).
    CALLS="${work}/calls"
    : > "${CALLS}"
    env -i PATH="${work}/stub:/usr/bin:/bin" VIRT="${VIRT:-none}" CALLS="${CALLS}" LANG=en_US.UTF-8 \
        GPU_DETECT_TEST_ROOT="${root}" "${work}/bin/graphics-check"
    if grep -q 'AnimationLevel Reduced' "${CALLS}"; then echo reduced
    elif grep -q 'notify-send.*Reduce effects' "${CALLS}"; then echo offered
    else echo full; fi
}

F=(GPU_MODE GPU_CHOICE GPU_ID GPU_BOOT_ID)

echo "== Dell M6800 and other NVIDIA machines"
machine discrete 0000:01:00.0,10de:11b7,nouveau,1
check "Kepler alone (discrete mode), free driver" "discrete nvidia-470 10de:11b7 10de:11b7" "$(detect "${F[@]}")"
check "  full effects on the free driver, explained by driver-offer" full "$(effects)"
machine discrete-470 0000:01:00.0,10de:11b7,nvidia,1
check "Kepler alone on NVIDIA's 470 driver" "discrete nvidia-470" "$(detect GPU_MODE GPU_CHOICE)"
check "  full effects" full "$(effects)"
machine switchable 0000:00:02.0,8086:0416,i915,1 0000:01:00.0,10de:11b7,nouveau,0
check "switchable mode: HD 4600 starts, K4100M present" "hybrid nvidia-470 10de:11b7 8086:0416" "$(detect "${F[@]}")"
check "  NVIDIA card is not the boot card" 0 "$(detect GPU_BOOT)"
check "  full effects on the HD 4600" full "$(effects)"
machine switchable-470 0000:00:02.0,8086:0416,i915,1 0000:01:00.0,10de:11b7,nvidia,0
check "switchable mode with the 470 driver" "hybrid nvidia-470 nvidia i915" "$(detect GPU_MODE GPU_CHOICE GPU_DRIVER GPU_BOOT_DRIVER)"
machine integrated 0000:00:02.0,8086:0416,i915,1
check "integrated-only mode: no NVIDIA card" "none none  8086:0416" "$(detect "${F[@]}")"
check "  full effects" full "$(effects)"
machine noflag 0000:00:02.0,8086:0416,i915,0 0000:01:00.0,10de:11b7,nouveau,0
check "two cards, firmware flags neither: the integrated one starts" "hybrid 8086:0416" "$(detect GPU_MODE GPU_BOOT_ID)"
machine pascal 0000:00:02.0,8086:591b,i915,1 0000:01:00.0,10de:1c8d,nouveau,0
check "non-Kepler NVIDIA (GTX 1050 Mobile), switchable" "hybrid nvidia" "$(detect GPU_MODE GPU_CHOICE)"
check "  full effects" full "$(effects)"
machine ampere 0000:01:00.0,10de:2584,nouveau,1
check "Ampere (RTX 3050) alone: NVIDIA's newest driver" "discrete nvidia-newer" "$(detect GPU_MODE GPU_CHOICE)"
check "  full effects on nouveau (Ampere is not weak)" full "$(effects)"
newer="$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "${drivers}/nvidia-newer.ids" | head -n1 | tr -d '[:space:]' | tr A-F a-f)"
machine blackwell "0000:01:00.0,10de:${newer},-,1"
check "RTX 50 card (${newer}): NVIDIA's own driver" "discrete nvidia-newer" "$(detect GPU_MODE GPU_CHOICE)"
machine fermi 0000:01:00.0,10de:0dd1,nouveau,1
check "Fermi, older than Kepler: free driver" "discrete none" "$(detect GPU_MODE GPU_CHOICE)"
check "  full effects" full "$(effects)"

for pair in 17c8:nvidia 1d81:nvidia 1b80:nvidia 1e04:nvidia-newer 2184:nvidia-newer; do
    machine "gen-${pair%:*}" "0000:01:00.0,10de:${pair%:*},nouveau,1"
    check "generation boundary ${pair%:*}" "${pair#*:}" "$(detect GPU_CHOICE)"
done

echo "== Intel, AMD, no acceleration"
machine intel 0000:00:02.0,8086:3e92,i915,1
check "Intel only" "none none 8086:3e92" "$(detect GPU_MODE GPU_CHOICE GPU_BOOT_ID)"
check "  full effects" full "$(effects)"
machine amd 0000:05:00.0,1002:1638,amdgpu,1
check "AMD only (Cezanne)" "none none 1002:1638" "$(detect GPU_MODE GPU_CHOICE GPU_BOOT_ID)"
check "  full effects" full "$(effects)"
machine amd-hybrid 0000:05:00.0,1002:1638,amdgpu,1 0000:01:00.0,1002:73ff,amdgpu,0
check "AMD laptop with an AMD card: nothing for gpu-detect" "none none" "$(detect GPU_MODE GPU_CHOICE)"
check "  full effects" full "$(effects)"
machine none-driver 0000:00:02.0,8086:0416,-,1
check "no driver for the only card (no acceleration): offered, not imposed" offered "$(effects)"
machine simpledrm
mkdir -p "${root}/sys/devices/platform/simple-framebuffer.0/drivers/simpledrm" "${root}/sys/class/drm/card0"
ln -s "${root}/sys/devices/platform/simple-framebuffer.0/drivers/simpledrm" "${root}/sys/devices/platform/simple-framebuffer.0/driver"
ln -s "${root}/sys/devices/platform/simple-framebuffer.0" "${root}/sys/class/drm/card0/device"
check "only the firmware's framebuffer (simpledrm): offered, not imposed" offered "$(effects)"
check "  gpu-detect: no card" "none none " "$(detect GPU_MODE GPU_CHOICE GPU_BOOT_ID)"
VIRT=kvm
check "  but in a virtual machine: full effects" full "$(effects)"
unset VIRT

echo "== test override (virtual machines only)"
machine vm 0000:00:01.0,1234:1111,bochs-drm,1
check "no override in a virtual machine" "none 0" "$(VIRT=kvm detect GPU_MODE GPU_TEST)"
echo "10de:11b7" > "${root}/proc/cmdline.word"
echo "BOOT_IMAGE=/vmlinuz ro ${DISTRO_ID}.test-gpu=10de:11b7" > "${root}/proc/cmdline"
check "kernel word, one card: discrete Kepler" "discrete nvidia-470 1 1" "$(VIRT=kvm detect GPU_MODE GPU_CHOICE GPU_BOOT GPU_TEST)"
check "kernel word ignored outside a virtual machine" "none 0" "$(VIRT=none detect GPU_MODE GPU_TEST)"
fw="${root}/sys/firmware/qemu_fw_cfg/by_name/opt/org.${DISTRO_ID}/test-gpu"
mkdir -p "${fw}"
printf '8086:0416,10de:11b7' > "${fw}/raw"
check "firmware item, switchable mode" "hybrid nvidia-470 10de:11b7 8086:0416 0 1" "$(VIRT=kvm detect "${F[@]}" GPU_BOOT GPU_TEST)"
printf '8086:0416' > "${fw}/raw"
check "firmware item, integrated-only mode" "none none 8086:0416 1" "$(VIRT=kvm detect GPU_MODE GPU_CHOICE GPU_BOOT_ID GPU_TEST)"
printf '10de:11b7,8086:0416' > "${fw}/raw"
check "firmware item, discrete with an integrated card listed second" "discrete 1" "$(VIRT=kvm detect GPU_MODE GPU_BOOT)"
printf '8086:0416,nonsense' > "${fw}/raw"
check "malformed firmware item falls back to the kernel word" "discrete 1" "$(VIRT=kvm detect GPU_MODE GPU_TEST)"

if [[ "${failed}" != 0 ]]; then
    echo "test-detect: FAILED"
    exit 1
fi
echo "test-detect: all checks passed"
