#!/usr/bin/env bash
# Busy-stall loop: the two soak actions at which the virgl gate saw KWin's
# main thread busy for over a second (closing Search after typing "file",
# and the Text Editor window opening), repeated in one session, with
# tests/vm/kwin-stall-probe.py and tests/vm/kwin-stall-stacks.py running.
#
# Usage: tests/vm/test-busy-stall.sh SESSION LOOPS OUT_DIR
#   SESSION   selvara (Search is Meta+Space) or plasma (KRunner, Alt+Space)
# Environment: STALL_DISK, STALL_DEBS, DEVVM_GPU (default virgl). It runs
# itself through build/scripts/vm-slot.sh.
set -euo pipefail

if [[ -z "${DEVVM_SLOT:-}" ]]; then
    exec "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../../build/scripts/vm-slot.sh" "$(realpath "${BASH_SOURCE[0]}")" "$@"
fi

SESSION="${1:?usage: test-busy-stall.sh SESSION LOOPS OUT_DIR}"
LOOPS="${2:?}"
OUT="$(realpath -m "${3:?}")"
REPO_ROOT="$(realpath "$(dirname "${BASH_SOURCE[0]}")/../..")"
# shellcheck source=../../build/scripts/lib.sh
. "${REPO_ROOT}/build/scripts/lib.sh"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
export DEVVM_INSTANCE=uefi DEVVM_GPU="${DEVVM_GPU:-virgl}"
VM_DIR="${REPO_ROOT}/out/stall/vm-s${DEVVM_SLOT}"
export DEVVM_VM_DIR="${VM_DIR}"
DISK="${STALL_DISK:?STALL_DISK is required}"

say() { printf '[%s] %s\n' "$(date +%T)" "$*" | tee -a "${OUT}/log.txt"; }
vm() { timeout 120 "${DEVVM}" ssh "$@"; }
key() { "${DEVVM}" key "$1" >/dev/null; sleep 0.3; }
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

wait_session() {
    local shell waited=0
    [[ "${SESSION}" == plasma ]] && shell=plasmashell || shell=selvara-shell
    until vm "pgrep -u tester -x ${shell} >/dev/null && pgrep -u tester -x kwin_wayland >/dev/null"; do
        sleep 3
        waited=$((waited + 3))
        (( waited < 300 )) || return 1
    done
    sleep 20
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
    say "session ${SESSION}, ${LOOPS} loops, GPU ${DEVVM_GPU}, disk ${DISK}"
    "${DEVVM}" start >"${OUT}/start.log" 2>&1
    wait_ssh || { say "FAIL no SSH"; exit 1; }
    vm "timeout 300 systemctl is-system-running --wait" >/dev/null 2>&1 || true
    if [[ -n "${STALL_DEBS:-}" ]]; then
        # shellcheck disable=SC2086
        "${DEVVM}" install ${STALL_DEBS} >"${OUT}/install.log" 2>&1 || { say "FAIL install"; exit 1; }
    fi
    local desktop=selvara.desktop
    if [[ "${SESSION}" == plasma ]]; then
        desktop=plasma-stock-test.desktop
        vm "printf '[Desktop Entry]\\nType=Application\\nName=Plasma (test)\\nExec=/usr/lib/x86_64-linux-gnu/libexec/plasma-dbus-run-session-if-needed /usr/bin/startplasma-wayland\\nDesktopNames=KDE\\n' | sudo tee /usr/share/wayland-sessions/${desktop} >/dev/null"
    fi
    vm "printf '[Autologin]\\nUser=tester\\nSession=${desktop}\\nRelogin=true\\n' | sudo tee /etc/sddm.conf.d/zz-busy-stall.conf >/dev/null; [ ! -f /etc/sddm.conf ] || sudo sed -i 's/^Session=.*/Session=${desktop}/' /etc/sddm.conf"
    (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" >/dev/null 2>&1 &)
    sleep 20
    wait_ssh || { say "FAIL no SSH after the restart"; exit 1; }
    vm "dpkg-query -W selvara-base selvara-shell selvara-tiling selvara-window-motion selvara-panorama selvara-rounded-corners kwin-wayland" >"${OUT}/versions.txt" 2>&1 || true
    vm "mkdir -p /tmp/stall && cat > /tmp/stall/probe.py" <"${REPO_ROOT}/tests/vm/kwin-stall-probe.py"
    vm "cat > /tmp/stall/stacks.py" <"${REPO_ROOT}/tests/vm/kwin-stall-stacks.py"
    vm "sudo systemd-run --quiet --unit=stall-probe --collect python3 -I /tmp/stall/probe.py /var/tmp/stall-probe \$(id -u)"
    wait_session || { say "FAIL the ${SESSION} session did not start"; exit 1; }
    vm "${user_env}; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false; pkill -x selvara-welcome || true; for app in dolphin selvara-settings alacritty; do systemd-run --user --quiet --collect \$app >/dev/null 2>&1; done" >/dev/null 2>&1 || true
    sleep 10
    vm "sudo systemd-run --quiet --unit=stall-stacks --collect python3 -I /tmp/stall/stacks.py /var/tmp/stall-probe/stacks 4"
    local search=meta_l-spc i before after
    [[ "${SESSION}" == plasma ]] && search=alt-spc
    before="$(vm "sudo journalctl -b --no-pager | grep -c 'main thread was hanging' || true" | tail -n1)"
    for ((i = 1; i <= LOOPS; i++)); do
        printf '%s search %s\n' "$(date +%s.%N)" "${i}" >>"${OUT}/actions.txt"
        key "${search}"; sleep 1.5
        key f; key i; key l; key e; sleep 1
        printf '%s esc %s\n' "$(date +%s.%N)" "${i}" >>"${OUT}/actions.txt"
        key esc; sleep 2.5
        printf '%s editor-open %s\n' "$(date +%s.%N)" "${i}" >>"${OUT}/actions.txt"
        vm "${user_env}; systemd-run --user --quiet --collect selvara-text-editor" >/dev/null 2>&1 || true
        sleep 4
        printf '%s editor-close %s\n' "$(date +%s.%N)" "${i}" >>"${OUT}/actions.txt"
        vm "pkill -x selvara-text-ed || true" >/dev/null 2>&1 || true
        sleep 2
    done
    after="$(vm "sudo journalctl -b --no-pager | grep -c 'main thread was hanging' || true" | tail -n1)"
    say "${LOOPS} loops: hang lines $(( after - before ))"
    vm "sudo journalctl -b --no-pager -o short-iso-precise | gzip -c" >"${OUT}/journal.txt.gz" || true
    vm "sudo tar -C /var/tmp -czf - stall-probe" >"${OUT}/probe.tar.gz" || true
    say "done"
}

main "$@"
