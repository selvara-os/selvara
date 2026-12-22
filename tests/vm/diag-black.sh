#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# What makes the screen black after the Settings window is closed: the exact
# sequence that produced it twice during the cross-verification of the Quick
# Look / Displays / Island branch, with a picture and the state of the session
# between every step.
#
# Usage:
#   B_DIR=/scratch B_BASE=/base B_DEBS=/debs tests/vm/diag-black.sh
# shellcheck disable=SC2016,SC2317
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${B_DIR:?B_DIR: the scratch folder}"
BASE_DIR="${B_BASE:?B_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${B_DEBS:?B_DEBS: a folder with the built packages}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${DEVVM_SH:-${MAIN_ROOT}/../selvara-worktrees/n3-og/build/devvm/devvm.sh}"
OWN="${DISTRO_ID}"
install -d "${LOG}"

vm() { timeout 600 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" key shift >/dev/null 2>&1; sleep 0.5; "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1; }
# The state of the session in one line: is the shell there, is KWin there, is
# the session locked, what did the journal say in the last half minute.
state() {
    { echo "== $1";
      vm "pgrep -a -u ${ISOTEST_USER} -x ${OWN}-shell || echo 'no ${OWN}-shell'";
      vm "pgrep -a -u ${ISOTEST_USER} -x kwin_wayland || echo 'no kwin_wayland'";
      vm "pgrep -a -u ${ISOTEST_USER} -f /usr/bin/${OWN}-files || echo 'no ${OWN}-files'";
      vm "pgrep -a -u ${ISOTEST_USER} -f /usr/bin/${OWN}-settings || echo 'no ${OWN}-settings'";
      vm "loginctl show-user ${ISOTEST_USER} -p State -p LockedHint 2>/dev/null || true";
      vm "journalctl --user -b --since '-40 s' --no-pager -o cat 2>/dev/null | tail -n 12 || true";
      echo; } >> "${LOG}/state.txt" 2>&1
}
stop() {
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 30); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
}
trap stop EXIT
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() { for _ in $(seq 60); do vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }

rm -rf "${DIR}/vm"; install -d "${DIR}/vm"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
"${DEVVM}" start || die "no VM"
wait_ssh || die "no ssh"
wait_session || die "no session"
vm "mkdir -p /tmp/bdebs"
for deb in "${DEBS}"/*.deb; do "${DEVVM}" ssh "cat > /tmp/bdebs/$(basename "${deb}")" < "${deb}"; done
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/bdebs/*.deb" > "${LOG}/install.txt" 2>&1
vm "sudo systemctl reboot" >/dev/null 2>&1
sleep 25; wait_ssh && wait_session || die "session did not come back"
sleep 18
vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
"${DEVVM}" ssh "cat > /tmp/widget-press.py" < "${HERE}/widget-press.py"

state "start"
shot 1-start
# 1. Settings, the Displays page, as in the cross-verification run.
session "nohup ${OWN}-settings kcm_${OWN}_displays >/tmp/settings.log 2>&1 &" >/dev/null 2>&1
sleep 20
state "settings open"
shot 2-settings
# 2. The colour scheme call the run made (the real name now).
session "plasma-apply-colorscheme ${DISTRO_NAME}Light >/tmp/scheme.log 2>&1" >/dev/null 2>&1
sleep 6
state "after the colour scheme"
shot 3-after-scheme
# 3. Settings closed the way the run closed it.
vm "pkill -f /usr/bin/${OWN}-settings" >/dev/null 2>&1
sleep 4
state "settings killed"
shot 4-settings-killed
# 4. Files started, the step after which the run's pictures were black.
session "nohup ${OWN}-files >/tmp/files.log 2>&1 &" >/dev/null 2>&1
sleep 22
state "files started"
shot 5-files
session "python3 -I /tmp/widget-press.py --rects" > "${LOG}/rects.txt" 2>&1
# 5. And what it takes to come back.
"${DEVVM}" key esc >/dev/null 2>&1
sleep 2
state "after Escape"
shot 6-after-escape
vm "systemctl --user restart ${OWN}-shell" >/dev/null 2>&1
sleep 8
state "after restarting the shell"
shot 7-shell-restarted
echo "done; pictures and state.txt in ${LOG}"
