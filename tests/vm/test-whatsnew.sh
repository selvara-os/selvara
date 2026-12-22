#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The "What's new" screen on a copy of an installed system: a fresh install
# shows nothing, an update from version A to version B shows the screen
# once at the next real login (SDDM restarted), the next login shows
# nothing, Settings > Software Update reopens it, Esc closes it, and a
# broken or missing notes file shows nothing and never blocks the session.
# Pictures in English and Italian, dark and light.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-whatsnew.sh
#   WN_DIR        scratch folder; its vm/ holds disk.qcow2 and efivars.fd
#                 (copies of the installed system, never the golden ones)
#   WN_BASE_DEBS  the packages of the night (default out/packages of the main checkout)
#   WN_A_DEBS     folder with */*.deb of version A (base, welcome, settings)
#   WN_B_DEBS     the same packages, built with a later NIGHTLY_STAMP
# Logs and screens go to $WN_DIR/log/.
# shellcheck disable=SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${WN_DIR:?WN_DIR: the scratch folder}"
LOG="${DIR}/log"
A_DEBS="${WN_A_DEBS:?WN_A_DEBS}"
B_DEBS="${WN_B_DEBS:?WN_B_DEBS}"
BASE_DEBS="${WN_BASE_DEBS:-${MAIN_ROOT}/out/packages}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
PRESS="${REPO_ROOT}/tests/vm/update/press.py"
NAMES="${REPO_ROOT}/tests/vm/update/names.py"
BIN="${DISTRO_ID}-welcome"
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
install_debs() {
    vm "rm -rf /tmp/debs; mkdir /tmp/debs"
    local deb dir
    for dir in "$@"; do
        for deb in "${dir}"/*/*.deb; do
            [[ "${deb}" == *dbgsym* ]] && continue
            vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" < "${deb}"
        done
    done
    vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" >> "${LOG}/dpkg.txt" 2>&1 || true
    vm "sudo apt-get -y -f install" >> "${LOG}/dpkg.txt" 2>&1 || true
}
version_id() { vm ". /etc/os-release; echo \$VERSION_ID"; }
seen() { vm "kreadconfig6 --file ${DISTRO_ID}rc --group WhatsNew --key LastSeenVersion"; }
# The screen's window is the Welcome app process started with --whats-new
# (from Settings) or --whats-new-login (at login). The pattern is anchored
# to the program path and the whole option, so a "timeout" wrapper or a
# longer option does not match.
showing() { vm "pgrep -u ${ISOTEST_USER} -f '^[^ ]*${BIN} --whats-new(-login)?( |\$)'" >/dev/null 2>&1; }
# The window as the accessibility tree shows it.
window_listed() {
    session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null | grep -qi "what.s new"
}
# Nothing shown: no window process and no window in the accessibility tree.
# On failure the processes and a screenshot are kept as evidence.
not_showing() {
    local ok=0
    if showing; then
        echo "window process present"
        ok=1
    fi
    if window_listed; then
        echo "What's new window listed in the accessibility tree"
        ok=1
    fi
    if ((ok != 0)); then
        vm "pgrep -af -- '--whats-new'" || true
        shot "not-showing-$(date +%H%M%S)"
    fi
    return "${ok}"
}
# SDDM logs in automatically only once per boot: after its restart the
# login screen waits for the password, typed as a person would.
type_password() {
    local password char i
    password="$(cat "${DEV_STATE_DIR}/iso-test/user-password")"
    for ((i = 0; i < ${#password}; i++)); do
        char="${password:i:1}"
        "${DEVVM}" key "${char}"
        sleep 0.15
    done
    sleep 0.3
    "${DEVVM}" key ret
}
login() {
    vm "sudo systemctl restart sddm" || true
    sleep 25
    if ! vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1; then
        type_password
    fi
    wait_session
    sleep 30
}
esc() { "${DEVVM}" key esc; sleep 3; }

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20

# The packages of the night, then version A.
: > "${LOG}/dpkg.txt"
install_debs "${BASE_DEBS}" "${A_DEBS}"
vm "systemctl --user daemon-reload; sudo systemctl daemon-reload" || true
vm "mkdir -p /tmp/ui-test && cat > /tmp/ui-test/press.py" < "${PRESS}"
vm "cat > /tmp/ui-test/names.py" < "${NAMES}"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" || true
VER_A="$(version_id)"
printf 'A=%s\n' "${VER_A}" > "${LOG}/versions.txt"
check files vm "test -s /usr/share/${DISTRO_ID}/release-notes/current.json && test -s /usr/share/locale/it/LC_MESSAGES/${DISTRO_ID}-release-notes.mo && test -e /etc/xdg/autostart/${DISTRO_ID}-whatsnew-autostart.desktop"

# A fresh installation: the Welcome app is not finished, nothing is shown,
# the version is recorded.
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished false; kwriteconfig6 --file ${DISTRO_ID}rc --group WhatsNew --key LastSeenVersion --delete"
session "timeout 60 ${BIN} --whats-new-login" > "${LOG}/fresh-run.txt" 2>&1
check fresh-exit test "$?" = 0 || true
check fresh-no-window not_showing
check fresh-recorded test "$(seen)" = "${VER_A}"

# The same version once more, with the Welcome app finished: nothing.
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true"
session "timeout 60 ${BIN} --whats-new-login" > "${LOG}/same-run.txt" 2>&1
check same-version-nothing not_showing

# A broken file, a missing file, an empty one: nothing shown, the process
# ends by itself, the session stays up, a warning is written.
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group WhatsNew --key LastSeenVersion old; echo '{ not json' > /tmp/broken.json; echo '{\"schema\":1}' > /tmp/empty.json"
for notes in /tmp/broken.json /tmp/empty.json /tmp/missing.json; do
    name="$(basename "${notes}" .json)"
    session "timeout 60 ${BIN} --whats-new-login --notes-file ${notes}; echo exit=\$?" > "${LOG}/${name}-run.txt" 2>&1
    check "${name}-exit" grep -q 'exit=0' "${LOG}/${name}-run.txt"
    check "${name}-warning" grep -qi 'release notes' "${LOG}/${name}-run.txt"
    check "${name}-no-window" not_showing
    check "${name}-not-recorded" test "$(seen)" = old
    check "${name}-session-up" vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell"
done

# The update: version B. The next real login shows the screen once.
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group WhatsNew --key LastSeenVersion '${VER_A}'"
install_debs "${B_DEBS}"
vm "systemctl --user daemon-reload; sudo systemctl daemon-reload" || true
VER_B="$(version_id)"
printf 'B=%s\n' "${VER_B}" >> "${LOG}/versions.txt"
check version-changed test "${VER_A}" != "${VER_B}"
login
showing && echo up > "${LOG}/login1-showing.txt"
shot whatsnew-login-en-dark
session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/login1-names.txt" 2>&1 || true
check login1-shows showing
check login1-title grep -q "Nightly" "${LOG}/login1-names.txt"
check login1-recorded test "$(seen)" = "${VER_B}"
esc
check esc-closes not_showing
check esc-session-up vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell"

# The next login: nothing.
login
shot second-login
check login2-nothing not_showing

# Reopened from Settings > Software Update.
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 15
session "NAMES_ALL=1 python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/updates-names.txt" 2>&1 || true
shot settings-updates
check settings-row grep -q "What's new in this version" "${LOG}/updates-names.txt"
session "python3 -I /tmp/ui-test/press.py '*' \"Show what's new in this version\" 20" > "${LOG}/press.txt" 2>&1 || true
sleep 8
check settings-reopens showing
shot whatsnew-settings
esc
check settings-esc-closes not_showing
session "pkill -f ${DISTRO_ID}-settings" || true

# Pictures: English and Italian, dark and light, and the reduced settings.
open_screen() {
    session "systemd-run --user --quiet --collect --setenv=LANGUAGE=$1 --setenv=LANG=$2 --setenv=LC_ALL=$2 ${BIN} --whats-new"
    sleep 8
}
scheme() { session "plasma-apply-colorscheme ${DISTRO_NAME}$1 >/dev/null 2>&1" || true; sleep 3; }
open_screen en en_US.UTF-8; shot whatsnew-en-dark; esc
open_screen it it_IT.UTF-8; shot whatsnew-it-dark
session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/it-names.txt" 2>&1 || true
check italian grep -q "Novità\|Correzioni" "${LOG}/it-names.txt"
esc
scheme Light
open_screen en en_US.UTF-8; shot whatsnew-en-light; esc
open_screen it it_IT.UTF-8; shot whatsnew-it-light; esc
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key ReduceTransparency true; kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel Minimal"
open_screen en en_US.UTF-8; shot whatsnew-en-light-reduced; esc
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key ReduceTransparency false; kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key AnimationLevel Full"
scheme Dark

finish
