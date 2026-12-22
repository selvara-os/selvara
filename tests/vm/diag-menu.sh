#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# A look at the desktop's Add Widget menu: boot the built shell, open the
# menu with a right click and photograph it, then press its group row
# through the accessibility tree and photograph the result. For working out
# where the rows are (tests/vm/test-widgets.sh drives them with real clicks).
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config
DIR="${D_DIR:?D_DIR}"; BASE_DIR="${D_BASE:?D_BASE}"; DEBS="${D_DEBS:?D_DEBS}"
LOG="${DIR}/log"; install -d "${LOG}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${DEVVM_SH:-${MAIN_ROOT}/../selvara-worktrees/n3-og/build/devvm/devvm.sh}"
OWN="${DISTRO_ID}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
vm() { timeout 900 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" key shift >/dev/null 2>&1; sleep 0.4; "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
stop() { vm "sudo systemctl poweroff" >/dev/null 2>&1; for _ in $(seq 30); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done; "${DEVVM}" stop >/dev/null 2>&1; }
trap stop EXIT
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() { for _ in $(seq 60); do vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }

rm -rf "${DIR}/vm"; install -d "${DIR}/vm"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
"${DEVVM}" start || die "no VM"
wait_ssh || die "no ssh"
wait_session || die "no session"
vm "mkdir -p /tmp/wdebs"
for deb in "${DEBS}"/*.deb; do "${DEVVM}" ssh "cat > /tmp/wdebs/$(basename "${deb}")" < "${deb}"; done
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/wdebs/*.deb" > "${LOG}/install.txt" 2>&1
vm "sudo systemctl reboot" >/dev/null 2>&1
sleep 25; wait_ssh && wait_session || die "session did not come back"
sleep 18
"${DEVVM}" ssh "cat > /tmp/widget-press.py" < "${HERE}/widget-press.py"
vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
vm "pkill -f /usr/bin/${OWN}-settings" >/dev/null 2>&1
sleep 3
shot 0-desktop
"${DEVVM}" pointer 1200 640 >/dev/null 2>&1; sleep 0.7; "${DEVVM}" click right >/dev/null 2>&1; sleep 2
shot 1-menu
click() { "${DEVVM}" pointer "$1" "$2" >/dev/null 2>&1; sleep 0.5; "${DEVVM}" click left >/dev/null 2>&1; sleep 1.5; }
# The menu opens at the pointer: device (1200, 640) is logical (800, 427) at scale 1.5.
click 1260 662
shot 2-submenu
click 1260 721
shot 3-child
session "python3 -I /tmp/widget-press.py --dump" > "${LOG}/tree.txt" 2>&1
sleep 1
"${DEVVM}" key esc >/dev/null 2>&1
sleep 1
shot 3-closed
echo "diag done"
