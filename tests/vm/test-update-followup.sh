#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The update after a first update from 2.2.x (ADR-0834): on the disk that
# tests/vm/test-stale-lists.sh left (T_KEEP=1), with the same site served,
# Settings > Software Update > Check Now must offer what the old system's pin
# held back (xdg-desktop-portal of our archive) in plain words, and
# installing it must leave the system with that version, with the restart
# the page itself announces and no other.
#
# Usage: F_DIR=<T_DIR of the first run> F_SITE=<site.tar.gz> \
#          build/scripts/vm-slot.sh tests/vm/test-update-followup.sh
#   F_PACKAGE  the package expected (default xdg-desktop-portal)
#   F_VERSION  its version (default: the one the site carries)
# Logs and screens go to $F_DIR/followup/; result in result.txt.
# shellcheck disable=SC2016,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${F_DIR:?F_DIR}"
SITE="${F_SITE:?F_SITE}"
PKG="${F_PACKAGE:-xdg-desktop-portal}"
LOG="${DIR}/followup"
ID="${DISTRO_ID}"
HTTP_PORT=$((8670 + ${DEVVM_SLOT:-1}))
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_MEMORY_MB="${DEVVM_SLOT_MEMORY_MB:-2048}" DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
UPD="${REPO_ROOT}/tests/vm/update"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no ${DIR}/vm/disk.qcow2"
rm -rf "${LOG}" "${DIR}/www-f"
install -d "${LOG}" "${DIR}/www-f"
tar -xzf "${SITE}" -C "${DIR}/www-f"
python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${DIR}/www-f" > "${LOG}/http.log" 2>&1 &
SERVER=$!

vm() { timeout 300 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
press() { session "python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-60}"; }
names() { session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null; }
results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then results+=("PASS ${name}"); echo "PASS ${name}"
    else sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 12; results+=("FAIL ${name}"); echo "FAIL ${name}"; fi
}
cleanup() { "${DEVVM}" stop >/dev/null 2>&1 || true; kill "${SERVER}" 2>/dev/null || true; rm -f "${DIR}/vm/disk.qcow2"; }
trap cleanup EXIT
wait_ssh() { for _ in $(seq 120); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() { for _ in $(seq 80); do vm "pgrep -u ${ISOTEST_USER} -x ${ID}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }
push_helpers() {
    vm "mkdir -p /tmp/ui-test"
    local f
    for f in press.py names.py; do vm "cat > /tmp/ui-test/${f}" < "${UPD}/${f}"; done
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
}
version() { vm "dpkg-query -W -f='\${Version}' ${PKG}"; }
PASSWORD_FILE="${DEV_STATE_DIR}/iso-test/user-password"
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

"${DEVVM}" start > "${LOG}/start.txt" 2>&1
check boot wait_ssh
check session wait_session
sleep 20
push_helpers
session "pkill -x ${ID}-welcome || true" >/dev/null 2>&1 || true
want="${F_VERSION:-$(vm "apt-cache policy ${PKG}" | sed -n 's/^ *Candidate: //p' | tr -d '\r')}"
before="$(version)"
vm "apt-cache policy ${PKG}; grep -A2 'src:${PKG}:any' /etc/apt/preferences.d/${ID}-held-stack.pref" > "${LOG}/policy-before.txt" 2>&1
echo "${PKG}: installed ${before}, the new pin's candidate ${want}" | tee "${LOG}/versions.txt"
check pin-releases-ours test "${want}" != "${before}"

# Opened the way a person does, from the dock's update item: Settings then
# runs as an app of the graphical session, which is what polkit asks the
# password of (an app started over SSH is not part of it).
T0="$(vm "date '+%Y-%m-%d %H:%M:%S'")"
# The dock item opens a small list of what waits; its entry opens the page.
opened_from_dock() {
    press "Security Update" || return 1
    sleep 2
    # The entry is a list item, not a button.
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Settings, Security Update available' 20"
}
opened_from_dock > "${LOG}/press-dock.txt" 2>&1 \
    || session "systemd-run --user --quiet --collect --unit=followup-updates ${ID}-settings kcm_${ID}_updates"
sleep 12
press "Check Now" > "${LOG}/press-check.txt" 2>&1 || true
button=""
for _ in $(seq 60); do
    names > "${LOG}/page-names.txt" || true
    # The buttons' accessible names name the update ("Install Selvara Quick
    # Fix now", "Restart and install ..."), not only their text.
    button="$(sed -n 's/^button\t\(Install .* now\)$/\1/p' "${LOG}/page-names.txt" | head -n 1)"
    [[ -n "${button}" ]] || button="$(sed -n 's/^button\t\(Restart and install .*\)$/\1/p' "${LOG}/page-names.txt" | head -n 1)"
    [[ -z "${button}" ]] || break
    sleep 3
done
shot offered
echo "button: ${button:-none}" | tee -a "${LOG}/versions.txt"
check offered test -n "${button}"
# Plain words on the page: no package jargon (tests/lint/banned-words.txt).
check plain-words bash -c "! grep -v '^button' '${LOG}/page-names.txt' | grep -i -w -E 'package|repository|sudo|daemon|kernel|apt'"
if [[ -n "${button}" ]]; then
    press "${button}" > "${LOG}/press-1.txt" 2>&1
    sleep 3
    shot confirm
    names > "${LOG}/confirm-names.txt" 2>&1 || true
    if grep -q $'^button\tRestart and Update$' "${LOG}/confirm-names.txt"; then press "Restart and Update" > "${LOG}/press-2.txt" 2>&1; fi
    # Installing now is an administrator action: the password is asked
    # (polkit's dialog) and typed as a person would.
    for _ in $(seq 20); do
        names > "${LOG}/auth-names.txt" 2>&1 || true
        if grep -v 'enter the password when asked' "${LOG}/auth-names.txt" | grep -q -i -E 'authentication|password'; then
            shot password-asked
            type_password
            echo "password typed" >> "${LOG}/versions.txt"
            break
        fi
        sleep 2
    done
    if [[ "${button}" == Restart* ]]; then
        for _ in $(seq 120); do vm true 2>/dev/null || break; sleep 3; done
        for _ in $(seq 300); do vm true 2>/dev/null && break; sleep 3; done
        check back wait_session
    else
        # Installed while the session runs: the page says so, no restart.
        for _ in $(seq 100); do
            [[ "$(version)" == "${want}" ]] && break
            sleep 3
        done
        sleep 5
        names > "${LOG}/after-names.txt" 2>&1 || true
        shot after-install
        check no-restart vm "test \$(cut -d. -f1 /proc/uptime) -gt 120"
    fi
fi
at_want() { local v; v="$(version)"; echo "${PKG} ${v}"; [[ "${v}" == "${want}" ]]; }
check installed at_want
# The desktop still works with the new portal: it answers on the session
# bus, and a file chooser opens from the Text Editor (Ctrl+O).
portal_answers() {
    session "gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.DBus.Properties.Get org.freedesktop.portal.FileChooser version" || return 1
    vm "pgrep -a -f xdg-desktop-portal | head -n 3"
}
check portal-answers portal_answers
session "systemd-run --user --quiet --collect --unit=followup-editor ${ID}-text-editor" >/dev/null 2>&1
sleep 8
"${DEVVM}" key ctrl-o
sleep 6
shot file-chooser
names > "${LOG}/file-chooser-names.txt" 2>&1 || true
check file-chooser-opens grep -q -i -E $'^(dialog|frame|file chooser)\t.*(Open|File)' "${LOG}/file-chooser-names.txt"
"${DEVVM}" key esc
check session-still-up wait_session
vm "sudo journalctl --no-pager -o short-iso --since '${T0}' -u polkit.service -u packagekit.service | tail -n 60; sudo journalctl --no-pager -o short-iso --since '${T0}' | grep -i -E 'polkit|authenticat|pkexec' | tail -n 30" > "${LOG}/auth-journal.txt" 2>&1
vm "dpkg-query -W ${PKG} ${ID}-base; cat /var/lib/${ID}/update-result 2>/dev/null; grep -h ' install \| upgrade ' /var/log/dpkg.log | tail -n 10" > "${LOG}/after.txt" 2>&1
printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
[[ "${results[*]}" != *FAIL* ]]
