#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The swap file of systems installed before ADR-0418 (ADR-0430), on a copy
# of such a system: every case boots a qcow2 overlay of the preserved disk
# (UEFI with Secure Boot, 4 GB), so the disk itself is never written.
#
#   upgrade   our selvara-base (and the other packages given in
#             SWAPTEST_DEBS) installed with apt, then a restart:
#             /swap/swapfile active at priority 10, fstab valid, @swap its
#             own subvolume outside the snapshots of @, the session running,
#             make smoke's memory check, user files unchanged
#   rollback  a snapshot of @ taken before the upgrade, the upgrade, then
#             @ put back from the snapshot as the update rollback does: the
#             old system starts with zram only and @swap left on the disk;
#             upgraded again, the service reuses @swap and its file
#   nospace   too little free space: nothing changes, no stamp, and once
#             space is freed the next start makes the swap file
#   diskswap  a disk swap already in fstab: nothing changes
#   undo      the last step (swapon) fails: every earlier step (the @swap
#             subvolume, the /swap line, the mount, the file) is undone
#   ext4      the installer's path (make-swapfile TARGET) on an ext4 file
#             system with a system tree on it
#   broken    every check of this script fails once on a broken case
#
# Usage: flock out/.vm.lock tests/vm/test-upgrade-swapfile.sh CASE...
#   SWAPTEST_DISK   the preserved disk (its efivars.fd next to it)
#   SWAPTEST_DEBS   the .deb files to install (default: out/packages/distro-base)
#   SWAPTEST_KEEP=1 keeps the overlay of a passed case
# Logs go to out/test/swapfile-upgrade/<case>/.
# The cases and the checks are called by name (case_<name>).
# shellcheck disable=SC2317
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DISK="${SWAPTEST_DISK:?the preserved disk of an older installation}"
VARS_SOURCE="$(dirname "${DISK}")/efivars.fd"
STATE="${DEV_STATE_DIR}/iso-test"
SSH_KEY="${STATE}/id_ed25519"
USER_NAME="${ISOTEST_USER:-tester}"
PORT="${SWAPTEST_SSH_PORT:-2233}"
CODE="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
ROOT_DIR="${OUT_DIR}/test/swapfile-upgrade"
SHELL_APP="${DISTRO_ID}-shell"
[[ -r "${DISK}" && -r "${VARS_SOURCE}" ]] || die "no disk or efivars.fd at ${DISK}"
[[ -r "${SSH_KEY}" ]] || die "no SSH key in ${STATE}"
if [[ ! -r "${CODE}" ]]; then
    "${REPO_ROOT}/tests/vm/ovmf.sh"
fi

if [[ -n "${SWAPTEST_DEBS:-}" ]]; then
    read -r -a DEBS <<<"${SWAPTEST_DEBS}"
else
    DEBS=("${OUT_DIR}/packages/distro-base/${DISTRO_ID}-base_"*_all.deb)
fi
for deb in "${DEBS[@]}"; do
    [[ -r "${deb}" ]] || die "no package ${deb}"
done

WORK=""
PIDFILE=""

vm() {
    timeout 300 ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="${WORK}/known_hosts" -o LogLevel=ERROR -o ConnectTimeout=5 \
        -p "${PORT}" "${USER_NAME}@127.0.0.1" "$@"
}

# Runs a command in the user's graphical session environment (perf.sh).
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"
}

running() {
    [[ -n "${PIDFILE}" && -s "${PIDFILE}" ]] && kill -0 "$(cat "${PIDFILE}")" 2>/dev/null
}

boot() {
    local waited=0
    running && die "a VM of this test is already running"
    ss -ltn | grep -q "127.0.0.1:${PORT} " && die "port ${PORT} is in use"
    rm -f "${PIDFILE}"
    # QEMU option values are comma-separated on purpose.
    # shellcheck disable=SC2054
    qemu-system-x86_64 -name "${DISTRO_ID}-swaptest" \
        -machine q35,accel=kvm,smm=on -cpu host -smp 2 -m 4096 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=${CODE}" \
        -drive "if=pflash,format=raw,unit=1,file=${WORK}/efivars.fd" \
        -drive "if=none,id=disk0,format=qcow2,discard=unmap,file=${WORK}/disk.qcow2" \
        -device virtio-blk-pci,drive=disk0,bootindex=1 \
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
        -device virtio-net-pci,netdev=net0 -device virtio-rng-pci \
        -device VGA,edid=on,xres=1280,yres=800 -display none \
        -serial "file:${WORK}/serial-$(date +%H%M%S).log" \
        -daemonize -pidfile "${PIDFILE}"
    until vm true 2>/dev/null; do
        running || die "the VM stopped while starting"
        sleep 5
        waited=$((waited + 5))
        (( waited < 600 )) || die "no SSH after 600 s"
    done
    # SSH answers before the boot has finished: wait for the start-up jobs
    # (the swap file service among them).
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null || true
}

shutdown_vm() {
    local waited=0
    running || return 0
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    while running; do
        sleep 2
        waited=$((waited + 2))
        if (( waited > 120 )); then
            kill "$(cat "${PIDFILE}")" 2>/dev/null || true
            sleep 2
        fi
    done
}

restart_vm() {
    shutdown_vm
    boot
}

cleanup() {
    if running; then
        kill "$(cat "${PIDFILE}")" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

# The state a refusal must leave unchanged.
system_state() {
    vm "sudo sh -c 'sha256sum /etc/fstab; btrfs subvolume list / | awk \"{print \\\$NF}\" | sort; ls -d /swap 2>&1; awk \"NR > 1 {print \\\$1}\" /proc/swaps'"
}

# The user's files (outside the hidden directories the session itself
# writes), with their checksums.
user_files() {
    vm "sudo find /home -path '*/.*' -prune -o -type f -print0 | sudo xargs -0r sha256sum | sort -k2"
}

install_debs() {
    local deb remote=()
    vm "rm -rf /tmp/swaptest-debs && mkdir /tmp/swaptest-debs"
    for deb in "${DEBS[@]}"; do
        remote+=("/tmp/swaptest-debs/${deb##*/}")
        vm "cat > ${remote[-1]}" < "${deb}"
    done
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends --reinstall --allow-downgrades ${remote[*]}" \
        > "${WORK}/apt.log" 2>&1 || { cat "${WORK}/apt.log"; return 1; }
    # The service is enabled, and dpkg did not start it.
    vm "systemctl is-enabled ${DISTRO_ID}-swapfile.service && ! test -e /var/lib/${DISTRO_ID}/swapfile-done && ! test -e /swap/swapfile"
}

# The swap file after an upgrade: active at priority 10 below zram, in
# fstab once, fstab valid, @swap a subvolume of its own at the top level
# and not inside the snapshots of @.
check_swapfile() {
    vm "set -ex
        awk 'NR > 1 && \$1 == \"/swap/swapfile\" && \$5 == 10 {found = 1} END {exit !found}' /proc/swaps
        awk 'NR > 1 && \$1 == \"/dev/zram0\" && \$5 == 100 {found = 1} END {exit !found}' /proc/swaps
        test \"\$(grep -c '^/swap/swapfile none swap defaults,pri=10 0 0\$' /etc/fstab)\" = 1
        test \"\$(awk '\$2 == \"/swap\"' /etc/fstab | wc -l)\" = 1
        sudo findmnt --verify 2>&1 | grep -Eq '^(Success, no errors|0 parse errors, 0 errors,)'
        test \"\$(findmnt -nvo FSROOT --mountpoint /swap)\" = /@swap
        sudo btrfs subvolume show /swap | grep -q 'Name:.*@swap'
        sudo btrfs subvolume list / | awk '{print \$NF}' | grep -qx '@swap'
        test \"\$(sudo stat -c %a /swap/swapfile)\" = 600
        sudo lsattr /swap/swapfile | cut -d' ' -f1 | grep -q C
        grep -qx 'Result=made' /var/lib/${DISTRO_ID}/swapfile-done
        systemctl is-active --quiet ${DISTRO_ID}-swapfile.service || systemctl show -P Result ${DISTRO_ID}-swapfile.service | grep -qx success" || return 1
    # A snapshot of @ taken now holds no swap file.
    vm "set -ex
        sudo btrfs subvolume snapshot -r / /.snapshots/swaptest-probe >/dev/null
        ! sudo test -e /.snapshots/swaptest-probe/swap/swapfile
        sudo btrfs subvolume delete /.snapshots/swaptest-probe >/dev/null" || return 1
}

# The desktop session started (automatic login) with the shell and KWin,
# and make smoke's memory check passes on it.
check_session() {
    local waited=0
    until session "systemctl --user is-active --quiet ${SHELL_APP}.service plasma-kwin_wayland.service" 2>/dev/null; do
        sleep 5
        waited=$((waited + 5))
        (( waited < 240 )) || { echo "the session did not start"; return 1; }
    done
    vm "loginctl show-session \$(loginctl list-sessions --no-legend | awk '\$3 == \"${USER_NAME}\" {print \$1; exit}') -p Type -p State" || return 1
    # shellcheck source=../smoke/perf.sh
    . "${REPO_ROOT}/tests/smoke/perf.sh"
    check_memory_setup
}

# Automatic login into the desktop session, for the session check: the
# preserved system asks for the password at the login screen.
enable_autologin() {
    local desktop
    desktop="$(vm "ls /usr/share/wayland-sessions/ | grep -x '${DISTRO_ID}.desktop' || ls /usr/share/wayland-sessions/ | head -n 1")"
    vm "printf '[Autologin]\nUser=${USER_NAME}\nSession=${desktop}\n' | sudo tee /etc/sddm.conf.d/zz-swaptest-autologin.conf >/dev/null"
}

journal() {
    vm "sudo journalctl -b -o cat -u ${DISTRO_ID}-swapfile.service --no-pager" | tee -a "${WORK}/journal.txt"
}

case_upgrade() {
    local before
    enable_autologin
    vm "mkdir -p ~/Documents && printf 'kept\n' > ~/Documents/swaptest-note.txt"
    before="$(user_files)"
    vm "cat /etc/fstab /proc/swaps; sudo btrfs subvolume list /" > "${WORK}/before.txt"
    install_debs
    restart_vm
    journal
    check_swapfile
    vm "cat /etc/fstab /proc/swaps; sudo btrfs subvolume list /" > "${WORK}/after.txt"
    check_session
    [[ "$(user_files)" == "${before}" ]] || { echo "user files changed"; return 1; }
    # A second start changes nothing.
    restart_vm
    vm "systemctl show -P ConditionResult ${DISTRO_ID}-swapfile.service" | tee -a "${WORK}/journal.txt" | grep -qx no
    check_swapfile
}

# The rollback of offline-update (ADR-0380): the running @ renamed, a
# writable copy of the snapshot takes its name.
rollback_to() {
    local name="$1"
    vm "sudo bash -s" <<EOF
set -euo pipefail
device="\$(findmnt -nvo SOURCE /)"
top="\$(mktemp -d)"
mount -o subvolid=5 "\${device}" "\${top}"
mv "\${top}/@" "\${top}/@-replaced-swaptest"
btrfs subvolume snapshot "\${top}/@snapshots/${name}" "\${top}/@" >/dev/null
printf '%s\n' /@-replaced-swaptest > "\${top}/@/var/lib/${DISTRO_ID}/rollback-cleanup"
sync -f "\${top}/@"
umount "\${top}"
EOF
}

case_rollback() {
    vm "sudo install -d /var/lib/${DISTRO_ID} && sudo btrfs subvolume snapshot -r / /.snapshots/update-swaptest >/dev/null"
    install_debs
    restart_vm
    journal
    check_swapfile
    rollback_to update-swaptest
    restart_vm
    # The older system: zram only, fstab without /swap, @swap still there.
    vm "set -e
        ! grep -q swap /etc/fstab
        awk 'NR > 1' /proc/swaps | grep -v zram | (! grep -q .)
        sudo btrfs subvolume list / | awk '{print \$NF}' | grep -qx '@swap'
        ! systemctl cat ${DISTRO_ID}-swapfile.service >/dev/null 2>&1 || ! test -e /var/lib/${DISTRO_ID}/swapfile-done
        systemctl is-system-running --wait | grep -Eq 'running|degraded'"
    vm "systemctl --failed --no-legend" | tee "${WORK}/failed-after-rollback.txt"
    install_debs
    restart_vm
    journal
    grep -q "reusing the @swap subvolume" "${WORK}/journal.txt"
    grep -q "reusing /swap/swapfile" "${WORK}/journal.txt"
    check_swapfile
    test "$(vm "sudo btrfs subvolume list / | awk '{print \$NF}' | grep -c '@swap'")" = 1
}

case_nospace() {
    local before free fill
    free="$(vm "df --output=avail -B1 / | tail -n 1")"
    # Leave 15 GiB, under the 20 GiB ten times the smallest swap file needs.
    fill=$(( free - 15 * 1024 * 1024 * 1024 ))
    vm "sudo fallocate -l ${fill} /var/tmp/swaptest-fill"
    before="$(system_state)"
    install_debs
    restart_vm
    journal
    grep -q "at least 20 GiB are needed" "${WORK}/journal.txt"
    [[ "$(system_state)" == "${before}" ]] || { echo "the system changed"; return 1; }
    vm "! test -e /var/lib/${DISTRO_ID}/swapfile-done"
    # With the space back, the next start makes it.
    vm "sudo rm /var/tmp/swaptest-fill"
    restart_vm
    journal
    check_swapfile
}

case_diskswap() {
    local before
    # A swap partition of another system the user added to fstab.
    vm "printf '%s\n' 'PARTLABEL=swaptest-other none swap defaults,nofail,x-systemd.device-timeout=1s 0 0' | sudo tee -a /etc/fstab >/dev/null"
    before="$(system_state)"
    install_debs
    restart_vm
    journal
    grep -q "already has a swap on disk" "${WORK}/journal.txt"
    [[ "$(system_state)" == "${before}" ]] || { echo "the system changed"; return 1; }
    vm "grep -qx 'Result=refused-existing-swap' /var/lib/${DISTRO_ID}/swapfile-done"
}

case_undo() {
    local before
    install_debs
    # The unit would run at the next start; this run is by hand, with a
    # swapon that fails, before any restart.
    vm "sudo systemctl disable --quiet ${DISTRO_ID}-swapfile.service"
    before="$(system_state)"
    vm "mkdir -p /tmp/swaptest-fake && printf '#!/bin/sh\necho swaptest: swapon refused >&2\nexit 1\n' > /tmp/swaptest-fake/swapon && chmod +x /tmp/swaptest-fake/swapon"
    if vm "sudo env PATH=/tmp/swaptest-fake:/usr/sbin:/usr/bin:/sbin:/bin /usr/lib/${DISTRO_ID}/make-swapfile /" 2>&1 | tee -a "${WORK}/journal.txt"; then
        echo "make-swapfile succeeded with a failing swapon"
        return 1
    fi
    grep -q "undoing the changes of this run" "${WORK}/journal.txt"
    [[ "$(system_state)" == "${before}" ]] || { echo "the system changed"; return 1; }
    vm "set -e
        ! test -e /var/lib/${DISTRO_ID}/swapfile-done
        ! findmnt /swap >/dev/null
        ! ls /etc/fstab.${DISTRO_ID}-swapfile.* 2>/dev/null"
    # The next start succeeds.
    vm "sudo systemctl enable --quiet ${DISTRO_ID}-swapfile.service"
    restart_vm
    journal
    check_swapfile
}

case_ext4() {
    install_debs
    vm "sudo bash -s" <<'EOF'
set -euo pipefail
truncate -s 24G /var/tmp/swaptest-ext4.img
mkfs.ext4 -q /var/tmp/swaptest-ext4.img
mkdir -p /mnt/swaptest
mount -o loop /var/tmp/swaptest-ext4.img /mnt/swaptest
mkdir -p /mnt/swaptest/etc
printf '%s\n' 'UUID=0000 / ext4 defaults 0 1' > /mnt/swaptest/etc/fstab
EOF
    vm "sudo /usr/lib/${DISTRO_ID}/make-swapfile /mnt/swaptest" | tee -a "${WORK}/journal.txt"
    vm "set -e
        test -f /mnt/swaptest/swap/swapfile
        test \"\$(sudo stat -c %a /mnt/swaptest/swap/swapfile)\" = 600
        sudo blkid -p -o value -s TYPE /mnt/swaptest/swap/swapfile | grep -qx swap
        test \"\$(tail -n 1 /mnt/swaptest/etc/fstab)\" = '/swap/swapfile none swap defaults,pri=10 0 0'
        sudo umount /mnt/swaptest && sudo rm /var/tmp/swaptest-ext4.img"
}

# Each check above fails once on a case made to fail it.
case_broken() {
    local before
    # Before the upgrade the preserved system has no swap file.
    if check_swapfile 2>/dev/null; then echo "check_swapfile passed without a swap file"; return 1; fi
    echo "check_swapfile fails without a swap file: ok"
    if check_memory_setup_on_old; then echo "the memory check passed on the old system"; return 1; fi
    echo "make smoke's memory check fails on the old system: ok"
    before="$(system_state)"
    vm "printf '# swaptest\n' | sudo tee -a /etc/fstab >/dev/null"
    if [[ "$(system_state)" == "${before}" ]]; then echo "system_state missed an fstab change"; return 1; fi
    echo "system_state sees an fstab change: ok"
    before="$(user_files)"
    vm "mkdir -p ~/Documents && printf 'x\n' >> ~/Documents/swaptest-note.txt"
    if [[ "$(user_files)" == "${before}" ]]; then echo "user_files missed a change"; return 1; fi
    echo "user_files sees a changed file: ok"
    # fstab_append refuses a broken fstab: make-swapfile's verification
    # on a copy with a line that does not parse.
    vm "printf 'UUID=0000 /swaptest btrfs\n' > /tmp/bad-fstab; ! sudo findmnt --verify --tab-file /tmp/bad-fstab >/dev/null 2>&1"
    echo "findmnt --verify fails on a broken fstab: ok"
}

check_memory_setup_on_old() {
    # shellcheck source=../smoke/perf.sh
    . "${REPO_ROOT}/tests/smoke/perf.sh"
    check_memory_setup
}

run_case() {
    local name="$1" status=0
    WORK="${ROOT_DIR}/${name}"
    PIDFILE="${WORK}/qemu.pid"
    rm -rf "${WORK}"
    install -d "${WORK}"
    qemu-img create -q -f qcow2 -b "${DISK}" -F qcow2 "${WORK}/disk.qcow2"
    cp "${VARS_SOURCE}" "${WORK}/efivars.fd"
    log "${name}: starting"
    boot
    if [[ "${name}" == broken ]]; then
        enable_autologin
        restart_vm
    fi
    # In a subshell of its own with errexit, so every failing check fails
    # the case (errexit is off inside a function called with ||).
    set +e
    (set -e; "case_${name}") > "${WORK}/case.log" 2>&1
    status=$?
    set -e
    cat "${WORK}/case.log"
    shutdown_vm
    if (( status == 0 )); then
        printf 'ok   %s\n' "${name}" | tee -a "${ROOT_DIR}/report.txt"
        [[ "${SWAPTEST_KEEP:-}" == 1 ]] || rm -f "${WORK}/disk.qcow2" "${WORK}/efivars.fd"
    else
        printf 'FAIL %s (see %s)\n' "${name}" "${WORK}" | tee -a "${ROOT_DIR}/report.txt"
    fi
    return "${status}"
}

(( $# > 0 )) || die "usage: $0 upgrade|rollback|nospace|diskswap|undo|ext4|broken..."
install -d "${ROOT_DIR}"
result=0
for name in "$@"; do
    declare -F "case_${name}" >/dev/null || die "no case ${name}"
    # Never call run_case on the left of || or in a condition: bash then
    # ignores errexit everywhere inside it, even in the case's own set -e
    # subshell, and a failing check no longer fails the case.
    set +e
    run_case "${name}"
    status=$?
    set -e
    (( status == 0 )) || result=1
done
exit "${result}"
