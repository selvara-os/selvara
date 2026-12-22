#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3, Block 2 hardware items in one VM session on a copy of an
# installed system (Tier 3 where it touches drivers):
#   1. installs the built packages of DEBDIR (selvara-base, -desktop,
#      -settings, ...) and lets apt bring their new dependencies (CUPS,
#      ipp-usb, sane-airscan, Avahi), then records the state of every
#      printing and discovery service (item 22, ADR-0796);
#   2. runs the privacy idle test on it (reboot, capture, idle, listening
#      sockets): it must stay green with the printing packages installed;
#   3. measures wakeups per second with the desktop idle (item 9);
#   4. writes a hardware report as the user, with the collector that
#      Settings > About runs (item 24), and checks it is in the home folder;
#   5. runs `driver-key check` and the Kepler first-login explanation with
#      the test-gpu override 8086:0416,10de:11b7 (Dell M6800 in hybrid
#      mode), photographing the notification (item 13).
# Usage (in a VM slot):
#   HW_BASE=/path/to/vm HW_DEBS=/path/to/debs HW_OUT=/path/to/results \
#     VM_SIZE=small build/scripts/vm-slot.sh tests/vm/test-hw-n3b.sh
# HW_BASE holds disk.qcow2 and efivars.fd of an installed system; it is
# copied (reflink) into HW_OUT/vm and never written. The copy is deleted at
# the end unless HW_KEEP=1. HW_IDLE is the idle time of the privacy test
# (default 300 s).
set -euo pipefail
# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

BASE="${HW_BASE:?HW_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${HW_DEBS:?HW_DEBS: folder with the built packages}"
OUT="${HW_OUT:?HW_OUT: folder for results}"
mkdir -p "${OUT}/vm"
for f in disk.qcow2 efivars.fd; do
    cp --reflink=always "${BASE}/${f}" "${OUT}/vm/${f}"
done
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${OUT}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
results="${OUT}/results.txt"
: > "${results}"

vm() { timeout "${VM_TIMEOUT:-600}" "${DEVVM}" ssh "$@"; }
# Expanded in the guest.
# shellcheck disable=SC2016
user_env='XDG_RUNTIME_DIR=/run/user/$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus WAYLAND_DISPLAY=wayland-0'
record() { printf '%-6s %s\n' "$1" "$2" | tee -a "${results}"; }
check() {
    local name="$1"
    shift
    if "$@" >> "${OUT}/checks.log" 2>&1; then record ok "${name}"; else record FAIL "${name}"; fi
}
stop_vm() {
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi "state: *running" || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1 || true
}
cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1 || true
    [[ "${HW_KEEP:-0}" == 1 ]] || rm -f "${OUT}/vm/disk.qcow2" "${OUT}/vm/efivars.fd"
}
trap cleanup EXIT
wait_ssh() {
    for _ in $(seq 120); do timeout 60 "${DEVVM}" ssh true >/dev/null 2>&1 && return 0; sleep 5; done
    die "no SSH to the VM"
}
wait_session() {
    for _ in $(seq 120); do
        vm "${user_env} systemctl --user is-active --quiet ${OWN}-shell.service" 2>/dev/null && return 0
        sleep 5
    done
    die "the ${OWN} session did not start"
}

log "starting the copy"
"${DEVVM}" start >/dev/null 2>&1 || die "the VM did not start"
wait_ssh
wait_session

# 1. packages and the state of printing and discovery.
vm "dpkg-query -W -f='\${Package} \${Version} \${Status}\n' avahi-daemon cups ipp-usb sane-airscan cups-browsed 2>&1 || true" > "${OUT}/printing-before.txt"
debs=()
for deb in "${DEBS}"/*.deb; do debs+=("${deb}"); done
"${DEVVM}" install "${debs[@]}" > "${OUT}/install.log" 2>&1 || record FAIL "install of the built packages, see install.log"
vm "dpkg-query -W -f='\${Package} \${Version} \${Status}\n' avahi-daemon cups ipp-usb sane-airscan cups-browsed 2>&1 || true" > "${OUT}/printing-after.txt"
check printing-packages-installed vm "for p in cups ipp-usb sane-airscan avahi-daemon; do dpkg-query -W -f='\${Status}' \$p | grep -q 'ok installed'; done"
check cups-browsed-absent vm "! dpkg-query -W -f='\${Status}' cups-browsed 2>/dev/null | grep -q 'ok installed'"
check avahi-disabled vm "! systemctl is-enabled --quiet avahi-daemon.service && ! systemctl is-enabled --quiet avahi-daemon.socket"
check discovery-marker vm "test -e /var/lib/${OWN}/printer-discovery-default"

# 2. privacy idle test (reboots the VM).
log "privacy idle test"
if PRIVACY_OUT="${OUT}/privacy" "${REPO_ROOT}/tests/privacy/privacy.sh" "${HW_IDLE:-300}" > "${OUT}/privacy.log" 2>&1; then
    record ok "privacy idle test with printing installed (privacy/report-idle.txt, report-ports.txt)"
else
    record FAIL "privacy idle test, see privacy.log"
fi
vm "systemctl is-active avahi-daemon.service avahi-daemon.socket cups.service cups.socket ipp-usb.service 2>&1 || true" > "${OUT}/services-after-boot.txt"
check avahi-not-running-after-boot vm "! systemctl is-active --quiet avahi-daemon.service"

# 3. wakeups with the desktop idle.
log "wakeups"
vm "cat > /tmp/wakeups.sh" < "${REPO_ROOT}/tests/perf/wakeups.sh"
vm "sleep 60; bash /tmp/wakeups.sh 60" > "${OUT}/wakeups.txt" 2>&1 || true
record info "wakeups: $(grep TOTAL "${OUT}/wakeups.txt" || echo 'no result')"

# 4. hardware report as the user.
log "hardware report"
if vm "rm -f ~/hardware-report-*.tar.gz; ${user_env} /usr/libexec/${OWN}/hardware-report --output \$HOME" > "${OUT}/hardware-report.log" 2>&1; then
    record ok "hardware report written: $(tail -n 1 "${OUT}/hardware-report.log")"
else
    record FAIL "hardware report, see hardware-report.log"
fi
check hardware-report-content vm "tar -tzf ~/hardware-report-*.tar.gz | grep -q hardware-report/hardware.txt"

# 5. driver key check, and the Kepler explanation for a Dell M6800 in
# hybrid mode (HD 4600 starts the computer, Quadro K4100M beside it):
# gpu-detect reads a fake PCI tree (GPU_DETECT_TEST_ROOT, as
# tests/drivers/test-detect.sh) and driver-offer runs on its answer.
log "driver key and Kepler explanation"
check driver-key-check-runs vm "/usr/libexec/${OWN}/driver-key check; test \$? -le 1"
vm "bash -s" > "${OUT}/gpu-detect-kepler.txt" 2>&1 <<EOS || true
set -e
root=/tmp/gd
rm -rf "\${root}"
mkdir -p "\${root}/proc"
: > "\${root}/proc/cmdline"
card() {
    d="\${root}/sys/bus/pci/devices/\$1"
    mkdir -p "\${d}"
    printf '%s\n' "\$2" > "\${d}/class"; printf '%s\n' "\$3" > "\${d}/vendor"
    printf '%s\n' "\$4" > "\${d}/device"; printf '%s\n' "\$5" > "\${d}/boot_vga"
}
card 0000:00:02.0 0x030000 0x8086 0x0416 1
card 0000:01:00.0 0x030200 0x10de 0x11b7 0
GPU_DETECT_TEST_ROOT="\${root}" /usr/libexec/${OWN}/gpu-detect
# driver-offer, unchanged except that it asks gpu-detect about the fake tree
# and that the VM's missing NVIDIA module does not matter.
sed -e 's#^eval "\$(/usr/libexec/${OWN}/gpu-detect)"#eval "\$(GPU_DETECT_TEST_ROOT=/tmp/gd /usr/libexec/${OWN}/gpu-detect)"#' \
    /usr/libexec/${OWN}/driver-offer > /tmp/driver-offer-kepler
chmod +x /tmp/driver-offer-kepler
grep -c 'GPU_DETECT_TEST_ROOT=/tmp/gd' /tmp/driver-offer-kepler
EOS
check kepler-detected-hybrid grep -q "GPU_CHOICE='nvidia-470'" "${OUT}/gpu-detect-kepler.txt"
check kepler-mode-hybrid grep -q "GPU_MODE='hybrid'" "${OUT}/gpu-detect-kepler.txt"
vm "${user_env} kwriteconfig6 --file ${OWN}rc --group Drivers --key Offered --delete" >/dev/null 2>&1 || true
vm "${user_env} LANG=en_US.UTF-8 timeout 25 /tmp/driver-offer-kepler" > "${OUT}/driver-offer.log" 2>&1 &
offer=$!
sleep 6
"${DEVVM}" screenshot "${OUT}/kepler-notification-en.png" >/dev/null 2>&1 || true
wait "${offer}" || true
check kepler-offered-once vm "${user_env} test \"\$(kreadconfig6 --file ${OWN}rc --group Drivers --key Offered)\" = true"
check kepler-nothing-installed vm "! dpkg-query -W -f='\${Status}' nvidia-tesla-470-kernel-dkms 2>/dev/null | grep -q 'ok installed'"
vm "${user_env} kwriteconfig6 --file ${OWN}rc --group Drivers --key Offered --delete" >/dev/null 2>&1 || true
vm "${user_env} LANG=it_IT.UTF-8 timeout 25 /tmp/driver-offer-kepler" >> "${OUT}/driver-offer.log" 2>&1 &
offer=$!
sleep 6
"${DEVVM}" screenshot "${OUT}/kepler-notification-it.png" >/dev/null 2>&1 || true
wait "${offer}" || true

stop_vm
log "results: ${results}"
! grep -q '^FAIL' "${results}"
