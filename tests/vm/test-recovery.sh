#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 items 15, 16, 17 and 21b in one VM, in one firmware mode:
#   MODE=uefi   OVMF with Secure Boot on and the Microsoft keys enrolled
#               (Debian's signed shim, GRUB and kernel)
#   MODE=bios   SeaBIOS (legacy BIOS). No installed system started with
#               BIOS exists yet, so the copy of the UEFI system is made
#               bootable first: started with UEFI once, it gets a 1 MiB BIOS
#               boot partition in the free space before the EFI system
#               partition and GRUB for i386-pc (grub-pc-bin, grub-install
#               --target=i386-pc), as the installer does on a BIOS computer;
#               then every start is SeaBIOS. The system keeps Debian's
#               grub-efi-amd64 package: update-grub and the menu are the same.
#
# A reflink copy of an installed system (the base is never written) gets the
# built <id>-base package and then, one start each:
#   boot       firmware mode, Secure Boot state (mokutil, dmesg), the signed
#              chain, the session reaches the desktop
#   menu       grub.cfg before and after the package (diff in log/), the
#              "Safe Graphics" and "Recovery" entries, recovery without
#              "single", grub-script-check
#   failed     (UEFI) a graphics card the normal start cannot use (a test
#              drop-in makes the login screen fail unless nomodeset): that
#              start never reaches the desktop; the next start shows the boot
#              menu with Safe Graphics chosen, nobody presses a key, it
#              reaches the desktop and the flag is cleared once it ran
#   update     (UEFI) an offline update (a probe package from a local folder,
#              through PackageKit) clears the flag: the start after it is the
#              normal one although the card is still "broken"
#   recovery   the Recovery entry in English: check the disk, repair a
#              package left half configured, the command line refused with a
#              wrong password and opened with the user's own one, then
#              "Start the desktop with Safe Graphics" reaches the desktop
#   italian    the system in Italian: the boot menu's words, the recovery menu
#              in Italian, go back to a Ring made before a marker file; the
#              marker is gone at the next start
#   emergency  emergency.target shows the recovery menu (never the locked
#              root prompt) and its Restart works
#   safe       (BIOS) the Safe Graphics entry reaches the desktop
# The test picks boot entries through a one-shot variable in the GRUB
# environment block on the EFI system partition (a test-only script in
# /etc/grub.d, written by this test into the copy), so that no key press
# has to hit the menu at the right moment. Every recovery screen is a
# screenshot in log/ (software GPU).
#
# Usage (one VM slot):
#   RC_MODE=uefi|bios RC_DIR=/scratch RC_BASE=/base RC_DEBS=/debs build/scripts/vm-slot.sh tests/vm/test-recovery.sh
# RC_BASE holds disk.qcow2 and efivars.fd; RC_DEBS a folder with the
# <id>-base and <id>-apt-source .deb files.
# Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

MODE="${RC_MODE:?RC_MODE: uefi or bios}"
DIR="${RC_DIR:?RC_DIR: the scratch folder}"
BASE_DIR="${RC_BASE:?RC_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${RC_DEBS:?RC_DEBS: a folder with the built packages}"
LOG="${DIR}/log"
[[ "${MODE}" == uefi || "${MODE}" == bios ]] || die "RC_MODE must be uefi or bios"
export DEVVM_INSTANCE="${MODE}" DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
USER_NAME="${ISOTEST_USER}"
PASSWORD_FILE="${DEV_STATE_DIR}/iso-test/user-password"
[[ -r "${PASSWORD_FILE}" ]] || die "no user password at ${PASSWORD_FILE}"
compgen -G "${DEBS}/${OWN}-base_*.deb" >/dev/null || die "RC_DEBS: no ${OWN}-base_*.deb in ${DEBS}"
rm -rf "${DIR}/vm" "${LOG}" "${DIR}/probe"
install -d "${DIR}/vm" "${LOG}" "${DIR}/probe"
for f in disk.qcow2 efivars.fd known_hosts; do
    [[ -r "${BASE_DIR}/${f}" ]] && cp --reflink=auto "${BASE_DIR}/${f}" "${DIR}/vm/"
done
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"
ENVFILE="/boot/efi/EFI/${OWN}/grubenv"
PROBE="${OWN}-recovery-probe"
FAILFLAG="/var/lib/${PROBE}-fail"

# A probe package whose configuration fails while a flag file exists, in
# version 1 and 2 (2 is the offline update), and a folder that APT reads.
for version in 1 2; do
    pkg="${DIR}/probe/pkg${version}"
    mkdir -p "${pkg}/DEBIAN"
    cat > "${pkg}/DEBIAN/control" <<EOF
Package: ${PROBE}
Version: ${version}
Architecture: all
Maintainer: test <test@example.org>
Description: test package for the recovery menu
 Its configuration step fails while ${FAILFLAG} exists.
EOF
    printf '%s\n' '#!/bin/sh' 'set -e' "[ ! -e ${FAILFLAG} ] || { echo 'probe: failing on purpose' >&2; exit 1; }" 'exit 0' > "${pkg}/DEBIAN/postinst"
    chmod 755 "${pkg}/DEBIAN/postinst"
done
mkdir -p "${DIR}/probe/repo"
"${REPO_ROOT}/build/scripts/container.sh" run bash -c '
    set -e
    d="$1"
    dpkg-deb --build "${d}/pkg1" "${d}/'"${PROBE}"'_1_all.deb"
    dpkg-deb --build "${d}/pkg2" "${d}/repo/'"${PROBE}"'_2_all.deb"
    cd "${d}/repo" && dpkg-scanpackages --multiversion . /dev/null > Packages' _ "${DIR#"${REPO_ROOT}"/}/probe" > "${LOG}/probe-build.txt" 2>&1 \
    || die "could not build the probe packages"

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
key() { "${DEVVM}" key "$1" >/dev/null 2>&1; sleep "${2:-0.4}"; }
# type_text TEXT: TEXT on the VM's keyboard (US layout), then nothing else.
type_text() {
    local text="$1" i c k
    for ((i = 0; i < ${#text}; i++)); do
        c="${text:i:1}"
        case "${c}" in
            [a-z0-9]) k="${c}" ;;
            ' ') k=spc ;;
            /) k=slash ;;
            -) k=minus ;;
            .) k='dot' ;;
            _) k=shift-minus ;;
            *) echo "type_text: no key for '${c}'" >&2; return 1 ;;
        esac
        "${DEVVM}" key "${k}" >/dev/null 2>&1
        sleep 0.12
    done
}
wait_up() {
    local i
    for i in $(seq 120); do vm true >/dev/null 2>&1 && return 0; sleep 5; done
    return 1
}
wait_down() {
    local i
    for i in $(seq 90); do vm true >/dev/null 2>&1 || return 0; sleep 2; done
    return 1
}

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${MODE} ${name}")
        printf 'PASS %s %s\n' "${MODE}" "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 12
        results+=("FAIL ${MODE} ${name}")
        printf 'FAIL %s %s\n' "${MODE}" "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi "state: *running" || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
fatal() {
    results+=("FAIL ${MODE} $1")
    printf 'FAIL %s %s (stopping)\n' "${MODE}" "$1"
    finish
}
trap '"${DEVVM}" stop >/dev/null 2>&1' EXIT

# The desktop is up: a graphical session of the user with its shell (ours;
# on X11, the compatibility session that Safe Graphics uses, ours or
# Plasma's).
desktop_up() {
    local id info
    for id in $(vm "loginctl list-sessions --no-legend" | awk '{print $1}'); do
        info="$(vm "loginctl show-session ${id} -p Class -p State -p Type" | tr '\n' ' ')"
        [[ "${info}" == *Class=user* && "${info}" == *State=active* ]] || continue
        if [[ "${info}" == *Type=wayland* ]]; then
            vm "pgrep -u \$(id -u) -x ${OWN}-shell" && return 0
        elif [[ "${info}" == *Type=x11* ]]; then
            vm "pgrep -u \$(id -u) -x ${OWN}-shell || pgrep -u \$(id -u) -x plasmashell" && return 0
        fi
    done
    return 1
}
desktop_down() { ! desktop_up; }
# wait_desktop SECONDS: true as soon as the desktop is up.
wait_desktop() {
    local i
    for ((i = 0; i < $1; i += 10)); do desktop_up >/dev/null 2>&1 && return 0; sleep 10; done
    return 1
}
pending() { vm "sudo grub-editenv ${ENVFILE} list" | sed -n 's/^boot_pending=//p'; }
set_pending() { vm "sudo grub-editenv ${ENVFILE} set boot_pending=$1"; }
# wait_flag_cleared SECONDS: boot-ok has set boot_pending back to 0.
wait_flag_cleared() {
    local i
    for ((i = 0; i < $1; i += 10)); do [[ "$(pending)" == 0 ]] && return 0; sleep 10; done
    pending
    return 1
}
# next_start ID: the next start (only that one) uses the boot entry ID.
next_start() { vm "sudo grub-editenv ${ENVFILE} set ${OWN}_test_next=$1"; }
reboot_vm() {
    vm "sudo systemctl reboot" >/dev/null 2>&1
    wait_down || { echo "the VM did not go down"; return 1; }
}
# wait_recovery: the recovery start has its menu on the screen. It has no
# SSH: the kernel's last message before the system starts (on the serial
# console, counted from the restart) and then the time the recovery target
# takes on this host.
wait_recovery() {
    local i
    for i in $(seq 180); do
        tail -c +"$((serial_mark + 1))" "${DIR}/vm/serial.log" 2>/dev/null | grep -aq 'Freeing unused kernel image' && break
        sleep 2
    done
    sleep 45
}
mark_serial() { serial_mark="$(stat -c %s "${DIR}/vm/serial.log" 2>/dev/null || echo 0)"; }
serial_mark=0
# After a start without SSH (the recovery menu): the VM restarts by itself
# from the menu; wait for it to come back.
come_back() {
    wait_down >/dev/null 2>&1
    wait_up
}

if [[ "${MODE}" == bios ]]; then
    echo "== bios: make the copy start with BIOS"
    DEVVM_INSTANCE=uefi "${DEVVM}" start >/dev/null 2>&1 || die "the VM did not start (UEFI, to prepare)"
    for _ in $(seq 120); do DEVVM_INSTANCE=uefi timeout 60 "${DEVVM}" ssh true >/dev/null 2>&1 && break; sleep 5; done
    DEVVM_INSTANCE=uefi timeout 900 "${DEVVM}" ssh '
        set -e
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends grub-pc-bin
        echo "start=2048, size=2048, type=21686148-6449-6E6F-744E-656564454649" | sudo sfdisk --append --no-reread --force /dev/vda
        sudo sfdisk -l /dev/vda
        sudo grub-install --target=i386-pc /dev/vda
        sudo systemctl poweroff' > "${LOG}/bios-prepare.log" 2>&1
    for _ in $(seq 60); do DEVVM_INSTANCE=uefi "${DEVVM}" status 2>/dev/null | grep -qi "state: *running" || break; sleep 3; done
    DEVVM_INSTANCE=uefi "${DEVVM}" stop >/dev/null 2>&1
    grep -q 'Installation finished. No error reported' "${LOG}/bios-prepare.log" || die "could not make the copy start with BIOS, see ${LOG}/bios-prepare.log"
fi

echo "== ${MODE}: start the system"
"${DEVVM}" start >/dev/null 2>&1 || die "the VM did not start"
wait_up || die "the VM did not come up"
wait_desktop 180
shot start-desktop
vm "mokutil --sb-state; echo ---; sudo dmesg | grep -iE 'secure boot|secureboot|lockdown'; echo ---; test -d /sys/firmware/efi && echo EFI || echo BIOS; echo ---; cat /proc/cmdline; uname -r" > "${LOG}/boot-facts.txt" 2>&1
if [[ "${MODE}" == uefi ]]; then
    check boot-uefi-mode vm 'test -d /sys/firmware/efi'
    check boot-secure-boot-on vm 'mokutil --sb-state | grep -q "SecureBoot enabled" && sudo dmesg | grep -q "secureboot: Secure boot enabled"'
    vm "sudo find /boot/efi/EFI -iname '*.efi' | sort; sudo efibootmgr -v 2>&1 | head -n 8; dpkg-query -W shim-signed grub-efi-amd64-signed linux-image-amd64" > "${LOG}/boot-chain.txt" 2>&1
    check boot-signed-chain vm 'sudo dmesg | grep -q "Loaded X.509 cert .Debian Secure Boot CA" && sudo find /boot/efi/EFI/'"${OWN}"' -iname "shimx64.efi" | grep -q . && dpkg -s shim-signed grub-efi-amd64-signed | grep -c "^Status: install ok installed" | grep -qx 2'
else
    check boot-bios-mode vm '! test -d /sys/firmware/efi'
fi
check boot-desktop desktop_up

echo "== ${MODE}: the built base package, the boot menu before and after"
# The menu stays 25 s so that the screenshots show it (test only), and the
# test's one-shot boot entry (read and cleared by GRUB itself, on the FAT
# EFI system partition that GRUB can write).
vm "printf 'GRUB_TIMEOUT=25\nGRUB_TIMEOUT_STYLE=menu\n' | sudo tee /etc/default/grub.d/99-test-menu.cfg >/dev/null"
vm "sudo tee /etc/grub.d/11_test_next >/dev/null; sudo chmod 755 /etc/grub.d/11_test_next" <<EOF
#!/bin/sh
# test-recovery.sh only: the one-shot boot entry of the test.
uuid="\$(grub-probe --target=fs_uuid /boot/efi)"
cat <<GRUBCFG
insmod part_gpt
insmod fat
search --no-floppy --fs-uuid --set=test_esp \${uuid}
if [ -n "\\\${test_esp}" ]; then
  load_env -f (\\\${test_esp})/EFI/${OWN}/grubenv ${OWN}_test_next
  if [ -n "\\\${${OWN}_test_next}" ]; then
    set default="\\\${${OWN}_test_next}"
    set timeout=3
    set ${OWN}_test_next=
    save_env -f (\\\${test_esp})/EFI/${OWN}/grubenv ${OWN}_test_next
  fi
fi
GRUBCFG
EOF
vm "test -e ${ENVFILE} || sudo grub-editenv ${ENVFILE} create"
vm "sudo update-grub" > "${LOG}/update-grub-before.log" 2>&1
vm "sudo cat /boot/grub/grub.cfg" > "${LOG}/grub-before.cfg" 2>&1
vm "dpkg-query -W ${OWN}-base" > "${LOG}/base-before.txt" 2>&1
"${DEVVM}" install "${DEBS}"/"${OWN}"-apt-source_*.deb "${DEBS}"/"${OWN}"-base_*.deb > "${LOG}/install-base.log" 2>&1
base_version="$(basename "$(compgen -G "${DEBS}/${OWN}-base_*_all.deb" | head -n 1)" | cut -d_ -f2)"
check base-installed vm "dpkg-query -W -f='\${Status} \${Version}' ${OWN}-base | grep -qxF 'install ok installed ${base_version}'"
vm "sudo update-grub" > "${LOG}/update-grub-after.log" 2>&1
vm "sudo cat /boot/grub/grub.cfg" > "${LOG}/grub-after.cfg" 2>&1
diff -u "${LOG}/grub-before.cfg" "${LOG}/grub-after.cfg" > "${LOG}/grub.diff"
awk '/^(menuentry|submenu) /' "${LOG}/grub-after.cfg" > "${LOG}/menu-top.txt"
# No error or warning that update-grub did not print before the package
# (the os-prober notice is Debian's own, on every system).
check menu-update-grub-clean bash -c "! diff <(grep -iE 'error|warning' '${LOG}/update-grub-before.log') <(grep -iE 'error|warning' '${LOG}/update-grub-after.log') | grep -q '^>'"
check menu-grub-syntax vm "sudo grub-script-check /boot/grub/grub.cfg"
check menu-safe-entry grep -q "^menuentry '${DISTRO_NAME} (Safe Graphics)'.*'${OWN}-basic-graphics'" "${LOG}/grub-after.cfg"
check menu-recovery-entry grep -q "^menuentry 'Recovery' .*'${OWN}-recovery'" "${LOG}/grub-after.cfg"
check menu-recovery-no-single bash -c "! grep -E '^[[:space:]]*linux' '${LOG}/grub-after.cfg' | grep -qw single"
check menu-recovery-target bash -c "[ \"\$(grep -E '^[[:space:]]*linux' '${LOG}/grub-after.cfg' | grep -c '${OWN}-recovery.target')\" -ge 2 ]"
check menu-recovery-nomodeset bash -c "grep '${OWN}-recovery.target' '${LOG}/grub-after.cfg' | grep -qw nomodeset"
check menu-unit-files vm "systemctl cat ${OWN}-recovery.target ${OWN}-recovery.service >/dev/null && test -x /usr/libexec/${OWN}/recovery-menu && systemctl cat emergency.service rescue.service | grep -c 'recovery-menu' | grep -qx 2"
if [[ "${MODE}" == uefi ]]; then
    check menu-failed-start-selects-safe grep -q "set default=\"${OWN}-basic-graphics\"" "${LOG}/grub-after.cfg"
else
    check menu-bios-no-start-check bash -c "! grep -q boot_pending '${LOG}/grub-after.cfg'"
fi
# A package left half configured, for the repair (the flag is removed
# again before the recovery start).
"${DEVVM}" install "${DIR}/probe/${PROBE}_1_all.deb" > "${LOG}/install-probe.log" 2>&1
vm "sudo touch ${FAILFLAG}; sudo dpkg -i /tmp/devvm-install/${PROBE}_1_all.deb" >> "${LOG}/install-probe.log" 2>&1
vm "sudo rm -f ${FAILFLAG}"
check probe-half-configured vm "dpkg -s ${PROBE} | grep -q '^Status: install ok half-configured'"

if [[ "${MODE}" == uefi ]]; then
    echo "== uefi: a start that does not reach the desktop"
    wait_flag_cleared 180 > "${LOG}/flag-before-failed.txt" 2>&1
    vm "sudo install -d /etc/systemd/system/sddm.service.d; sudo tee /etc/systemd/system/sddm.service.d/99-test-broken.conf >/dev/null; sudo touch /etc/${OWN}-test-broken-graphics; sudo systemctl daemon-reload" <<EOF
# test-recovery.sh only: the login screen does not start unless nomodeset,
# like a graphics card that the normal start cannot drive.
[Service]
ExecStartPre=/bin/sh -c '! { [ -e /etc/${OWN}-test-broken-graphics ] && ! grep -qw nomodeset /proc/cmdline; }'
EOF
    reboot_vm || fatal failed-reboot
    wait_up || fatal failed-come-back
    sleep 90
    shot failed-start
    vm "cat /proc/cmdline; systemctl is-failed sddm; sudo grub-editenv ${ENVFILE} list" > "${LOG}/failed-state.txt" 2>&1
    check failed-normal-start vm '! grep -qw nomodeset /proc/cmdline'
    check failed-no-desktop desktop_down
    check failed-flag-stays vm "sudo grub-editenv ${ENVFILE} list | grep -qx boot_pending=1"

    echo "== uefi: the next start suggests Safe Graphics by itself"
    reboot_vm || fatal suggest-reboot
    # The menu shows 10 s with Safe Graphics chosen; nobody presses a key.
    for i in 4 7 10 13 16; do sleep 3; shot "suggest-menu-${i}"; done
    wait_up || fatal suggest-come-back
    check suggest-safe-graphics vm 'grep -qw nomodeset /proc/cmdline'
    check suggest-desktop wait_desktop 240
    shot suggest-desktop
    check suggest-flag-cleared wait_flag_cleared 240

    echo "== uefi: an offline update clears the flag"
    vm "sudo install -d /srv/${PROBE}" >/dev/null
    vm "sudo tee /srv/${PROBE}/${PROBE}_2_all.deb >/dev/null" < "${DIR}/probe/repo/${PROBE}_2_all.deb"
    vm "sudo tee /srv/${PROBE}/Packages >/dev/null" < "${DIR}/probe/repo/Packages"
    vm "echo 'deb [trusted=yes] file:/srv/${PROBE} ./' | sudo tee /etc/apt/sources.list.d/${PROBE}.list >/dev/null"
    vm "sudo dpkg --configure -a >/dev/null 2>&1; dpkg-query -W ${PROBE}" > "${LOG}/update-probe-before.txt" 2>&1
    # pkcon (packagekit-tools) is not part of the system; the test adds it.
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends packagekit-tools" > "${LOG}/update-pkcon.txt" 2>&1
    vm "sudo pkcon -p refresh force; sudo pkcon -p -y --allow-untrusted --only-download update ${PROBE}; sudo pkcon offline-get-prepared; sudo pkcon offline-trigger; ls -l /system-update" > "${LOG}/update-prepare.txt" 2>&1
    check update-prepared vm 'test -L /system-update'
    reboot_vm || fatal update-reboot
    # The update start (flag 1, set by GRUB), the update, its own restart;
    # then the start that tells whether the flag was cleared.
    wait_up || fatal update-come-back
    # SSH may answer during the update start itself: wait for the start
    # after it.
    for _ in $(seq 30); do
        vm 'test -L /system-update || systemctl is-active -q system-update.target' >/dev/null 2>&1 || break
        sleep 10
    done
    wait_up || fatal update-come-back-2
    sleep 60
    vm "cat /proc/cmdline; dpkg-query -W ${PROBE}; sudo cat /var/lib/${OWN}/update-result; sudo journalctl -b -1 --no-pager | grep -E 'offline-update|pk-offline' | tail -n 20" > "${LOG}/update-state.txt" 2>&1
    check update-installed vm "dpkg-query -W -f='\${Version}' ${PROBE} | grep -qx 2"
    check update-next-start-normal vm '! grep -qw nomodeset /proc/cmdline'
    vm "sudo rm -f /etc/${OWN}-test-broken-graphics /etc/systemd/system/sddm.service.d/99-test-broken.conf /etc/apt/sources.list.d/${PROBE}.list; sudo systemctl daemon-reload"
    # Half configured again, for the repair.
    vm "sudo touch ${FAILFLAG}; sudo dpkg -i /srv/${PROBE}/${PROBE}_2_all.deb; sudo rm -f ${FAILFLAG}" >> "${LOG}/install-probe.log" 2>&1
    check probe-half-configured-2 vm "dpkg -s ${PROBE} | grep -q '^Status: install ok half-configured'"
fi

echo "== ${MODE}: the recovery menu in English"
vm "sudo rm -f /root/advanced-ok /var/log/${OWN}-recovery.log"
[[ "${MODE}" == bios ]] || set_pending 0
next_start "${OWN}-recovery"
mark_serial
reboot_vm || fatal recovery-reboot
wait_recovery
shot recovery-menu-en
# 3: check and repair the disk
# (the whole disk is read: about a minute in the VM, longer on a busy host;
# keys typed meanwhile are lost)
key 3; key ret 150
shot recovery-disk
key ret 2
# 4: repair the installed software (no network in recovery)
key 4; key ret 40
shot recovery-repair
key ret 2
# 5: the command line, first with a wrong password, then the user's own
key 5; key ret 2
shot recovery-password
type_text wrongpassword; key ret 4
shot recovery-password-wrong
type_text "$(cat "${PASSWORD_FILE}")"; key ret 3
shot recovery-shell
type_text "touch /root/advanced-ok"; key ret 1
shot recovery-shell-typed
type_text exit; key ret 2
shot recovery-after-shell
# 2: start the desktop with Safe Graphics
key 2; key ret 5
shot recovery-safe-start
wait_up || fatal recovery-safe-come-back
check recovery-safe-desktop wait_desktop 240
shot recovery-safe-desktop
check recovery-safe-nomodeset vm 'grep -qw nomodeset /proc/cmdline && grep -q systemd.unit='"${OWN}"'-recovery.target /proc/cmdline'
vm "sudo cat /var/log/${OWN}-recovery.log; echo ---; sudo journalctl -b --no-pager -u ${OWN}-recovery.service | tail -n 20; echo ---; sudo journalctl -b --no-pager | grep -iE 'unix_chkpwd|password check failed|authentication failure' | tail -n 5" > "${LOG}/recovery-en-log.txt" 2>&1
check recovery-unit-ran vm "sudo journalctl -b --no-pager -u ${OWN}-recovery.service | grep -q 'Recovery menu'"
check recovery-disk-checked vm "sudo grep -q 'disk check' /var/log/${OWN}-recovery.log && sudo grep -qE 'result: (ok|fixed)' /var/log/${OWN}-recovery.log"
check recovery-repaired vm "dpkg -s ${PROBE} | grep -q '^Status: install ok installed'"
check recovery-shell-after-password vm "sudo test -e /root/advanced-ok && sudo stat -c %U /root/advanced-ok | grep -qx root && sudo grep -q 'command line opened after the password of ${USER_NAME}' /var/log/${OWN}-recovery.log"
# The wrong password was refused before the right one opened the command
# line (the menu logs each attempt).
check recovery-wrong-password-refused vm "sudo grep -E 'password not accepted|command line opened' /var/log/${OWN}-recovery.log | head -n 2 | tr '\n' ' ' | grep -q 'password not accepted for ${USER_NAME} .*command line opened'"
[[ "${MODE}" == bios ]] || check recovery-safe-flag-cleared wait_flag_cleared 240

echo "== ${MODE}: in Italian, go back to a Ring"
vm "locale -a; cat /etc/default/locale" > "${LOG}/locale-before.txt" 2>&1
vm "grep -qi '^it_IT.UTF-8 UTF-8' /etc/locale.gen || { echo 'it_IT.UTF-8 UTF-8' | sudo tee -a /etc/locale.gen >/dev/null; }; sudo locale-gen >/dev/null 2>&1; echo 'LANG=it_IT.UTF-8' | sudo tee /etc/default/locale >/dev/null; sudo update-grub" > "${LOG}/update-grub-it.log" 2>&1
vm "sudo cat /boot/grub/grub.cfg" > "${LOG}/grub-it.cfg" 2>&1
check italian-menu-words bash -c "grep -q \"^menuentry '${DISTRO_NAME} (Grafica sicura)'\" '${LOG}/grub-it.cfg' && grep -q \"^menuentry 'Ripristino'\" '${LOG}/grub-it.cfg'"
check italian-grub-syntax vm "sudo grub-script-check /boot/grub/grub.cfg"
vm "sudo /usr/libexec/${OWN}/rings take manual recovery-test; sudo /usr/libexec/${OWN}/rings index; cat /run/${OWN}/rings/list" > "${LOG}/ring-take.txt" 2>&1
vm "sudo touch /etc/recovery-probe-marker; sync"
check ring-made bash -c "grep -q 'recovery-test' '${LOG}/ring-take.txt'"
[[ "${MODE}" == bios ]] || set_pending 0
next_start "${OWN}-recovery"
mark_serial
reboot_vm || fatal italian-reboot
wait_recovery
shot recovery-menu-it
key 1; key ret 10
shot recovery-rings-it
key 1; key ret 2
shot recovery-rings-sure-it
key s; key ret 5
shot recovery-rings-restarting-it
come_back || fatal italian-come-back
wait_desktop 240
shot after-ring
vm "sudo cat /var/lib/${OWN}/rings-result 2>/dev/null; sudo journalctl -b -1 --no-pager | grep -iE 'rings|went back' | tail -n 15" > "${LOG}/ring-result.txt" 2>&1
check ring-went-back vm '! test -e /etc/recovery-probe-marker'
check ring-result vm "sudo grep -q '^Result=went-back' /var/lib/${OWN}/rings-result"
check ring-desktop desktop_up
# The normal start after Safe Graphics: the automatic login is back on the
# Wayland session.
check normal-after-safe-wayland vm "grep -qx 'Session=${OWN}.desktop' /etc/sddm.conf && loginctl list-sessions --no-legend | awk '{print \$1}' | xargs -n1 loginctl show-session -p Type | grep -qx Type=wayland"

echo "== ${MODE}: emergency mode shows the recovery menu"
vm "sudo systemctl --no-block isolate emergency.target" >/dev/null 2>&1
wait_down >/dev/null 2>&1
sleep 20
shot emergency-menu
# 6: restart
key 6; key ret 3
wait_up || fatal emergency-come-back
wait_desktop 240
vm "sudo journalctl -b -1 --no-pager | grep -iE 'emergency|recovery-menu|root account|sulogin' | tail -n 20" > "${LOG}/emergency-journal.txt" 2>&1
check emergency-menu-ran vm "sudo grep -q 'menu started (emergency)' /var/log/${OWN}-recovery.log"
check emergency-no-locked-root bash -c "! grep -qi 'root account is locked' '${LOG}/emergency-journal.txt'"

if [[ "${MODE}" == bios ]]; then
    echo "== bios: the Safe Graphics entry from the menu"
    next_start "${OWN}-basic-graphics"
    reboot_vm || fatal safe-reboot
    wait_up || fatal safe-come-back
    check safe-desktop-reached wait_desktop 240
    shot safe-desktop
    check safe-nomodeset vm 'grep -qw nomodeset /proc/cmdline'
fi

finish
