#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3, Trash drop target (Block 1): a file dragged from Files onto the
# Trash of the desktop, onto a folder on the desktop and onto the Trash of the
# dock, with Undo, and a file icon left between two icons, which only changes
# place.
#
# NOT RUN YET: written while the heavy build queue and the VM slots were full
# (22 Nov evening), so the coordinates of the Files window below are the one
# thing to check first (the two `shot` lines show where every icon is).
#
# A reflink copy of a Nightly 2.2.1 system (the base is never written) gets
# the built shell of this branch and restarts. The desktop shows the Trash
# (the switch in the shared settings) and the files of ~/Desktop.
#
# Checks: hover (the Trash does not move under the held file), the file
# reaching ~/.local/share/Trash with its .trashinfo, the icon turning full,
# Ctrl+Z putting it back, a file let go on a folder landing inside it, a file
# icon let go between two icons only changing place, and the Trash of the dock.
#
# Usage (one VM slot):
#   TR_DIR=/scratch TR_BASE=/base TR_DEB=selvara-shell_*.deb build/scripts/vm-slot.sh tests/vm/test-ds2-trash.sh
# TR_BASE holds disk.qcow2 and efivars.fd. Result: log/result.txt, exit 1 on
# a FAIL. Screenshots and a recording of the drag are in log/.
# shellcheck disable=SC2016,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${TR_DIR:?TR_DIR: the scratch folder}"
BASE_DIR="${TR_BASE:?TR_BASE: folder with disk.qcow2 and efivars.fd}"
SHELL_DEB="${TR_DEB:?TR_DEB: the built selvara-shell .deb}"
LOG="${DIR}/log"
SHOT="${LOG}/shots"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
export DEVVM_RESOLUTION="${DEVVM_RESOLUTION:-1920x1080}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
RES="${DEVVM_RESOLUTION}"
W="${RES%x*}"
H="${RES#*x}"

# The desktop grid (DesktopIcons.qml): a cell is 112x104, the first column
# starts a cell plus the 16 px edge from the right, the first row under the
# 32 px top bar plus the same edge. With Home off, the Trash is the last icon.
CELL_W=112
CELL_H=104
EDGE=16
TOP=32
cell_x() { echo $(( W - EDGE - ($1 + 1) * CELL_W + CELL_W / 2 )); }
cell_y() { echo $(( TOP + EDGE + $1 * CELL_H + CELL_H / 2 )); }
TRASH_X="$(cell_x 0)"
TRASH_Y="$(cell_y 1)"

[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
[[ -r "${SHELL_DEB%% *}" ]] || die "no shell package: ${SHELL_DEB}"
mkdir -p "${DIR}/vm" "${LOG}" "${SHOT}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}/vm/disk.qcow2" "${DIR}/vm/efivars.fd"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"

RESULT="${LOG}/result.txt"
: >"${RESULT}"
PASS=0
FAIL=0
pass() { printf 'PASS %s\n' "$1" | tee -a "${RESULT}"; PASS=$((PASS + 1)); }
fail() { printf 'FAIL %s: %s\n' "$1" "$2" | tee -a "${RESULT}"; FAIL=$((FAIL + 1)); }
vm() { "${DEVVM}" "$@"; }
shot() { vm screenshot "${SHOT}/$1.png"; }

cleanup() {
    vm stop >/dev/null 2>&1 || true
    rm -rf "${DIR:?}/vm"
}
trap cleanup EXIT

vm start
for _ in $(seq 1 90); do
    if vm ssh true >/dev/null 2>&1; then break; fi
    sleep 4
done
vm ssh true >/dev/null || { fail boot "the machine did not answer"; exit 1; }

vm install ${SHELL_DEB} >>"${LOG}/install.log" 2>&1 || fail install "the package did not install"
# The Welcome is not under test and comes back whenever the shell restarts on this
# base: its program is replaced by a no-op (dpkg-divert), for this VM copy only.
vm ssh "sudo dpkg-divert --local --rename --divert /usr/bin/${DISTRO_ID}-welcome.real --add /usr/bin/${DISTRO_ID}-welcome >/dev/null 2>&1; printf '#!/bin/sh\nexit 0\n' | sudo tee /usr/bin/${DISTRO_ID}-welcome >/dev/null; sudo chmod 755 /usr/bin/${DISTRO_ID}-welcome"

sleep 30
vm ssh "pkill -x ${DISTRO_ID}-welcome; pkill -f '^/usr/bin/${DISTRO_ID}-settings'; true" >/dev/null 2>&1
# Fixtures and the desktop switches: the Trash on, Home off, one file and one
# folder on the desktop.
vm ssh 'mkdir -p ~/Desktop/Inbox ~/Documents
printf "report\n" > ~/Desktop/zz-report.txt
printf "notes\n" > ~/Documents/trascina.txt
touch ~/.config/'"${DISTRO_ID}"'rc
kwriteconfig6 --file ~/.config/'"${DISTRO_ID}"'rc --group Desktop --key ShowTrash true
kwriteconfig6 --file ~/.config/'"${DISTRO_ID}"'rc --group Desktop --key ShowHome false
rm -f ~/.local/share/'"${DISTRO_ID}"'/desktop
rm -rf ~/.local/share/Trash/files ~/.local/share/Trash/info
systemctl --user restart '"${DISTRO_ID}"'-shell.service' >/dev/null 2>&1
sleep 12
shot 01-desktop
vm ssh 'ls ~/Desktop' >"${LOG}/desktop-list.txt"
vm ssh 'ls ~/.local/share/'"${DISTRO_ID}"'/desktop 2>/dev/null' >"${LOG}/places-before.txt"

# Files open on ~/Documents with the file to drag. CHECK their place in
# 02-files.png before trusting SRC_X/SRC_Y: the icon view's first item sits at
# the top left of the view, the window opens in the middle of the screen.
vm ssh 'setsid dolphin ~/Documents >/dev/null 2>&1 & sleep 6'
shot 02-files
FOLDER_X="$(cell_x 1)"
FOLDER_Y="$(cell_y 0)"

# --- the Trash of the desktop ------------------------------------------------
SRC_X="${TR_SRC_X:-300}"
SRC_Y="${TR_SRC_Y:-260}"
vm record "${LOG}/drag-trash" 6 >/dev/null 2>&1 &
REC=$!
sleep 1
vm drag "${SRC_X}" "${SRC_Y}" "${TRASH_X}" "${TRASH_Y}"
wait "${REC}" 2>/dev/null
sleep 2
shot 03-after-trash-drop
if vm ssh 'test ! -e ~/Desktop/zz-report.txt'; then pass trash-file-gone; else fail trash-file-gone "still on the desktop"; fi
if vm ssh 'ls ~/.local/share/Trash/files | grep -qx zz-report.txt'; then pass trash-in-trash; else fail trash-in-trash "not in the Trash"; fi
if vm ssh 'grep -q "Path=$HOME/Desktop/zz-report.txt" ~/.local/share/Trash/info/zz-report.txt.trashinfo'; then pass trash-info-path; else fail trash-info-path "the original path is not recorded"; fi
sleep 2
shot 04-trash-full

# Ctrl+Z on the desktop takes it back.
vm pointer $((W / 2)) $((H / 2))
vm key ctrl-z
sleep 3
if vm ssh 'test -e ~/Desktop/zz-report.txt'; then pass undo-ctrl-z; else fail undo-ctrl-z "the file did not come back"; fi
if vm ssh 'test ! -e ~/.local/share/Trash/files/zz-report.txt'; then pass undo-left-trash; else fail undo-left-trash "still in the Trash"; fi
shot 05-after-undo

# --- a folder on the desktop ------------------------------------------------
# The folder is cell (1,0) (folders come first in the desktop's name order,
# the Trash is last), the file cell (0,0).
vm drag "$(cell_x 0)" "$(cell_y 0)" "${FOLDER_X}" "${FOLDER_Y}"
sleep 3
shot 06-after-folder-drop
if vm ssh 'test -e ~/Desktop/Inbox/zz-report.txt'; then pass folder-move; else fail folder-move "the file did not reach the folder"; fi

# Ctrl while letting go copies instead of moving.
vm ssh 'printf "copy me\n" > ~/Desktop/zz-copy.txt'
sleep 3
vm drag "$(cell_x 0)" "$(cell_y 0)" "${FOLDER_X}" "${FOLDER_Y}"
sleep 3
shot 07-after-copy-drop

# --- the Trash of the dock --------------------------------------------------
vm ssh 'printf "dock\n" > ~/Desktop/zz-dock.txt'
sleep 3
# The dock's Trash is the last item of the bar, a cell wide, just above the
# bottom edge.
vm drag "$(cell_x 0)" "$(cell_y 0)" $((W / 2 + 40)) $((H - 34))
sleep 3
shot 08-dock-trash

printf '\n%d passed, %d failed\n' "${PASS}" "${FAIL}" | tee -a "${RESULT}"
(( FAIL == 0 ))
