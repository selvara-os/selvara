#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Cross-verification by the widgets agent (OpenGhost 3) of the Quick Look /
# Displays / Island branch (Nightly 3, 22 Nov, second round): the Island's
# expanded view, Quick Look out of Files, the icon size of Files, the drive
# bar of the Files sidebar, and the Displays page — each opened with real
# input on a VM of its own, photographed in the dark and the light theme, with
# the accessibility tree kept beside the picture.
#
# Order matters: Files and the Island first, Settings last. In the first round
# the screen went black after the Settings window was closed (see
# tests/vm/diag-black.sh and out/black-screen-note.md), so nothing that has to
# be photographed comes after it.
#
# Items: island (Block 6 item 9), quicklook (Block 1 item 7, rebuilt in 12),
# fileszoom (item 12 addendum Z), diskbar (item 8), displays (Block 7 item 13).
# Evidence: V_OUT/<item>/<name>.png and .txt.
#
# Usage:
#   V_DIR=/scratch V_BASE=/base V_DEBS=/debs V_OUT=<worktree>/out/verify \
#     tests/vm/verify-others.sh
# shellcheck disable=SC2016,SC2317
set -uo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${V_DIR:?V_DIR: the scratch folder}"
BASE_DIR="${V_BASE:?V_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${V_DEBS:?V_DEBS: folder with the built packages of the other agent}"
OUT="${V_OUT:-${REPO_ROOT}/out/verify}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${DEVVM_SH:-${MAIN_ROOT}/../selvara-worktrees/n3-og/build/devvm/devvm.sh}"
OWN="${DISTRO_ID}"
install -d "${LOG}"
for item in quicklook fileszoom displays island diskbar; do install -d "${OUT}/${item}"; done

vm() { timeout "${VM_TIMEOUT:-900}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" key shift >/dev/null 2>&1; sleep 0.5; "${DEVVM}" screenshot "${OUT}/$1.png" >/dev/null 2>&1 || true; }
names() { session "python3 -I /tmp/widget-press.py --dump" > "${OUT}/$1.txt" 2>&1; }
stop() {
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 30); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
}
trap stop EXIT
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() { for _ in $(seq 60); do vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }
click_at() { "${DEVVM}" pointer "$1" "$2" >/dev/null 2>&1; sleep 0.6; "${DEVVM}" click "${3:-left}" >/dev/null 2>&1; sleep 1.5; }
key() { "${DEVVM}" key "$1" >/dev/null 2>&1; sleep 0.4; }
keys() { local k; for k in "$@"; do key "$k"; done; }

rm -rf "${DIR}/vm"
install -d "${DIR}/vm"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*

"${DEVVM}" start || die "the VM did not start"
wait_ssh || die "no SSH"
wait_session || die "no session"

vm "mkdir -p /tmp/vdebs"
for deb in "${DEBS}"/*.deb; do
    "${DEVVM}" ssh "cat > /tmp/vdebs/$(basename "${deb}")" < "${deb}"
done
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q /tmp/vdebs/*.deb" > "${LOG}/install.txt" 2>&1
tail -n 4 "${LOG}/install.txt"
vm "dpkg-query -W ${OWN}-shell ${OWN}-settings dolphin ${OWN}-quicklook 2>&1" | tee "${LOG}/installed.txt"

vm "sudo systemctl reboot" >/dev/null 2>&1
sleep 25
wait_ssh && wait_session || die "the session did not come back"
sleep 20
"${DEVVM}" ssh "cat > /tmp/widget-press.py" < "${HERE}/widget-press.py"
vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
vm "pkill -f /usr/bin/${OWN}-settings" >/dev/null 2>&1
# The screen and the lock time out by themselves (PowerDevil re-arms its
# "screen off when locked" timer, 60 s): pictures taken later came out black in
# the first round. Keep the session awake for the length of this run.
vm "kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false; kwriteconfig6 --file kscreenlockerrc --group Daemon --key Timeout 0" >/dev/null 2>&1
vm "kwriteconfig6 --file powermanagementprofilesrc --group AC --group DPMSControl --key idleTime 0" >/dev/null 2>&1
vm "kwriteconfig6 --file powermanagementprofilesrc --group AC --group SuspendSession --key idleTime 0" >/dev/null 2>&1
session "systemctl --user stop powerdevil" >/dev/null 2>&1
session "dbus-send --session --type=method_call --dest=org.kde.screensaver /ScreenSaver org.freedesktop.ScreenSaver.Inhibit string:'verify' string:'cross-verification'" >/dev/null 2>&1
sleep 3
shot island/desktop

# --- Island, expanded (Block 6 item 9) ---------------------------------
# Nothing plays in a bare VM, so a stand-in player takes a name on the session
# bus and answers MPRIS: the Island then has a track to show.
"${DEVVM}" ssh "cat > /tmp/mpris-fake.py" < "${HERE}/mpris-fake.py"
session "nohup python3 -I /tmp/mpris-fake.py \"Prova dell'Isola\" SelvaraOS >/tmp/mpris.log 2>&1 &" >/dev/null 2>&1
sleep 6
shot island/playing
click_at 960 35
sleep 4
shot island/open
names island/tree
key esc
sleep 2
shot island/closed

# --- Files: Quick Look, icon size, the drive bar (items 7, 12 Z, 8) ----
session "mkdir -p \$HOME/ql-test && printf 'Quick Look\n' > \$HOME/ql-test/nota.txt" >/dev/null 2>&1
session "nohup dolphin \$HOME/ql-test >/tmp/files.log 2>&1 &" >/dev/null 2>&1
sleep 22
shot fileszoom/start
names quicklook/tree-files
# The folder holds one file: the first icon of the view is it.
click_at 910 345
sleep 2
shot quicklook/folder
# The icon size (item Z): Ctrl and plus twice, then minus.
keys ctrl-plus ctrl-plus ctrl-plus
sleep 2
shot fileszoom/zoomed-in
keys ctrl-minus
sleep 2
shot fileszoom/zoomed-out
# The first item selected, then Space for Quick Look.
click_at 200 200
sleep 2
shot quicklook/selected
key spc
sleep 5
shot quicklook/open
names quicklook/tree
key esc
sleep 2
shot quicklook/closed
# Light theme with Files still open, so the drive bar and the preview are in
# both themes.
session "plasma-apply-colorscheme ${DISTRO_NAME}Light" >/dev/null 2>&1
sleep 7
shot fileszoom/light
shot quicklook/light
shot diskbar/light
session "plasma-apply-colorscheme ${DISTRO_NAME}Dark" >/dev/null 2>&1
sleep 5
shot diskbar/sidebar
shot diskbar/dark
vm "pkill -f /usr/bin/dolphin" >/dev/null 2>&1
sleep 3

# --- Settings: the Displays page (Block 7 item 13), last --------------
session "nohup ${OWN}-settings kcm_${OWN}_displays >/tmp/settings.log 2>&1 &" >/dev/null 2>&1
sleep 20
shot displays/dark
names displays/tree
session "plasma-apply-colorscheme ${DISTRO_NAME}Light" >/dev/null 2>&1
sleep 7
shot displays/light
session "plasma-apply-colorscheme ${DISTRO_NAME}Dark" >/dev/null 2>&1
sleep 3
shot displays/after
echo "verification pictures in ${OUT}"
