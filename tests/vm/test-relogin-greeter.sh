#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Logout and login through the login screen (Nightly 4, items 1 and 2).
# Autologin is switched off, so every login goes through SDDM's greeter: the
# password is typed with key presses. Each cycle logs out through
# org.kde.Shutdown (what the shell's Log Out does), waits GAP seconds on the
# login screen, logs in, and records:
#   - the seconds from the Return key to "desktop shown" (item 1: a black
#     screen of 30 s shows as a stall), and whether sddm logged "Session
#     started false";
#   - whether the session is still there WATCH seconds after it started
#     (item 2: "exited with 2" 60 s later ends it);
#   - the processes of the user that are older than the new session
#     (stray processes of the previous one).
# Usage: T_BASE=DIR T_OUT=DIR [T_DEBS=DIR] [T_CYCLES=10] [T_GAPS="4 4 120"] \
#          build/scripts/vm-slot.sh tests/vm/test-relogin-greeter.sh
# T_GAPS are the seconds spent on the login screen, one per cycle in turn.
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

OUT="${T_OUT:?T_OUT: folder for the evidence}"
CYCLES="${T_CYCLES:-10}"
BASE="${T_BASE:?T_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${T_DEBS:-}"
read -r -a GAPS <<< "${T_GAPS:-4 4 10 120}"
WATCH="${T_WATCH:-75}"
DIR="${OUT}/run"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
USERNAME="${ISOTEST_USER:-tester}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" DEVVM_GPU="${DEVVM_GPU:-software}"
install -d "${OUT}/shots"
: > "${OUT}/result.txt"

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u ${USERNAME}) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u ${USERNAME})/bus; $*"; }
result() { printf '%s\n' "$*" | tee -a "${OUT}/result.txt"; }
stop() {
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 30); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${DIR}/vm/disk.qcow2"
}
trap stop EXIT
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
shot() { "${DEVVM}" screenshot "${OUT}/shots/$1.png" >/dev/null 2>&1 || true; }

PASSWORD="$(cat "${DEV_STATE_DIR}/iso-test/user-password" 2>/dev/null)"
[[ -n "${PASSWORD}" ]] || die "no password of the test user"
# Types a string as key presses: letters and digits only.
type_text() {
    local text="$1" i ch key
    for ((i = 0; i < ${#text}; i++)); do
        ch="${text:i:1}"
        case "${ch}" in
            [a-z0-9]) key="${ch}" ;;
            [A-Z]) key="shift-${ch,,}" ;;
            *) die "cannot type '${ch}'" ;;
        esac
        "${DEVVM}" key "${key}" >/dev/null 2>&1
        sleep 0.08
    done
}

port=$((2223 + 10 * (${DEVVM_SLOT:-1} - 1)))
if ss -ltn | grep -q "127.0.0.1:${port} "; then
    trap - EXIT
    echo "slot ${DEVVM_SLOT:-1} busy (port ${port})" >&2
    exit 75
fi
rm -rf "${DIR}/vm"
install -d "${DIR}/vm"
cp --reflink=always "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
if [[ -n "${DEBS}" ]]; then
    vm "mkdir -p /tmp/tdebs"
    for deb in "${DEBS}"/*.deb; do [[ "${deb}" == *dbgsym* ]] && continue; vm "cat > /tmp/tdebs/$(basename "${deb}")" < "${deb}"; done
    vm "sudo dpkg -i --force-depends /tmp/tdebs/*.deb" > "${OUT}/install.txt" 2>&1
fi
# The login screen, not autologin.
vm "grep -rl -i 'Autologin' /etc/sddm.conf /etc/sddm.conf.d 2>/dev/null | xargs -r sudo sed -i 's/^User=.*/User=/; s/^Relogin=.*/Relogin=false/'; sudo grep -rH -i -E '^(User|Session|Relogin)=' /etc/sddm.conf /etc/sddm.conf.d 2>/dev/null" > "${OUT}/autologin-after.txt" 2>&1
vm "sudo systemctl reboot" >/dev/null 2>&1
sleep 30
wait_ssh || die "no SSH after the reboot"
sleep 25
shot 00-login-screen

failures=0
login() {
    # Types the password on the login screen and returns the seconds until the
    # shell says "desktop shown" (or 999), with sddm's verdict.
    local t0 t1 shown="" n
    type_text "${PASSWORD}"
    t0="$(date +%s)"
    "${DEVVM}" key ret >/dev/null 2>&1
    for _ in $(seq 180); do
        shown="$(vm "journalctl -b _UID=\$(id -u ${USERNAME}) -t ${OWN}-shell --since @${t0} -o cat --no-pager 2>/dev/null | grep -c 'desktop shown'" 2>/dev/null | tr -d '\r')"
        [[ "${shown:-0}" -ge 1 ]] && break
        sleep 1
    done
    t1="$(date +%s)"
    n=$((t1 - t0))
    [[ "${shown:-0}" -ge 1 ]] || n=999
    LOGIN_T0="${t0}"
    LOGIN_SECONDS="${n}"
}

for cycle in $(seq 1 "${CYCLES}"); do
    gap="${GAPS[$(( (cycle - 1) % ${#GAPS[@]} ))]}"
    if (( cycle == 1 )); then
        # The first login of the boot.
        login
    else
        session "gdbus call --session --dest org.kde.Shutdown --object-path /Shutdown --method org.kde.Shutdown.logout" >/dev/null 2>&1
        # Which user processes outlive the logout: those still there after 5 s.
        sleep 5
        vm "ps -u ${USERNAME} -o pid=,etimes=,comm= | sort -n" > "${OUT}/leftover-c${cycle}.txt" 2>&1
        sleep "${gap}"
        shot "c${cycle}-login-screen"
        login
    fi
    # Stray processes: older than the new session's start.
    stray="$(vm "ps -u ${USERNAME} -o pid=,etimes=,comm= | awk -v t=$(( $(date +%s) - LOGIN_T0 + 5 )) '\$2 > t {print}' | wc -l" 2>/dev/null | tr -d '\r')"
    verdict="$(vm "sudo journalctl -b -u sddm --since @${LOGIN_T0} -o cat --no-pager | grep -E 'Session started|exited with' | tr '\n' ';'" 2>/dev/null | tr -d '\r')"
    shot "c${cycle}-desktop"
    sleep "${WATCH}"
    alive="$(vm "pgrep -u ${USERNAME} -c -f '^/usr/bin/${OWN}-shell( |\$)'" 2>/dev/null | tr -d '\r')"
    verdict2="$(vm "sudo journalctl -b -u sddm --since @${LOGIN_T0} -o cat --no-pager | grep -E 'Session started|exited with' | tr '\n' ';'" 2>/dev/null | tr -d '\r')"
    line="cycle ${cycle} (gap ${gap}s): login ${LOGIN_SECONDS}s, stray ${stray}, shell alive after ${WATCH}s: ${alive:-0}, sddm: ${verdict2:-nothing}"
    if (( LOGIN_SECONDS > 15 )) || [[ "${alive:-0}" -lt 1 ]] || [[ "${verdict2}" == *"started false"* ]] || [[ "${verdict2}" == *"exited with"* ]]; then
        result "FAIL ${line}"
        failures=$((failures + 1))
        shot "c${cycle}-after-watch"
        if [[ "${alive:-0}" -lt 1 ]]; then
            # The login screen is back or the screen is black: log in again.
            sleep 5
            login
        fi
    else
        result "PASS ${line}"
    fi
    : "${verdict}"
done
vm "sudo journalctl -b -u sddm --no-pager" > "${OUT}/journal-sddm.txt" 2>&1
vm "sudo journalctl -b --no-pager" > "${OUT}/journal-boot.txt" 2>&1
result "DONE ${failures} failures in ${CYCLES} cycles"
exit $(( failures > 0 ))
