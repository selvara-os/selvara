#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Rings (ADR-0464 to ADR-0467) on a copy of an installed system: every case
# boots a qcow2 overlay of the preserved disk (UEFI with Secure Boot, 4 GB),
# so the disk itself is never written.
#
#   explore    the layout rings rely on, printed (no checks but the layout)
#   manual     a manual ring; a system file changed, one added and a
#              package (with a launcher entry) installed; going back at the
#              restart: the system is as in the ring, every file under /home
#              byte for byte the same, the way-back ring holds the changes,
#              the replaced system is gone, the ring's changes name the app
#   boot       the boot menu lists the ring and starts it (grub-reboot): the
#              root is the memory layer over the ring, /home unchanged,
#              nothing written is kept; from there, going back to it for good
#   retention  over the limit and under the free space: attention, nothing
#              deleted; the ring before the last update cannot be deleted
#              and survives every command; apt's rings are coalesced
#   broken     every check of this script fails once on a case made to fail it
#
# Usage: flock out/.vm.lock tests/vm/test-rings.sh CASE...
#   RINGTEST_DISK   the preserved disk (its efivars.fd next to it)
#   RINGTEST_DEBS   the .deb files to install (default: out/packages of
#                   distro-base and distro-rings)
#   RINGTEST_KEEP=1 keeps the overlay of a passed case
#   RINGTEST_PREINSTALLED=1  the disk already holds the package set: the
#                   .deb files are only copied (the reinstall of
#                   retention) and the system is checked, not installed to
#   RINGTEST_EXPECT_VERSION  the version base and shell must have then
# Logs go to out/test/rings/<case>/.
# shellcheck disable=SC2317,SC2329
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DISK="${RINGTEST_DISK:?the preserved disk of an installed system}"
VARS_SOURCE="$(dirname "${DISK}")/efivars.fd"
STATE="${DEV_STATE_DIR}/iso-test"
SSH_KEY="${STATE}/id_ed25519"
USER_NAME="${ISOTEST_USER:-tester}"
# Under build/scripts/vm-slot.sh the slot's own SSH port (uefi instance), so
# the VM never takes a port of another slot.
PORT="${RINGTEST_SSH_PORT:-$((2223 + 10 * (${DEVVM_SLOT:-2} - 1)))}"
CODE="${RINGTEST_OVMF:-${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd}"
ROOT_DIR="${OUT_DIR}/test/rings"
HELPER="/usr/libexec/${DISTRO_ID}/rings"
[[ -r "${DISK}" && -r "${VARS_SOURCE}" ]] || die "no disk or efivars.fd at ${DISK}"
[[ -r "${SSH_KEY}" ]] || die "no SSH key in ${STATE}"
[[ -r "${CODE}" ]] || die "no firmware at ${CODE}: set RINGTEST_OVMF"

if [[ -n "${RINGTEST_DEBS:-}" ]]; then
    read -r -a DEBS <<<"${RINGTEST_DEBS}"
else
    DEBS=("${OUT_DIR}/packages/distro-base/${DISTRO_ID}-base_"*_all.deb
          "${OUT_DIR}/packages/distro-base/${DISTRO_ID}-apt-source_"*_all.deb
          "${OUT_DIR}/packages/distro-rings/${DISTRO_ID}-rings_"*_amd64.deb)
fi
for deb in "${DEBS[@]}"; do
    [[ -r "${deb}" ]] || die "no package ${deb}"
done

WORK=""
PIDFILE=""

vm() {
    timeout 600 ssh -i "${SSH_KEY}" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile="${WORK}/known_hosts" -o LogLevel=ERROR -o ConnectTimeout=5 \
        -p "${PORT}" "${USER_NAME}@127.0.0.1" "$@"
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
    qemu-system-x86_64 -name "${DISTRO_ID}-ringtest" \
        -machine q35,accel=kvm,smm=on -cpu host -smp 2 -m "${DEVVM_SLOT_MEMORY_MB:-4096}" \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=${CODE}" \
        -drive "if=pflash,format=raw,unit=1,file=${WORK}/efivars.fd" \
        -drive "if=none,id=disk0,format=qcow2,discard=unmap,file=${WORK}/disk.qcow2" \
        -device virtio-blk-pci,drive=disk0,bootindex=1 \
        -netdev "user,id=net0,restrict=on,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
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
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null || true
}

shutdown_vm() {
    local waited=0
    running || return 0
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    while running; do
        sleep 2
        waited=$((waited + 2))
        if (( waited > 300 )); then
            kill "$(cat "${PIDFILE}")" 2>/dev/null || true
            sleep 2
        fi
    done
}

# A restart through systemd, so the units stop as at any shutdown (the
# going back runs then).
restart_vm() {
    # The test runs without a desktop session (SDDM is masked), so boot-ok
    # never marks a start good and GRUB would treat the next start as one
    # after a failed start (ADR-0570), ignoring grub-reboot's choice: the
    # test marks it good itself.
    vm "sudo grub-editenv /boot/efi/EFI/${DISTRO_ID}/grubenv set boot_pending=0" >/dev/null 2>&1 || true
    shutdown_vm
    boot
}

cleanup() {
    if running; then
        kill "$(cat "${PIDFILE}")" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

# Every file under /home, hidden ones too: path, type, mode and content.
# Left out: the caches and state the user's own services rewrite while
# they run (~/.cache, ~/.local/state, XDG's volatile places), whatever a
# going back does. The content of dconf's database and GTK's settings.ini
# is left out too (the 23 Nov run saw both rewritten across a plain boot
# with nothing changed by the test or a Ring); their path, type and mode
# are still compared.
HOME_VOLATILE="-path '/home/*/.config/dconf/user' -o -path '/home/*/.config/gtk-3.0/settings.ini' -o -path '/home/*/.config/gtk-4.0/settings.ini'"
home_state() {
    vm "sudo find /home -xdev \\( -path '/home/*/.cache' -o -path '/home/*/.local/state' \\) -prune -o \\( -type f -o -type l -o -type d \\) -printf '%p %y %m\\n' | sort; sudo find /home -xdev \\( -path '/home/*/.cache' -o -path '/home/*/.local/state' \\) -prune -o -type f ! \\( ${HOME_VOLATILE} \\) -print0 | sudo xargs -0r sha256sum | sort -k2"
}

install_debs() {
    local deb remote=()
    vm "rm -rf /tmp/ringtest-debs && mkdir /tmp/ringtest-debs"
    for deb in "${DEBS[@]}"; do
        remote+=("/tmp/ringtest-debs/${deb##*/}")
        vm "cat > ${remote[-1]}" < "${deb}"
    done
    if [[ -n "${RINGTEST_PREINSTALLED:-}" ]]; then
        # The base already holds the whole package set with its
        # dependencies (nothing to download): only check it.
        vm "echo installed: \$(dpkg -l | grep -c ^ii); sudo apt-get check; dpkg-query -W ${DISTRO_ID}-base ${DISTRO_ID}-shell" > "${WORK}/apt.log" 2>&1 \
            || { cat "${WORK}/apt.log"; return 1; }
        cat "${WORK}/apt.log"
        if [[ -n "${RINGTEST_EXPECT_VERSION:-}" ]]; then
            [[ "$(grep -c "${RINGTEST_EXPECT_VERSION}" "${WORK}/apt.log")" == 2 ]] || { echo "the base is not at ${RINGTEST_EXPECT_VERSION}"; return 1; }
        fi
    else
    # No network in the test: missing dependencies of the app (QML modules)
    # are left out; the helper and the boot parts are all in the base.
    if ! vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends --reinstall --allow-downgrades ${remote[*]}" \
        > "${WORK}/apt.log" 2>&1; then
        # dpkg unpacks in the order given: a package that Breaks the old
        # version of another one (apt-source and base) is refused in the
        # first pass and goes in at the second, as apt orders it online.
        vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i --force-depends ${remote[*]}" >> "${WORK}/apt.log" 2>&1 ||
            vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i --force-depends ${remote[*]}" >> "${WORK}/apt.log" 2>&1 || { cat "${WORK}/apt.log"; return 1; }
    fi
    # No network in the test: the dependencies of the new packages that the
    # base never had (printing, scanning, video drivers) cannot be fetched
    # and would make every later apt-get refuse to run. A stub package
    # provides them (with a version, for the dependencies that name one), so that apt
    # works as it does online.
    vm "set -e
        missing=\$(apt-get check 2>&1 | grep -oP 'Depends: \\K[^ ]+' | sort -u | sed 's/\$/ (= 99:1)/' | paste -sd, || true)
        if [ -n \"\${missing}\" ]; then
            rm -rf /tmp/ringtest-deps && mkdir -p /tmp/ringtest-deps/DEBIAN
            printf 'Package: ringtest-deps\\nVersion: 1\\nArchitecture: all\\nMaintainer: test <test@localhost>\\nProvides: %s\\nDescription: stands in for packages the test cannot download\\n' \"\${missing}\" > /tmp/ringtest-deps/DEBIAN/control
            dpkg-deb -b --root-owner-group /tmp/ringtest-deps /tmp/ringtest-deps.deb >/dev/null
            sudo dpkg -i /tmp/ringtest-deps.deb >/dev/null
        fi
        sudo apt-get check >/dev/null"
    fi
    vm "test -x ${HELPER} && systemctl is-enabled ${DISTRO_ID}-rings-restore.service ${DISTRO_ID}-rings-index.service"
    # No desktop session (the preserved system logs in by itself): only the
    # test touches /home, so every file there can be compared byte for byte.
    vm "sudo systemctl disable --quiet sddm.service; sudo systemctl mask --quiet sddm.service; sudo systemctl stop --quiet sddm.service; for s in \$(loginctl list-sessions --no-legend | awk '{print \$1}'); do t=\$(loginctl show-session \$s -p Type --value); [ \"\$t\" = tty ] || sudo loginctl terminate-session \$s; done" || true
    vm "sudo ${HELPER} index"
}

# A package with a launcher entry, made in the guest, to install offline.
make_probe() {
    vm "set -e
        rm -rf /tmp/ringtest-probe && mkdir -p /tmp/ringtest-probe/DEBIAN /tmp/ringtest-probe/usr/share/applications /tmp/ringtest-probe/usr/share/ringtest-probe
        printf 'Package: ringtest-probe\nVersion: 1\nArchitecture: all\nMaintainer: test <test@localhost>\nDescription: probe for the rings test\n' > /tmp/ringtest-probe/DEBIAN/control
        printf '[Desktop Entry]\nType=Application\nName=Ring Probe\nName[it]=Sonda degli anelli\nExec=true\n' > /tmp/ringtest-probe/usr/share/applications/ringtest-probe.desktop
        echo probe > /tmp/ringtest-probe/usr/share/ringtest-probe/probe
        dpkg-deb -b --root-owner-group /tmp/ringtest-probe /tmp/ringtest-probe.deb >/dev/null"
}

# The system files the cases change, as a state to compare.
system_state() {
    vm "sha256sum /etc/issue; ls /etc/ringtest-added 2>&1 || true; dpkg-query -W -f='\${Status}\n' ringtest-probe 2>&1 || true; ls /usr/share/ringtest-probe 2>&1 || true"
}

ring_status() {
    vm "cat /run/${DISTRO_ID}/rings/status"
}

ring_names() {
    vm "cut -f1 /run/${DISTRO_ID}/rings/list"
}

# --- checks (each is shown failing in case_broken) ---

check_home_same() {
    local now
    now="$(home_state)"
    [[ "${now}" == "$1" ]] || { echo "files under /home changed:"; diff <(echo "$1") <(echo "${now}") | head -n 20 || true; return 1; }
}

check_system_is() {
    [[ "$(system_state)" == "$1" ]] || { echo "the system is not as expected"; diff <(echo "$1") <(system_state) || true; return 1; }
}

check_way_back() {
    local from="$1"
    vm "set -e
        way=\$(awk -F'\t' '\$3 == \"way-back\" && \$6 == \"${from}\" {print \$1}' /run/${DISTRO_ID}/rings/list | tail -n 1)
        test -n \"\${way}\"
        sudo test -e /.snapshots/\${way}/etc/ringtest-added
        sudo test -e /.snapshots/\${way}/usr/share/ringtest-probe/probe" || { echo "no way back from ${from} with the changes"; return 1; }
}

check_no_replaced() {
    vm "sudo btrfs subvolume list / | awk '{print \$NF}' | grep -q -- '-replaced-'" && { echo "the replaced system is still there"; return 1; }
    return 0
}

check_changes_name_app() {
    vm "grep -P '^app-added\tringtest-probe.desktop\t\tRing Probe$' /run/${DISTRO_ID}/rings/changes/$1 && grep -P '^added\tringtest-probe\t1$' /run/${DISTRO_ID}/rings/changes/$1 && grep -qP '^setting-(added|changed)\t/etc/ringtest-added$' /run/${DISTRO_ID}/rings/changes/$1" \
        >/dev/null || { echo "the changes of $1 do not name the app"; return 1; }
}

check_boot_entry() {
    vm "set -e
        sudo grep -q 'source .*/${DISTRO_ID}-rings.cfg' /boot/grub/grub.cfg
        sudo grep -q -- \"--id '${DISTRO_ID}-ring-$1'\" /boot/grub/${DISTRO_ID}-rings.cfg
        sudo grep -q 'rootflags=subvol=/@snapshots/$1 ${DISTRO_ID}.ring=$1' /boot/grub/${DISTRO_ID}-rings.cfg" || { echo "no boot menu entry for $1"; return 1; }
}

check_booted() {
    vm "set -e
        grep -qw '${DISTRO_ID}.ring=$1' /proc/cmdline
        test \"\$(findmnt -nvo FSTYPE --mountpoint /)\" = overlay
        grep -qx 'booted=$1' /run/${DISTRO_ID}/rings/status" || { echo "not running from the ring $1"; return 1; }
}

check_ring_present() {
    ring_names | grep -qx "$1" || { echo "the ring $1 is gone"; return 1; }
}

check_attention() {
    ring_status | grep -qx "attention=$1" || { echo "attention is not $1"; return 1; }
}

# --- cases ---

# Commands of RINGTEST_SCRIPT (a file, one step per line; "restart" restarts
# the VM) after the packages are installed, for looking around.
case_debug() {
    local line
    if [[ -z "${RINGTEST_REUSE:-}" ]]; then
        install_debs
        make_probe
    fi
    while IFS= read -r line; do
        if [[ "${line}" == restart ]]; then
            restart_vm
        else
            vm "${line}" < /dev/null 2>&1 || true
        fi
    done < "${RINGTEST_SCRIPT:?a file of steps}"
}

case_explore() {
    vm "set -x
        cat /etc/fstab
        findmnt -no SOURCE,FSROOT,OPTIONS / /.snapshots /home /swap
        sudo btrfs subvolume list /
        sudo btrfs subvolume get-default /
        stat -c '%a %U' /.snapshots
        sudo ls -la /.snapshots
        grep -n 'next_entry\|load_env\|subvol' /boot/grub/grub.cfg | head -20
        sudo cat /boot/efi/EFI/${DISTRO_ID}/grub.cfg
        ls /boot; uname -r
        dpkg -l '${DISTRO_ID}-*' | tail -n +6
        dpkg -l busybox 2>&1 | tail -1" 2>&1
}

case_manual() {
    local before_home before_system name count
    make_probe
    install_debs
    vm "mkdir -p ~/Documents ~/.config/ringtest && printf 'kept\n' > ~/Documents/ringtest-note.txt && head -c 65536 /dev/urandom > ~/Documents/ringtest.bin && printf 'x' > ~/.config/ringtest/hidden"
    before_home="$(home_state)"
    before_system="$(system_state)"
    name="$(vm "sudo ${HELPER} take manual 'before the probe'")"
    echo "ring: ${name}"
    vm "printf '# ringtest\n' | sudo tee -a /etc/issue >/dev/null; echo added | sudo tee /etc/ringtest-added >/dev/null"
    count="$(vm "sudo find /.snapshots -mindepth 1 -maxdepth 1 -type d | wc -l")"
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/ringtest-probe.deb" > "${WORK}/probe-apt.log" 2>&1
    # apt's ring is skipped: one was made a moment ago.
    test "$(vm "sudo find /.snapshots -mindepth 1 -maxdepth 1 -type d | wc -l")" = "${count}"
    vm "sudo ${HELPER} index"
    ring_names | tail -n 1 | grep -qx "${name}"
    check_changes_name_app "${name}"
    vm "${DISTRO_ID}-rings list" > "${WORK}/list.txt" 2>&1 || true
    # The user's files changed meanwhile stay as they are now.
    vm "printf 'after the ring\n' >> ~/Documents/ringtest-note.txt"
    before_home="$(home_state)"
    vm "sudo ${HELPER} schedule ${name} cli"
    ring_status | grep -qx "pending=${name}"
    restart_vm
    vm "sudo journalctl -b -1 -o cat -u ${DISTRO_ID}-rings-restore.service --no-pager" > "${WORK}/restore-journal.txt"
    vm "cat /var/lib/${DISTRO_ID}/rings-result" | tee "${WORK}/rings-result.txt"
    grep -qx "Ring=${name}" "${WORK}/rings-result.txt"
    check_system_is "${before_system}"
    check_home_same "${before_home}"
    vm "sudo ${HELPER} index"
    check_way_back "${name}"
    ring_status | grep -qx "result_ring=${name}"
    ring_status | grep -qx "pending="
    # The cleanup unit removed the replaced system at this start.
    vm "timeout 120 bash -c 'while systemctl is-active --quiet ${DISTRO_ID}-update-cleanup.service; do sleep 2; done'" || true
    check_no_replaced
    vm "sudo btrfs subvolume list / | awk '{print \$NF}'" | tee "${WORK}/subvolumes.txt"
    grep -qx '@home' "${WORK}/subvolumes.txt"
}

case_boot() {
    local name before_home
    install_debs
    # The initramfs was made with the boot hook when the package came in.
    vm "set -e
        sudo test -e /var/lib/${DISTRO_ID}/rings-initramfs/\$(uname -r)
        sudo lsinitramfs /boot/initrd.img-\$(uname -r) > /tmp/ringtest-initrd.txt
        grep -q 'scripts/init-bottom/${DISTRO_ID}-ring' /tmp/ringtest-initrd.txt
        grep -q '/overlay.ko' /tmp/ringtest-initrd.txt"
    before_home="$(home_state)"
    name="$(vm "sudo ${HELPER} take manual 'boot test'")"
    echo "ring: ${name}"
    check_boot_entry "${name}"
    vm "echo after | sudo tee /etc/ringtest-after-ring >/dev/null"
    vm "sudo grub-reboot '${DISTRO_ID}-rings>${DISTRO_ID}-ring-${name}'"
    restart_vm
    check_booted "${name}"
    check_home_same "${before_home}"
    vm "test ! -e /etc/ringtest-after-ring"
    vm "echo in-ring | sudo tee /etc/ringtest-in-ring >/dev/null"
    vm "findmnt -no SOURCE,FSTYPE / /home /.snapshots; systemctl --failed --no-legend" | tee "${WORK}/ring-boot.txt"
    # GRUB cannot clear next_entry on Btrfs: clear it on the real system.
    vm "sudo bash -c 'top=\$(mktemp -d); mount -o subvolid=5 \$(findmnt -nvo SOURCE --mountpoint /.snapshots) \$top && grub-editenv \$top/@/boot/grub/grubenv unset next_entry; umount \$top'"
    restart_vm
    vm "set -e
        test \"\$(findmnt -nvo FSROOT --mountpoint /)\" = /@
        test -e /etc/ringtest-after-ring
        test ! -e /etc/ringtest-in-ring"
    check_home_same "${before_home}"
    # From the ring started by the boot menu, going back to it for good.
    vm "sudo grub-reboot '${DISTRO_ID}-rings>${DISTRO_ID}-ring-${name}'"
    restart_vm
    check_booted "${name}"
    vm "sudo bash -c 'top=\$(mktemp -d); mount -o subvolid=5 \$(findmnt -nvo SOURCE --mountpoint /.snapshots) \$top && grub-editenv \$top/@/boot/grub/grubenv unset next_entry; umount \$top'"
    vm "sudo ${HELPER} schedule ${name} cli"
    restart_vm
    vm "set -e
        test \"\$(findmnt -nvo FSROOT --mountpoint /)\" = /@
        test ! -e /etc/ringtest-after-ring
        test ! -e /etc/ringtest-in-ring"
    check_home_same "${before_home}"
    vm "sudo ${HELPER} index"
    check_no_replaced || { vm "sleep 20"; check_no_replaced; }
}

case_retention() {
    local protected first second third oldest count
    install_debs
    vm "sudo ${HELPER} set limit 3"
    protected="$(vm "sudo ${HELPER} take update")"
    first="$(vm "sudo ${HELPER} take manual one")"
    second="$(vm "sudo ${HELPER} take manual two")"
    third="$(vm "sudo ${HELPER} take manual three")"
    echo "protected ${protected}; ${first} ${second} ${third}"
    ring_status | grep -qx "protected=${protected}"
    count="$(ring_names | wc -l)"
    (( count >= 4 ))
    check_attention count
    # Nothing was deleted by the check.
    for ring in "${protected}" "${first}" "${second}" "${third}"; do check_ring_present "${ring}"; done
    # The protected ring is refused.
    if vm "sudo ${HELPER} delete ${protected}" 2>"${WORK}/refused.txt"; then echo "the protected ring was deleted"; return 1; fi
    grep -q "always kept" "${WORK}/refused.txt"
    check_ring_present "${protected}"
    # An older ring can be deleted when asked.
    oldest="$(ring_names | grep -vx "${protected}" | head -n 1)"
    vm "sudo ${HELPER} delete ${oldest}"
    if ring_names | grep -qx "${oldest}"; then echo "the oldest ring was not deleted"; return 1; fi
    check_ring_present "${protected}"
    # Under the free space share: attention, nothing deleted.
    vm "sudo ${HELPER} set limit 100 && sudo ${HELPER} set free 50"
    vm "set -e; avail=\$(df --output=avail -B1 /var/cache | tail -n1); size=\$(df --output=size -B1 /var/cache | tail -n1); fill=\$(( avail - size * 45 / 100 )); if (( fill > 0 )); then sudo fallocate -l \$fill /var/cache/ringtest-fill; fi; sudo ${HELPER} index"
    check_attention space
    count="$(ring_names | wc -l)"
    vm "sudo ${HELPER} index; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --reinstall /tmp/ringtest-debs/${DISTRO_ID}-base_*_all.deb" > "${WORK}/reinstall.log" 2>&1
    test "$(ring_names | wc -l)" -ge "${count}"
    check_ring_present "${protected}"
    vm "sudo rm -f /var/cache/ringtest-fill; sudo ${HELPER} set free 10; sudo ${HELPER} index"
    check_attention none
    # The update wrapper no longer deletes earlier update rings.
    vm "awk '/^prune_snapshots|SNAPSHOTS_KEPT/' /usr/libexec/${DISTRO_ID}/offline-update | (! grep -q .)"
}

# Each check above fails once on a case made to fail it.
case_broken() {
    local before name state
    install_debs
    make_probe
    before="$(home_state)"
    vm "mkdir -p ~/Documents && printf 'changed\n' >> ~/Documents/ringtest-broken.txt"
    if check_home_same "${before}"; then echo "check_home_same missed a changed file"; return 1; fi
    echo "check_home_same fails on a changed home file: ok"

    state="$(system_state)"
    vm "printf '# broken\n' | sudo tee -a /etc/issue >/dev/null"
    if check_system_is "${state}" >/dev/null; then echo "check_system_is missed a changed file"; return 1; fi
    echo "check_system_is fails on a changed system file: ok"

    name="$(vm "sudo ${HELPER} take manual broken")"
    if check_way_back "${name}"; then echo "check_way_back passed without going back"; return 1; fi
    echo "check_way_back fails without a way-back ring: ok"
    if check_changes_name_app "${name}"; then echo "check_changes_name_app passed without the app"; return 1; fi
    echo "check_changes_name_app fails without an installed app: ok"

    check_boot_entry "${name}"
    vm "sudo mv /boot/grub/${DISTRO_ID}-rings.cfg /boot/grub/${DISTRO_ID}-rings.cfg.off"
    if check_boot_entry "${name}"; then echo "check_boot_entry passed without the list"; return 1; fi
    echo "check_boot_entry fails without the boot menu list: ok"
    vm "sudo mv /boot/grub/${DISTRO_ID}-rings.cfg.off /boot/grub/${DISTRO_ID}-rings.cfg"

    if check_booted "${name}"; then echo "check_booted passed on a normal start"; return 1; fi
    echo "check_booted fails on a normal start: ok"

    # A replaced system left behind is seen.
    vm "sudo bash -c 'top=\$(mktemp -d); mount -o subvolid=5 \$(findmnt -nvo SOURCE --mountpoint /.snapshots) \$top && btrfs subvolume create \$top/@-replaced-ringtest >/dev/null; umount \$top'"
    if check_no_replaced; then echo "check_no_replaced missed a replaced system"; return 1; fi
    echo "check_no_replaced fails with a replaced system left: ok"

    # A ring deleted behind the helper's back is seen as gone.
    vm "sudo btrfs subvolume delete /.snapshots/${name} >/dev/null && sudo ${HELPER} index"
    if check_ring_present "${name}"; then echo "check_ring_present missed a deleted ring"; return 1; fi
    echo "check_ring_present fails on a deleted ring: ok"

    vm "sudo ${HELPER} set limit 100 && sudo ${HELPER} index"
    if check_attention count; then echo "check_attention passed under the limit"; return 1; fi
    echo "check_attention fails under the limit: ok"

    # The going back is never done outside a shutdown.
    name="$(vm "sudo ${HELPER} take manual apply")"
    vm "sudo ${HELPER} schedule ${name} cli && sudo ${HELPER} apply" 2>&1 | tee "${WORK}/apply-refused.txt"
    grep -q "only at shutdown" "${WORK}/apply-refused.txt"
    vm "sudo ${HELPER} cancel"
    echo "apply refuses to run outside a shutdown: ok"
}

run_case() {
    local name="$1" status=0
    WORK="${ROOT_DIR}/${name}"
    PIDFILE="${WORK}/qemu.pid"
    if [[ -n "${RINGTEST_REUSE:-}" ]]; then
        # Looking at the overlay a kept case left (RINGTEST_REUSE=CASE).
        WORK="${ROOT_DIR}/${RINGTEST_REUSE}"
        PIDFILE="${WORK}/qemu.pid"
        [[ -r "${WORK}/disk.qcow2" ]] || die "no kept overlay in ${WORK}"
    else
        rm -rf "${WORK}"
        install -d "${WORK}"
        qemu-img create -q -f qcow2 -b "${DISK}" -F qcow2 "${WORK}/disk.qcow2"
        cp "${VARS_SOURCE}" "${WORK}/efivars.fd"
        chmod 644 "${WORK}/efivars.fd"   # a read-only base gives a read-only copy
    fi
    log "${name}: starting"
    boot
    # The case in a subshell of its own with errexit, called outside any
    # condition, so every failing check fails it (errexit is ignored inside
    # anything called from a condition, subshells included).
    set +e
    (set -e; [[ -z "${RINGTEST_TRACE:-}" ]] || set -x; "case_${name}") > "${WORK}/case.log" 2>&1
    status=$?
    set -e
    cat "${WORK}/case.log"
    shutdown_vm
    if (( status == 0 )); then
        printf 'ok   %s\n' "${name}" | tee -a "${ROOT_DIR}/report.txt"
        [[ "${RINGTEST_KEEP:-}" == 1 ]] || rm -f "${WORK}/disk.qcow2" "${WORK}/efivars.fd"
    else
        printf 'FAIL %s (see %s)\n' "${name}" "${WORK}" | tee -a "${ROOT_DIR}/report.txt"
        RESULT=1
    fi
}

(( $# > 0 )) || die "usage: $0 explore|manual|boot|retention|broken..."
install -d "${ROOT_DIR}"
RESULT=0
for name in "$@"; do
    declare -F "case_${name}" >/dev/null || die "no case ${name}"
    run_case "${name}"
done
exit "${RESULT}"
