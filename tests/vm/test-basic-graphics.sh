#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The "(Safe Graphics)" boot entry and the menu after a failed start
# (ADR-0570), on a UEFI system with Secure Boot installed from the ISO: a
# reflink copy of the golden disk in out/vm (never the golden folder).
#   1. update-grub makes the entry with nomodeset and the boot_pending block;
#   2. a normal start reaches the session and boot-ok clears the flag;
#   3. a start after boot_pending=1 shows the menu (screenshot) with Safe
#      Graphics chosen; left alone, it starts with nomodeset, reaches the
#      session on the framebuffer and clears the flag;
#   5. the next normal start has no nomodeset.
# Logs and screens go to out/test/basic-graphics/.
# Usage: flock out/.vm.lock tests/vm/test-basic-graphics.sh
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

export DEVVM_INSTANCE=uefi ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_VM_DIR="${DEVVM_VM_DIR:-${OUT_DIR}/vm}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
SHOTS="${OUT_DIR}/test/basic-graphics"
install -d "${SHOTS}"
failed=0
: > "${SHOTS}/report.txt"

vm() { "${DEVVM}" ssh "$@"; }
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"
}
wait_up() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    die "the VM did not come up"
}
wait_down() {
    for _ in $(seq 60); do vm true 2>/dev/null || return 0; sleep 2; done
    die "the VM did not restart"
}
check() {
    local what="$1"
    shift
    if vm "$@" >> "${SHOTS}/checks.log" 2>&1; then
        printf 'ok   %s\n' "${what}" | tee -a "${SHOTS}/report.txt"
    else
        printf 'FAIL %s\n' "${what}" | tee -a "${SHOTS}/report.txt"
        failed=1
    fi
}
reboot_vm() {
    vm "sudo systemctl reboot" || true
    wait_down
}
env_file="/boot/efi/EFI/${DISTRO_ID}/grubenv"

"${DEVVM}" status 2>/dev/null | grep -qi "^state: *running" || "${DEVVM}" start
wait_up
sleep 45

log "1. install the packages, make the menu"
"${DEVVM}" install "${REPO_ROOT}"/out/packages/distro-base/*.deb > "${SHOTS}/1-install.log" 2>&1
vm "sudo update-grub" > "${SHOTS}/1-update-grub.log" 2>&1
vm "sudo cat /boot/grub/grub.cfg" > "${SHOTS}/1-grub.cfg" 2>&1
check "1. the entry exists with nomodeset and its id" "sudo grep -A20 \"${DISTRO_ID}-basic-graphics'\" /boot/grub/grub.cfg | grep -q 'linux.*nomodeset'"
check "1. the normal entry has no nomodeset" "! sudo awk '/^menuentry .${DISTRO_NAME}. /{f=1} f&&/linux/{print; exit}' /boot/grub/grub.cfg | grep -q nomodeset"
check "1. the entry follows the other ones: title in the menu" "sudo grep -q \"menuentry '${DISTRO_NAME} (Safe Graphics)'\" /boot/grub/grub.cfg"
check "1. a failed start selects Safe Graphics by default" "sudo grep -q 'set default=\"${DISTRO_ID}-basic-graphics\"' /boot/grub/grub.cfg"
check "1. the boot check reads and sets boot_pending" "sudo grep -q 'save_env -f .*/EFI/${DISTRO_ID}/grubenv boot_pending' /boot/grub/grub.cfg"
check "1. the environment block exists on the EFI system partition" "sudo grub-editenv ${env_file} list | grep -q '^boot_pending='"

log "2. a normal start reaches the session and clears the flag"
reboot_vm
wait_up
sleep 100
"${DEVVM}" screenshot "${SHOTS}/2-normal.png"
check "2. no nomodeset in the command line" "! grep -qw nomodeset /proc/cmdline"
check "2. boot-ok ran: boot_pending is 0" "sudo grub-editenv ${env_file} list | grep -qx 'boot_pending=0'"

log "3. a start after a failed one shows the menu with Safe Graphics chosen"
# The test system logs in by itself with the normal session, which has to
# be the X11 one for the Safe Graphics start (as a person would pick it at
# the login screen); put back before step 5.
vm "sudo cp /etc/sddm.conf /root/sddm.conf.test && sudo sed -i 's/^Session=.*/Session=${DISTRO_ID}-x11.desktop/' /etc/sddm.conf"
vm "sudo grub-editenv ${env_file} set boot_pending=1"
reboot_vm
# The menu is 800x600 (GRUB's own mode), the splash and the desktop are
# not: wait for it. Nobody presses a key: the entry that is already
# chosen starts after the countdown.
seen=0
for _ in $(seq 120); do
    "${DEVVM}" frames "${SHOTS}/3-poll" 1 >/dev/null 2>&1 || true
    if file "${SHOTS}/3-poll/frame-000.png" | grep -q '800 x 600'; then seen=1; break; fi
    sleep 0.5
done
(( seen == 1 )) || { echo "FAIL 3. the menu did not appear" | tee -a "${SHOTS}/report.txt"; failed=1; }
cp "${SHOTS}/3-poll/frame-000.png" "${SHOTS}/3-menu.png" || true
wait_up
sleep 100
"${DEVVM}" screenshot "${SHOTS}/3-basic.png"
vm "cat /proc/cmdline; ls -l /sys/class/drm/card*/device/driver; sudo journalctl -b -t ${DISTRO_ID}-drivers; sudo cat /var/log/${DISTRO_ID}-drivers.log; loginctl list-sessions --no-pager; ps -eo pid,cmd | grep -E 'kwin|selvara-shell' | grep -v grep" > "${SHOTS}/3-state.txt" 2>&1 || true
vm "sudo dmesg | grep -iE 'efifb|simplefb|sysfb|efi.*(gop|graphics)|fb0'; for f in virtual_size bits_per_pixel stride name modes; do echo \$f: \$(cat /sys/class/graphics/fb0/\$f); done" > "${SHOTS}/3-framebuffer.txt" 2>&1 || true
session "busctl --user call org.kde.KWin /KWin org.kde.KWin supportInformation" > "${SHOTS}/3-kwin-support.txt" 2>&1 || true
check "3. left alone, Safe Graphics started: the kernel has nomodeset" "grep -qw nomodeset /proc/cmdline"
# The picture is whole: the screen shows the mode the kernel's framebuffer
# draws in (a different mode garbled the whole picture).
fb_size="$(vm "cat /sys/class/graphics/fb0/virtual_size" 2>/dev/null | tr ',' 'x')"
shot_size="$(file "${SHOTS}/3-basic.png" | grep -oE '[0-9]+ x [0-9]+' | tr -d ' ')"
if [[ -n "${fb_size}" && "${fb_size}" == "${shot_size}" ]]; then
    printf 'ok   %s\n' "3. the screen shows the framebuffer's mode (${fb_size})" | tee -a "${SHOTS}/report.txt"
else
    printf 'FAIL %s\n' "3. the screen shows the framebuffer's mode (framebuffer ${fb_size:-none}, screen ${shot_size:-none})" | tee -a "${SHOTS}/report.txt"
    failed=1
fi
check "3. there is no DRM device and the framebuffer is there" "! ls /dev/dri/card* && test -e /dev/fb0"
check "3. the login screen's default session is X11 (state.conf)" "sudo grep -qx 'Session=/usr/share/xsessions/${DISTRO_ID}-x11.desktop' /var/lib/sddm/state.conf"
check "3. the login screen ran on X11 (SDDM drop-in)" "grep -qx 'DisplayServer=x11' /etc/sddm.conf.d/99-${DISTRO_ID}-basic-graphics.conf"
check "3. Xorg runs on the framebuffer (fbdev or vesa)" "pgrep -x Xorg && sudo grep -rqiE 'using driver|module.*(fbdev|vesa)' /var/log/Xorg.0.log ~/.local/share/xorg /var/lib/sddm/.local/share/sddm 2>/dev/null"
check "3. the session is X11" "loginctl list-sessions --no-legend | awk '{print \$1}' | while read -r s; do loginctl show-session \$s -p Type; done | grep -qx 'Type=x11'"
check "3. no other graphics driver is loaded" "! lsmod | grep -qE '^(nouveau|i915|amdgpu|nvidia|bochs|virtio_gpu|qxl) '"
check "3. the session is up (shell running)" "pgrep -u \$(id -u) -x ${DISTRO_ID}-shell"
check "3. KWin runs" "pgrep -u \$(id -u) -x kwin_x11"
check "3. graphics-boot logged the Safe Graphics start" "sudo grep -q 'basic graphics' /var/log/${DISTRO_ID}-drivers.log"
check "3. graphics-check logged it at login" "sudo grep -q 'login.*basic graphics' /var/log/${DISTRO_ID}-drivers.log"
check "3. the flag is cleared again by this start" "sudo grub-editenv ${env_file} list | grep -qx 'boot_pending=0'"

log "5. the next normal start"
vm "sudo cp /root/sddm.conf.test /etc/sddm.conf"
reboot_vm
wait_up
sleep 100
"${DEVVM}" screenshot "${SHOTS}/5-normal.png"
check "5. no nomodeset" "! grep -qw nomodeset /proc/cmdline"
check "5. a graphics device is back" "ls /dev/dri/card*"
check "5. the login screen is back on Wayland" "! test -e /etc/sddm.conf.d/99-${DISTRO_ID}-basic-graphics.conf && sudo grep -qx 'Session=/usr/share/wayland-sessions/${DISTRO_ID}.desktop' /var/lib/sddm/state.conf"
check "5. the session is Wayland again" "pgrep -u \$(id -u) -x kwin_wayland"

(( failed == 0 )) || die "some checks failed: ${SHOTS}/report.txt"
log "all checks passed"
