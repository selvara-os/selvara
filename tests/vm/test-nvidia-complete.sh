#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# NVIDIA's desktop parts reach computers that installed the driver before
# Nightly 2 (ADR-0209, amended), end to end on a system installed from the
# ISO (out/iso-test/uefi/vm, a copy of the golden disk). A virtual machine
# has no NVIDIA card, but the packages install the same way:
#   1. the driver is installed with the driver offer of the installed
#      system (the Beta 1 driver-install): Debian's 550 driver without
#      libnvidia-egl-gbm1 and libnvidia-allocator1, gbm/ without
#      nvidia-drm_gbm.so (the state of the MSI before Davide's fix);
#   2. <id>-base and <id>-desktop of out/packages/distro-base, repacked
#      with a newer version, come as an update from a repository signed
#      with the release key, installed from Settings > Software Update at a
#      restart (PackageKit's offline update);
#   3. at the next boot, before the login screen, the missing parts are
#      installed (<id>-driver-complete.service) and nvidia-drm_gbm.so
#      resolves to a file;
#   4. driver-install of the update blocks sleep until the restart, and
#      the user cannot override the block;
#   5. the emergency fallback switches the login screen to the X11 session
#      and ends when the graphics change.
# Logs and screens go to out/test/nvidia-complete/.
# Usage: flock out/.vm.lock tests/vm/test-nvidia-complete.sh
#        NVIDIA_FROM=update ...  starts at step 2 (the driver is installed)
#        NVIDIA_FROM=checks ...  only steps 4 and 5 (after a full run)
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

export DEVVM_INSTANCE=uefi ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
PORT="${UPDATE_REPO_PORT:-8645}"
REPO="${OUT_DIR}/test/nvidia-repo"
SHOTS="${OUT_DIR}/test/nvidia-complete"
install -d "${SHOTS}"
gbm=/usr/lib/x86_64-linux-gnu/gbm/nvidia-drm_gbm.so

vm() {
    "${DEVVM}" ssh "$@"
}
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
    # check DESCRIPTION COMMAND: one line of the report.
    local what="$1"
    shift
    if vm "$@" >> "${SHOTS}/checks.log" 2>&1; then
        printf 'ok   %s\n' "${what}" | tee -a "${SHOTS}/report.txt"
    else
        printf 'FAIL %s\n' "${what}" | tee -a "${SHOTS}/report.txt"
        failed=1
    fi
}
failed=0
: > "${SHOTS}/report.txt"

log "repository with the newer ${DISTRO_ID}-base and ${DISTRO_ID}-desktop"
"${REPO_ROOT}/build/scripts/test-key.sh" ensure >/dev/null
"${REPO_ROOT}/build/scripts/container.sh" run \
    tests/vm/update/make-nvidia-repo.sh

python3 -I -m http.server "${PORT}" --bind 127.0.0.1 --directory "${REPO}" > "${SHOTS}/http.log" 2>&1 &
server=$!
trap 'kill "${server}" 2>/dev/null || true' EXIT

"${DEVVM}" status 2>/dev/null | grep -qi "^state: *running" || "${DEVVM}" start
wait_up

# Our repository is served here: the published one answers 404 until the
# Nightly 2 repository fix, and Beta 1's driver-install stops on that.
# Only our test repository and Debian: the nightly source is not published.
vm "sudo sed -i 's#^URIs: .*#URIs: http://10.0.2.2:${PORT}/#' /etc/apt/sources.list.d/${DISTRO_ID}.sources"
# Only our test repository and Debian: the nightly source is not published yet.
vm "for f in /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources; do [ -e \"\$f\" ] && sudo mv \"\$f\" /root/ || true; done"
# The test repository is signed with the test key (ADR-0723).
# shellcheck source=update/test-key.sh
. "${REPO_ROOT}/tests/vm/update/test-key.sh"
trust_test_key vm > "${SHOTS}/test-key.txt" 2>&1 || die "the guest could not be made to trust the test key"

if [[ -z "${NVIDIA_FROM:-}" ]]; then
    log "0. without NVIDIA's driver nothing is missing"
    vm "cat > /tmp/driver-install-new" < <(sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g" "${REPO_ROOT}/packages/distro-base/drivers/driver-install")
    check "no NVIDIA driver: driver-install missing prints nothing" "sh /tmp/driver-install-new missing | (! grep -q .)"

    log "1. the driver, from the installed system's driver offer"
    vm "sudo /usr/libexec/${DISTRO_ID}/driver-install nvidia" > "${SHOTS}/1-driver-install.log" 2>&1 || true
    vm "dpkg-query -W -f='\${db:Status-Abbrev} \${Package} \${Version}\n' 'nvidia*' 'libnvidia*' 'libgles-nvidia*' 2>/dev/null; ls -l /usr/lib/x86_64-linux-gnu/gbm/" > "${SHOTS}/1-state.txt"
    check "1. nvidia-driver installed by the Beta 1 offer" "dpkg-query -W -f='\${db:Status-Abbrev}' nvidia-driver | grep -q '^ii'"
    check "1. reproduced: libnvidia-allocator1 and libnvidia-egl-gbm1 not installed" "! dpkg-query -W -f='\${db:Status-Abbrev}' libnvidia-allocator1 2>/dev/null | grep -q '^ii' && ! dpkg-query -W -f='\${db:Status-Abbrev}' libnvidia-egl-gbm1 2>/dev/null | grep -q '^ii'"
    check "1. reproduced: ${gbm} does not resolve" "! test -e ${gbm}"
fi

if [[ "${NVIDIA_FROM:-}" != checks ]]; then
log "2. the update from Settings > Software Update, at a restart"
vm "sudo apt-get update -q" > "${SHOTS}/2-apt-update.log" 2>&1
vm "mkdir -p /tmp/${DISTRO_ID}-update-test && cat > /tmp/${DISTRO_ID}-update-test/press.py" < "${REPO_ROOT}/tests/vm/update/press.py"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 15
"${DEVVM}" screenshot "${SHOTS}/2-settings-available.png"
session "python3 -I /tmp/${DISTRO_ID}-update-test/press.py '*' 'Restart and Update' 60"
sleep 3
session "python3 -I /tmp/${DISTRO_ID}-update-test/press.py '*' 'Restart and Update' 60"
wait_down
n=0
for _ in $(seq 150); do
    n=$((n + 1))
    "${DEVVM}" screenshot "${SHOTS}/2-restart-$(printf '%03d' "${n}").png" >/dev/null 2>&1 || true
    vm true 2>/dev/null && break
    sleep 3
done
wait_up
sleep 30
"${DEVVM}" screenshot "${SHOTS}/3-after-update.png"

log "3. the missing parts, before the login screen"
vm "sudo journalctl -b -1 -o cat -u packagekit-offline-update.service | tail -n 30" > "${SHOTS}/2-offline-update.txt" 2>&1 || true
vm "sudo journalctl -b -o short-precise -u ${DISTRO_ID}-graphics-boot.service -u ${DISTRO_ID}-driver-complete.service -u sddm.service -u display-manager.service -t ${DISTRO_ID}-drivers" > "${SHOTS}/3-boot-journal.txt" 2>&1 || true
vm "dpkg-query -W -f='\${db:Status-Abbrev} \${Package} \${Version}\n' 'nvidia*' 'libnvidia*' 'libgles-nvidia*' 'libopengl0' '${DISTRO_ID}-base' 2>/dev/null; ls -l /usr/lib/x86_64-linux-gnu/gbm/; readlink -e ${gbm}" > "${SHOTS}/3-state.txt" 2>&1 || true
check "2. the update installed ${DISTRO_ID}-base +nvidia1" "dpkg-query -W -f='\${Version}' ${DISTRO_ID}-base | grep -q '+nvidia1'"
for part in libnvidia-egl-gbm1 libnvidia-allocator1 libgles-nvidia1 libgles-nvidia2 libnvidia-cfg1 nvidia-vulkan-icd libopengl0; do
    check "3. ${part} installed" "dpkg-query -W -f='\${db:Status-Abbrev}' ${part} | grep -q '^ii'"
done
check "3. ${gbm} resolves to a file" "test -f \"\$(readlink -e ${gbm})\""
check "3. driver-install missing prints nothing" "/usr/libexec/${DISTRO_ID}/driver-install missing | (! grep -q .)"
check "3. ${DISTRO_ID}-driver-complete ran and succeeded" "systemctl show -p Result --value ${DISTRO_ID}-driver-complete.service | grep -qx success && systemctl show -p ExecMainStatus --value ${DISTRO_ID}-driver-complete.service | grep -qx 0"
# A finished oneshot unit keeps no timestamps: the journal's order says it.
done_at="$(vm "sudo journalctl -b -o short-unix -t ${DISTRO_ID}-drivers --grep 'complete: installed' | awk 'NR == 1 { print \$1 }'")"
sddm_at="$(vm "sudo journalctl -b -o short-unix -u sddm.service --grep 'Started sddm' | awk 'NR == 1 { print \$1 }'")"
if [[ -n "${done_at}" && -n "${sddm_at}" ]] && awk -v a="${done_at}" -v b="${sddm_at}" 'BEGIN { exit !(a <= b) }'; then
    echo "ok   3. it finished before the login screen started (${done_at} <= ${sddm_at})" | tee -a "${SHOTS}/report.txt"
else
    echo "FAIL 3. completion at '${done_at}', login screen at '${sddm_at}'" | tee -a "${SHOTS}/report.txt"
    failed=1
fi

fi

log "4. no sleep after a driver installation until the restart"
vm "sudo /usr/libexec/${DISTRO_ID}/driver-install nvidia" > "${SHOTS}/4-driver-install.log" 2>&1 || true
vm "systemd-inhibit --list --no-pager" > "${SHOTS}/4-inhibitors.txt" 2>&1 || true
check "4. a block inhibitor for sleep with the restart message" "systemd-inhibit --list --no-pager | grep -q 'Restart to finish installing the graphics driver'"
# From the graphical session, like the shell's Sleep and PowerDevil. Only
# while the block exists: otherwise the machine would really sleep.
if vm "systemd-inhibit --list --no-pager | grep -q 'Restart to finish installing'"; then
    # logind answers "no" only when an inhibitor blocks sleep and polkit
    # refuses to ignore it for the active session; "challenge" would mean
    # a password could override the block.
    vm "cat > /tmp/${DISTRO_ID}-sleep-check.sh" <<'CHECK'
#!/bin/sh
echo "CanSuspend: $(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanSuspend)"
pkcheck --action-id org.freedesktop.login1.suspend-ignore-inhibit --process $$
echo "pkcheck=$?"
CHECK
    session "systemd-run --user --quiet --wait --collect --pipe sh /tmp/${DISTRO_ID}-sleep-check.sh" > "${SHOTS}/4-sleep-check.txt" 2>&1 || true
    if grep -qx 'CanSuspend: s "no"' "${SHOTS}/4-sleep-check.txt"; then
        echo "ok   4. logind says the session cannot sleep (CanSuspend no)" | tee -a "${SHOTS}/report.txt"
    else
        echo "FAIL 4. $(tr '\n' ' ' < "${SHOTS}/4-sleep-check.txt")" | tee -a "${SHOTS}/report.txt"
        failed=1
    fi
    if grep -qx 'pkcheck=1' "${SHOTS}/4-sleep-check.txt"; then
        echo "ok   4. polkit refuses suspend-ignore-inhibit to the session" | tee -a "${SHOTS}/report.txt"
    else
        echo "FAIL 4. polkit answer: $(tr '\n' ' ' < "${SHOTS}/4-sleep-check.txt")" | tee -a "${SHOTS}/report.txt"
        failed=1
    fi
fi
check "4. the GBM backend was checked" "grep -q 'GBM backend /usr/lib' /var/log/${DISTRO_ID}-drivers.log"

log "5. the emergency fallback"
session "busctl --user call org.kde.KWin /KWin org.kde.KWin supportInformation" > "${SHOTS}/5-kwin-support.txt" 2>&1 || true
if grep -q 'OpenGL renderer string' "${SHOTS}/5-kwin-support.txt"; then
    echo "ok   5. KWin's support information names the renderer: $(grep -o 'OpenGL renderer string: [^\\]*' "${SHOTS}/5-kwin-support.txt" | head -n1)" | tee -a "${SHOTS}/report.txt"
else
    echo "FAIL 5. no renderer in KWin's support information" | tee -a "${SHOTS}/report.txt"
    failed=1
fi
vm "sudo journalctl -b -o cat -t ${DISTRO_ID}-drivers --grep 'session: login'" > "${SHOTS}/5-login-check.txt" 2>&1 || true
if grep -q 'rendering software' "${SHOTS}/5-login-check.txt"; then
    echo "ok   5. graphics-check saw the software rendering at login: $(head -n1 "${SHOTS}/5-login-check.txt")" | tee -a "${SHOTS}/report.txt"
else
    echo "FAIL 5. graphics-check logged no rendering at login" | tee -a "${SHOTS}/report.txt"
    failed=1
fi
check "5. a virtual machine gets no fallback from it" "! sudo test -e /var/lib/${DISTRO_ID}/graphics-emergency"
session "systemd-run --user --quiet --wait --collect pkexec /usr/libexec/${DISTRO_ID}/graphics-session emergency no-acceleration" > "${SHOTS}/5-emergency.log" 2>&1 || true
vm "sudo cat /var/lib/sddm/state.conf /var/lib/${DISTRO_ID}/graphics-session /var/lib/${DISTRO_ID}/graphics-emergency /etc/${DISTRO_ID}/x11-reason" > "${SHOTS}/5-state.txt" 2>&1 || true
check "5. the session's request needs no password and sets the X11 session" "sudo grep -qx 'Session=/usr/share/xsessions/${DISTRO_ID}-x11.desktop' /var/lib/sddm/state.conf"
check "5. x11-reason says why" "grep -qx 'emergency=no-acceleration' /etc/${DISTRO_ID}/x11-reason"
check "5. the same graphics keep the fallback" "sudo /usr/libexec/${DISTRO_ID}/graphics-session check && sudo test -e /var/lib/${DISTRO_ID}/graphics-emergency"
vm "sudo sed -i '1s/^/changed /' /var/lib/${DISTRO_ID}/graphics-emergency"
check "5. changed graphics end it: Wayland again" "sudo /usr/libexec/${DISTRO_ID}/graphics-session check && ! sudo test -e /var/lib/${DISTRO_ID}/graphics-emergency && sudo grep -qx 'Session=/usr/share/wayland-sessions/${DISTRO_ID}.desktop' /var/lib/sddm/state.conf && ! test -e /etc/${DISTRO_ID}/x11-reason"
vm "sudo cat /var/log/${DISTRO_ID}-drivers.log" > "${SHOTS}/drivers.log" 2>&1 || true

[[ "${failed}" == 0 ]] || die "some checks failed: ${SHOTS}/report.txt"
log "all checks passed: ${SHOTS}/report.txt"
