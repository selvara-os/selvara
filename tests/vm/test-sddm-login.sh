#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The login screen's PAM file on an updated system (ADR-0831). On a VM disk
# left by tests/vm/test-stale-lists.sh (T_KEEP=1: updated through Settings
# > Software Update and restarted), in the dark and then the light
# appearance: logout from the system menu, login at the login screen with
# the password, lock with Meta+L, unlock with the password; every login and
# unlock must go through PAM service "sddm" or the lock screen's. Checked
# before: /etc/pam.d/sddm belongs to sddm (dpkg -S) and is the file sddm
# records, no diversion is left. With L_REMOVE=1 then: apt-get remove
# <id>-desktop, restart, login with the password; apt-get install
# <id>-desktop again (from the sources on the disk), restart, login.
#
# Usage: L_DIR=/scratch build/scripts/vm-slot.sh tests/vm/test-sddm-login.sh
#   L_DIR      the folder whose vm/ holds disk.qcow2 and efivars.fd (written)
#   L_REMOVE   1: the removal and the reinstall as well
#   L_SITE     a test site (site.tar.gz) served for the whole run; both of
#              the guest's sources of ours (the release and the nightly
#              one) are pointed at it, as on the public site
# Logs and screens go to $L_DIR/login/; result in $L_DIR/login/result.txt.
# shellcheck disable=SC2016,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${L_DIR:?L_DIR: the folder with vm/disk.qcow2}"
LOG="${DIR}/login"
ID="${DISTRO_ID}"
USER_NAME="${ISOTEST_USER:-tester}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${USER_NAME}"
export DEVVM_MEMORY_MB="${DEVVM_SLOT_MEMORY_MB:-4096}" DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
PASSWORD_FILE="${DEV_STATE_DIR}/iso-test/user-password"
GUEST_DIR="/tmp/${ID}-login"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no ${DIR}/vm/disk.qcow2"
[[ -r "${PASSWORD_FILE}" ]] || die "no user password at ${PASSWORD_FILE}"
rm -rf "${LOG}"
install -d "${LOG}"
START="$(date +%s)"

vm() { timeout 300 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus SMOKE_SHELL_APP='${ID}-shell'; $*"; }
guest() {
    local args=() arg
    for arg in "$@"; do args+=("'${arg}'"); done
    session "python3 -I ${GUEST_DIR}/guest.py ${args[*]}"
}
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 12
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
cleanup() { "${DEVVM}" stop >/dev/null 2>&1 || true; }
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    cleanup
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap cleanup EXIT

wait_ssh() { for _ in $(seq 120); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_down() { for _ in $(seq 150); do vm true 2>/dev/null || return 0; sleep 2; done; return 1; }
push_helpers() {
    vm "rm -rf ${GUEST_DIR} && mkdir -p ${GUEST_DIR}" && vm "cat > ${GUEST_DIR}/guest.py" < "${REPO_ROOT}/tests/smoke/guest.py"
}
# The user's graphical session on the seat (not an SSH login, not closing).
session_id() {
    vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3 == \"${USER_NAME}\" { print \$1 }'); do
            [ \"\$(loginctl show-session \$s -p Remote --value)\" = no ] || continue
            case \"\$(loginctl show-session \$s -p Type --value)/\$(loginctl show-session \$s -p State --value)\" in
                wayland/closing|x11/closing) ;;
                wayland/*|x11/*) echo \$s ;;
            esac
        done" 2>/dev/null | tail -n 1
}
shell_up() { session "systemctl --user is-active --quiet ${ID}-shell.service" >/dev/null 2>&1 && guest enable >/dev/null 2>&1; }
wait_desktop() {
    local limit="${1:-300}" waited=0
    until [[ -n "$(session_id)" ]] && shell_up; do
        sleep 5
        waited=$((waited + 5))
        (( waited < limit )) || return 1
    done
}
wait_graphical() { # any graphical session of the user (no shell needed)
    local waited=0
    until [[ -n "$(session_id)" ]]; do sleep 3; waited=$((waited + 3)); (( waited < 180 )) || return 1; done
}
type_password() {
    local password char i
    password="$(cat "${PASSWORD_FILE}")"
    for ((i = 0; i < ${#password}; i++)); do
        char="${password:i:1}"
        "${DEVVM}" key "${char}"
        sleep 0.15
    done
    sleep 0.3
    "${DEVVM}" key ret
}
wait_gone() {
    local sid="$1" waited=0 state
    while :; do
        state="$(vm "loginctl show-session ${sid} -p State --value 2>/dev/null" | tail -n 1)"
        [[ -z "${state}" || "${state}" == closing ]] && [[ -z "$(session_id)" ]] && return 0
        sleep 2
        waited=$((waited + 2))
        (( waited < 90 )) || return 1
    done
}
locked() { vm "loginctl show-session $1 -p LockedHint --value" 2>/dev/null | tail -n 1; }
wait_locked() {
    local i
    for ((i = 0; i < 20; i++)); do [[ "$(locked "$1")" == "$2" ]] && return 0; sleep 1; done
    return 1
}
since() { vm "date '+%Y-%m-%d %H:%M:%S'"; }
# PAM said the password was right for the service, since $2.
pam_ok() { vm "sudo journalctl --no-pager -o cat --since '$2' | grep -E 'pam_unix\\($1:(session|auth)\\)' | grep -v -i 'failure' | tail -n 3" | grep -q .; }

pam_file_is_sddms() {
    vm "dpkg -S /etc/pam.d/sddm; dpkg-divert --list | grep -i pam || echo 'no pam diversion'
        dpkg-query -W -f='\${Version}\n' sddm ${ID}-desktop
        sudo md5sum /etc/pam.d/sddm; dpkg-query -W -f='\${Conffiles}\n' sddm | grep ' /etc/pam.d/sddm '
        ls -l /etc/pam.d/ | grep sddm"
    [[ "$(vm "dpkg -S /etc/pam.d/sddm" | tr -d '\r')" == "sddm: /etc/pam.d/sddm" ]] || { echo "not sddm's"; return 1; }
    [[ -z "$(vm "dpkg-divert --list /etc/pam.d/sddm")" ]] || { echo "a diversion is left"; return 1; }
    vm '[ "$(md5sum < /etc/pam.d/sddm | cut -d" " -f1)" = "$(dpkg-query -W -f="\${Conffiles}\n" sddm | awk "\$1 == \"/etc/pam.d/sddm\" { print \$2 }")" ]' || { echo "not the file sddm records"; return 1; }
    vm 'grep -q pam_faillock /etc/pam.d/sddm && grep -q nodelay /etc/pam.d/sddm' || { echo "not the login screen file of ADR-0263"; return 1; }
    ! vm 'ls /etc/pam.d | grep -q -E "^sddm\.(sddm|dpkg-)"' || { echo "leftover files"; return 1; }
}

# round TAG: logout, login with the password, lock, unlock.
round() {
    local tag="$1" sid t
    sid="$(session_id)"
    [[ -n "${sid}" ]] || { results+=("FAIL ${tag}-logout"); echo "FAIL ${tag}-logout: no session"; return; }
    guest press "Top Bar/${DISTRO_NAME} menu" > "${LOG}/${tag}-menu.txt" 2>&1 &&
        guest showing "System Menu/Log Out…" >> "${LOG}/${tag}-menu.txt" 2>&1 &&
        guest press "System Menu/Log Out…" >> "${LOG}/${tag}-menu.txt" 2>&1 &&
        guest showing "Log out now?" >> "${LOG}/${tag}-menu.txt" 2>&1 &&
        guest press "Log out now?/Log Out" >> "${LOG}/${tag}-menu.txt" 2>&1
    check "${tag}-logout" wait_gone "${sid}"
    sleep 12
    shot "${tag}-login-screen"
    t="$(since)"
    type_password
    check "${tag}-login" wait_desktop 180
    check "${tag}-login-through-pam-sddm" pam_ok sddm "${t}"
    sleep 8
    # The Welcome may open at a login (its own item): it is closed so that
    # the photo shows the desktop.
    session "pkill -x ${ID}-welcome || true" > /dev/null 2>&1 || true
    sleep 3
    shot "${tag}-desktop"
    sid="$(session_id)"
    "${DEVVM}" key meta_l-l
    check "${tag}-lock" wait_locked "${sid}" yes
    sleep 3
    shot "${tag}-locked"
    t="$(since)"
    "${DEVVM}" key shift
    sleep 1.5
    type_password
    check "${tag}-unlock" wait_locked "${sid}" no
    sleep 3
    shot "${tag}-unlocked"
}

SERVER=0
if [[ -n "${L_SITE:-}" ]]; then
    rm -rf "${DIR}/www-login"
    install -d "${DIR}/www-login"
    tar -xzf "${L_SITE}" -C "${DIR}/www-login"
    python3 -I -m http.server "$((8670 + ${DEVVM_SLOT:-1}))" --bind 127.0.0.1 --directory "${DIR}/www-login" > "${LOG}/http.log" 2>&1 &
    SERVER=$!
fi
cleanup() { "${DEVVM}" stop >/dev/null 2>&1 || true; kill "${SERVER}" 2>/dev/null || true; }
"${DEVVM}" start > "${LOG}/start.txt" 2>&1
check boot wait_ssh
push_helpers
check session wait_desktop 300
if [[ "${results[*]}" == *FAIL* ]]; then finish; fi
if [[ -n "${L_SITE:-}" ]]; then
    url="http://10.0.2.2:$((8670 + ${DEVVM_SLOT:-1}))/"
    vm "sudo sed -i -e 's#^URIs: .*#URIs: ${url}#' -e '/^Enabled: no\$/d' /etc/apt/sources.list.d/${ID}.sources /etc/apt/sources.list.d/${ID}-nightly.sources
        cat /etc/apt/sources.list.d/${ID}.sources /etc/apt/sources.list.d/${ID}-nightly.sources; sudo apt-get update -q" > "${LOG}/sources.txt" 2>&1
fi
session "kwriteconfig6 --file ${ID}rc --group Welcome --key Finished true; pkill -x ${ID}-welcome || true; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" > /dev/null 2>&1 || true
vm "grep ^VERSION= /etc/os-release; dpkg-query -W '${ID}-*' sddm kwin-wayland" > "${LOG}/versions.txt" 2>&1
check pam-file-is-sddms pam_file_is_sddms

session "plasma-apply-colorscheme ${DISTRO_NAME}Dark" > /dev/null 2>&1 || true
sleep 4
round dark
session "plasma-apply-colorscheme ${DISTRO_NAME}Light" > /dev/null 2>&1 || true
sleep 4
shot light-desktop-before
round light
session "plasma-apply-colorscheme ${DISTRO_NAME}Dark" > /dev/null 2>&1 || true

# PAM service "sddm" accepts the user's password (pamtester, from Debian).
pam_auth() {
    vm "command -v pamtester >/dev/null || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q pamtester >/dev/null" || return 1
    vm "sudo pamtester sddm ${USER_NAME} authenticate" < "${PASSWORD_FILE}"
}

if [[ "${L_REMOVE:-0}" == 1 ]]; then
    check pam-auth-before-remove pam_auth
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get remove -y ${ID}-desktop 2>&1 | tee /var/tmp/${ID}-removed.txt" > "${LOG}/remove.txt" 2>&1
    check remove-kept-key vm "dpkg -s ${ID}-apt-source | grep -q '^Status: install ok installed' && test -e /usr/share/keyrings/${ID}-archive-keyring.pgp"
    check remove-desktop vm "! dpkg -s ${ID}-desktop 2>/dev/null | grep -q '^Status: install ok installed'"
    check remove-kept-pam pam_file_is_sddms
    vm "grep -E ' (remove|purge) ' /var/log/dpkg.log | tail -n 20" > "${LOG}/remove-dpkg-log.txt" 2>&1
    t="$(since)"
    (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" > /dev/null 2>&1 &)
    wait_down
    check remove-boot wait_ssh
    sleep 25
    shot removed-login-screen
    # Automatic login may still be configured by the installer; if the
    # login screen waits, the password is typed.
    if [[ -z "$(session_id)" ]]; then type_password; fi
    check removed-pam-auth pam_auth
    vm "ls /usr/share/wayland-sessions /usr/share/xsessions; ls /usr/lib/sddm/sddm.conf.d" > "${LOG}/removed-sessions.txt" 2>&1
    check removed-plasma-session-listed vm "test -e /usr/share/wayland-sessions/plasma.desktop && ! test -e /usr/lib/sddm/sddm.conf.d/20-${ID}-sessions.conf"
    check removed-login wait_graphical
    check removed-login-through-pam-sddm pam_ok 'sddm(-autologin)?' "${t}"
    sleep 15
    shot removed-after-password
    vm "ls /usr/share/wayland-sessions /usr/share/xsessions; sudo journalctl -b --no-pager -o short-iso | grep -iE 'sddm|pam_' | tail -n 60" > "${LOG}/removed-journal.txt" 2>&1
    vm "sudo apt-get update -q" > "${LOG}/reinstall-update.txt" 2>&1
    vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y ${ID}-desktop" > "${LOG}/reinstall.txt" 2>&1
    check reinstall-desktop vm "dpkg -s ${ID}-desktop | grep -q '^Status: install ok installed'"
    check reinstall-pam pam_file_is_sddms
    (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" > /dev/null 2>&1 &)
    wait_down
    check reinstall-boot wait_ssh
    push_helpers
    sleep 25
    if [[ -z "$(session_id)" ]]; then type_password; fi
    check reinstall-session wait_desktop 300
    check reinstall-everything-back vm "dpkg-query -W -f='\${Package} \${Status}\n' \$(grep '^Removing ${ID}' /var/tmp/${ID}-removed.txt 2>/dev/null | awk '{print \$2}' | sed 's/:.*//') | grep -v 'install ok installed' | grep . && exit 1 || exit 0"
    session "pkill -x ${ID}-welcome || true" > /dev/null 2>&1 || true
    round reinstalled
fi
finish
