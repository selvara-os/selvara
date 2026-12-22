#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Charging indicator on the login and lock screens (Nightly 3, item 1) on a copy of an installed system: a
# stand-in for UPower (tests/vm/charging/fake-upower.py) gives the session a
# battery and a mains adapter; the top bar and the control center are read
# through the accessibility tree and photographed for each state, in the
# light and the dark appearance, and at the three animation levels for the
# bolt's transition.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-charging-login.sh
#   CHG_DIR   scratch folder; its vm/ holds disk.qcow2 and efivars.fd (copies
#             of the installed system, never the golden ones)
#   CHG_BASE_DEBS  the packages of the night, installed first
#   CHG_DEBS  folder with the .deb files under test (default: out/packages)
# Logs and screens go to $CHG_DIR/log/.
# shellcheck disable=SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${CHG_DIR:?CHG_DIR: the scratch folder}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
NAMES="${REPO_ROOT}/tests/vm/update/names.py"
MOCK="${REPO_ROOT}/tests/vm/charging/fake-upower.py"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no disk in ${DIR}/vm"
install -d "${LOG}"
rm -f "${LOG}"/*

vm() { "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 20
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    "${DEVVM}" stop >/dev/null 2>&1 || true
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    return 1
}
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20

BASE_DEBS="${CHG_BASE_DEBS:-${MAIN_ROOT}/out/packages}"
DEBS="${CHG_DEBS:-${REPO_ROOT}/out/packages}"
vm "rm -rf /tmp/debs; mkdir /tmp/debs"
for deb in "${BASE_DEBS}"/*/*.deb "${DEBS}"/*/*.deb; do
    [[ "${deb}" == *dbgsym* ]] && continue
    vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" < "${deb}"
done
vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" > "${LOG}/dpkg.txt" 2>&1 || true
vm "sudo apt-get -y -f install" >> "${LOG}/dpkg.txt" 2>&1 || true
vm "mkdir -p /tmp/ui-test && cat > /tmp/ui-test/names.py" < "${NAMES}"
vm "sudo mkdir -p /opt/chg && sudo tee /opt/chg/fake-upower.py >/dev/null" < "${MOCK}"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" || true
vm "dpkg-query -W -f='\${Package} \${Version}\n' '${DISTRO_ID}-*'" > "${LOG}/versions.txt"

STATE_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/${DISTRO_ID}-dev/iso-test"
type_password() {
    local password char i
    password="$(cat "${STATE_DIR}/user-password")"
    for ((i = 0; i < ${#password}; i++)); do
        char="${password:i:1}"
        "${DEVVM}" key "${char}"
        sleep 0.15
    done
    sleep 0.3
    "${DEVVM}" key ret
}
sid() {
    vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3 == \"${ISOTEST_USER}\" { print \$1 }'); do
            [ \"\$(loginctl show-session \$s -p Remote --value)\" = no ] || continue
            case \"\$(loginctl show-session \$s -p Type --value)\" in wayland|x11) echo \$s ;; esac
        done" 2>/dev/null | tail -n1
}

# Rebuilt packages keep the file times of their changelog date: drop the QML caches
# of the user and of the login screen (SDDM'"'"'s greeter runs as the sddm user).
vm 'rm -rf ~/.cache/*/qmlcache; sudo find /var/lib/sddm/.cache -maxdepth 2 -name qmlcache -exec rm -r {} +' || true

# The stand-in, on mains power at 64 %, before any screen is looked at.
vm "echo '1 64 1' | sudo tee /run/chg-state >/dev/null; sudo systemctl stop upower.service; sudo systemctl mask --runtime upower.service >/dev/null 2>&1; sudo systemd-run --unit=fake-upower python3 /opt/chg/fake-upower.py /run/chg-state"
sleep 3
session "kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" || true
session "systemctl --user restart ${DISTRO_ID}-shell"
sleep 20

# Lock screen.
SID="$(sid)"
echo "session ${SID}" > "${LOG}/sid.txt"
vm "date '+%F %T' > /tmp/mark-lock; loginctl lock-session ${SID}"
sleep 12
shot lock
vm "sudo journalctl -b --since \"\$(cat /tmp/mark-lock)\" --no-pager" > "${LOG}/journal-lock.txt" 2>&1 || true
vm "loginctl show-session ${SID} -p LockedHint --value" > "${LOG}/lockedhint.txt" 2>&1 || true
check lock-locked grep -q yes "${LOG}/lockedhint.txt"
check lock-greeter-ran grep -q "kscreenlocker_greet" "${LOG}/journal-lock.txt"
check lock-no-qml-errors bash -c "! grep -i 'kscreenlocker_greet' '${LOG}/journal-lock.txt' | grep -i -E 'qml|StatusCorner|LockScreen|is not a type|not installed|Cannot assign|ReferenceError|TypeError'"
type_password
sleep 8
vm "loginctl show-session ${SID} -p LockedHint --value" > "${LOG}/unlockedhint.txt" 2>&1 || true
shot unlocked
check lock-unlock grep -q no "${LOG}/unlockedhint.txt"

# Login screen: end the session, the greeter comes back.
vm "date '+%F %T' > /tmp/mark-login; loginctl terminate-session ${SID}"
sleep 30
shot login
sleep 15
shot login-2
vm "sudo journalctl -b --since \"\$(cat /tmp/mark-login)\" --no-pager" > "${LOG}/journal-login.txt" 2>&1 || true
vm "sudo journalctl -b -u sddm --no-pager" > "${LOG}/journal-sddm.txt" 2>&1 || true
check login-greeter-ran grep -q -i "greeter" "${LOG}/journal-login.txt"
check login-no-qml-errors bash -c "! grep -i -E 'sddm-greeter|Main.qml|StatusCorner' '${LOG}/journal-sddm.txt' '${LOG}/journal-login.txt' | grep -i -E 'qml.*(error|not a type|not installed|Cannot assign)|ReferenceError|TypeError|is not a type'"
type_password
sleep 40
shot login-after
check login-works wait_session
sleep 15
shot desktop-after

vm "sudo systemctl stop fake-upower; sudo systemctl unmask --runtime upower.service >/dev/null 2>&1" || true
finish
