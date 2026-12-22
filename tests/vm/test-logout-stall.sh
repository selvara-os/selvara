#!/usr/bin/env bash
# Logout stall test: how long KWin's main thread stops at a logout, in our
# session and in stock Plasma on the same disk and packages.
#
# The disk is a reflink copy of a base; the packages are installed and the VM
# restarted. SDDM then logs the test user in by itself after every logout
# (Autologin Relogin=true), into the session under test. Each round opens
# four windows, optionally pushes KWin's memory out to swap first (as after a
# long session on 4 GB: the soak's state when the gate saw the hang), logs
# out through org.kde.Shutdown (what the shell's Log Out does) and records:
#   - KWin "main thread was hanging" lines of that logout
#   - the slowest KWin D-Bus answer during it (tests/vm/kwin-stall-probe.py)
#   - screen dumps every 0.25 s for 8 s after the logout request (rounds 1
#     and 2), to look at what the screen showed
#
# Usage: tests/vm/test-logout-stall.sh SESSION ROUNDS RECLAIM OUT_DIR
#   SESSION   selvara or plasma
#   RECLAIM   1 pushes KWin's memory to swap before each logout, 0 does not
# Environment: STALL_DISK (base disk, efivars.fd next to it), STALL_DEBS
# (.deb files, space separated), DEVVM_GPU (default software). It runs
# itself through build/scripts/vm-slot.sh.
set -euo pipefail

if [[ -z "${DEVVM_SLOT:-}" ]]; then
    exec "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../../build/scripts/vm-slot.sh" "$(realpath "${BASH_SOURCE[0]}")" "$@"
fi

SESSION="${1:?usage: test-logout-stall.sh SESSION ROUNDS RECLAIM OUT_DIR}"
ROUNDS="${2:?}"
RECLAIM="${3:?}"
OUT="$(realpath -m "${4:?}")"
REPO_ROOT="$(realpath "$(dirname "${BASH_SOURCE[0]}")/../..")"
# shellcheck source=../../build/scripts/lib.sh
. "${REPO_ROOT}/build/scripts/lib.sh"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
export DEVVM_INSTANCE=uefi DEVVM_GPU="${DEVVM_GPU:-software}"
VM_DIR="${REPO_ROOT}/out/stall/vm-s${DEVVM_SLOT}"
export DEVVM_VM_DIR="${VM_DIR}"
DISK="${STALL_DISK:?STALL_DISK is required}"

say() { printf '[%s] %s\n' "$(date +%T)" "$*" | tee -a "${OUT}/log.txt"; }
vm() { timeout 120 "${DEVVM}" ssh "$@"; }
# Expanded in the guest, not here.
# shellcheck disable=SC2016
user_env='export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus'

cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1 || true
    rm -f "${VM_DIR}/disk.qcow2"
}

wait_ssh() {
    local waited=0
    until timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; do
        sleep 5
        waited=$((waited + 5))
        (( waited < 600 )) || return 1
    done
}

# The session under test is up: its graphical session is active and its
# shell (ours or plasmashell) runs.
wait_session() {
    local shell waited=0
    [[ "${SESSION}" == plasma ]] && shell=plasmashell || shell=selvara-shell
    until vm "loginctl list-sessions --no-legend | awk '\$3 == \"tester\"' | while read -r s _; do loginctl show-session \$s -p Type --value; done | grep -qx wayland && pgrep -u tester -x ${shell} >/dev/null"; do
        sleep 3
        waited=$((waited + 3))
        (( waited < 180 )) || return 1
    done
    sleep 15
}

main() {
    install -d "${OUT}" "${VM_DIR}"
    : >"${OUT}/log.txt"
    trap cleanup EXIT
    "${DEVVM}" stop >/dev/null 2>&1 || true
    rm -f "${VM_DIR}/disk.qcow2" "${VM_DIR}/efivars.fd" "${VM_DIR}/known_hosts"
    cp --reflink=always "${DISK}" "${VM_DIR}/disk.qcow2"
    cp --reflink=auto "$(dirname "${DISK}")/efivars.fd" "${VM_DIR}/efivars.fd"
    chmod 0644 "${VM_DIR}/disk.qcow2" "${VM_DIR}/efivars.fd"
    if [[ ! -e "${REPO_ROOT}/out/cache/ovmf" ]]; then
        install -d "${REPO_ROOT}/out/cache"
        ln -sfn "${MAIN_ROOT}/out/cache/ovmf" "${REPO_ROOT}/out/cache/ovmf"
    fi
    say "session ${SESSION}, ${ROUNDS} rounds, reclaim ${RECLAIM}, GPU ${DEVVM_GPU}, disk ${DISK}"
    "${DEVVM}" start >"${OUT}/start.log" 2>&1
    wait_ssh || { say "FAIL no SSH"; exit 1; }
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null 2>&1 || true
    if [[ -n "${STALL_DEBS:-}" ]]; then
        # shellcheck disable=SC2086
        "${DEVVM}" install ${STALL_DEBS} >"${OUT}/install.log" 2>&1 || { say "FAIL install"; exit 1; }
    fi
    local desktop
    desktop=selvara.desktop
    if [[ "${SESSION}" == plasma ]]; then
        # The stock Plasma session is hidden in SelvaraOS (its entry has no
        # command): a test entry starts it the way Plasma's own does.
        desktop=plasma-stock-test.desktop
        vm "printf '[Desktop Entry]\nType=Application\nName=Plasma (test)\nExec=/usr/lib/x86_64-linux-gnu/libexec/plasma-dbus-run-session-if-needed /usr/bin/startplasma-wayland\nDesktopNames=KDE\n' | sudo tee /usr/share/wayland-sessions/${desktop} >/dev/null"
    fi
    vm "printf '[Autologin]\nUser=tester\nSession=${desktop}\nRelogin=true\n' | sudo tee /etc/sddm.conf.d/zz-logout-stall.conf >/dev/null"
    # /etc/sddm.conf, read after sddm.conf.d, names the session of the test
    # disk's own autologin: it must name the session under test too.
    vm "[ ! -f /etc/sddm.conf ] || sudo sed -i 's/^Session=.*/Session=${desktop}/' /etc/sddm.conf"
    (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" >/dev/null 2>&1 &)
    sleep 20
    wait_ssh || { say "FAIL no SSH after the restart"; exit 1; }
    vm "dpkg-query -W selvara-base selvara-shell selvara-rounded-corners kwin-wayland plasma-workspace" >"${OUT}/versions.txt" 2>&1 || true
    vm "mkdir -p /tmp/stall && cat > /tmp/stall/probe.py" <"${REPO_ROOT}/tests/vm/kwin-stall-probe.py"
    vm "sudo systemd-run --quiet --unit=stall-probe --collect python3 -I /tmp/stall/probe.py /var/tmp/stall-probe \$(id -u)"
    if ! wait_session; then
        say "FAIL the ${SESSION} session did not start"
        vm "loginctl list-sessions --no-legend; cat /etc/sddm.conf.d/*; ls /usr/share/wayland-sessions /usr/share/selvara/sessions/wayland; command -v plasmashell; sudo journalctl -b --no-pager -o short-iso | grep -iE 'sddm|plasmashell|startplasma|autologin' | tail -n 80" >"${OUT}/no-session.txt" 2>&1 || true
        exit 1
    fi
    vm "${user_env}; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false; pkill -x selvara-welcome || true" >/dev/null 2>&1 || true
    vm "loginctl list-sessions --no-legend | awk '\$3 == \"tester\"' | while read -r s _; do loginctl show-session \$s -p Desktop -p Type; done" >"${OUT}/session.txt" 2>&1 || true

    local round before after start frames
    for ((round = 1; round <= ROUNDS; round++)); do
        vm "${user_env}; for app in dolphin selvara-settings selvara-text-editor alacritty; do systemd-run --user --quiet --collect \$app >/dev/null 2>&1; done" || true
        sleep 12
        if [[ "${RECLAIM}" == 1 ]]; then
            vm "f=\$(ls -d /sys/fs/cgroup/user.slice/user-\$(id -u).slice/user@\$(id -u).service/session.slice/plasma-kwin_wayland.service 2>/dev/null); echo 400M | sudo tee \$f/memory.reclaim >/dev/null 2>&1; grep -E '^(anon|zswapped|file) ' \$f/memory.stat | tr '\n' ' '; cat \$f/memory.swap.current" >>"${OUT}/reclaim.txt" 2>&1 || true
        fi
        before="$(vm "sudo journalctl -b --no-pager | grep -c 'main thread was hanging' || true" | tail -n1)"
        start="$(date +%s.%N)"
        frames="${OUT}/round-${round}"
        if (( round <= 2 )); then
            "${DEVVM}" frames "${frames}" 32 0.25 >/dev/null 2>&1 &
        fi
        vm "${user_env}; qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout" >/dev/null 2>&1 || true
        wait
        sleep 5
        wait_session || { say "FAIL round ${round}: no session after the logout"; exit 1; }
        after="$(vm "sudo journalctl -b --no-pager | grep -c 'main thread was hanging' || true" | tail -n1)"
        say "round ${round}: hang lines $(( after - before ))"
        printf '%s %s\n' "${round}" "${start}" >>"${OUT}/rounds.txt"
    done
    vm "sudo journalctl -b --no-pager -o short-iso-precise | gzip -c" >"${OUT}/journal.txt.gz" || true
    vm "sudo tar -C /var/tmp -czf - stall-probe" >"${OUT}/probe.tar.gz" || true
    say "done"
}

main "$@"
