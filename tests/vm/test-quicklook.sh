#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Quick Look inside the window of Files: on an installed system in a VM copy, a
# folder holds a subfolder, a picture, a PDF, a video, a song and a Python
# file. Files opens with the subfolder selected; the space bar opens Quick
# Look, the right arrow moves through the files (a screenshot of each), the
# left arrow moves back, Escape closes it, and Files has selected the file
# Quick Look showed last. Done in dark and light. Quick Look never runs as a
# program of its own, and no new core dump. Files says in its journal when a
# look opens and closes.
#
# Usage: DEVVM_INSTANCE=uefi DEVVM_VM_DIR=<copy> build/scripts/vm-slot.sh \
#          tests/vm/test-quicklook.sh ASSETS OUT
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
ASSETS="${1:?assets folder}"
OUT="${2:?output folder}"
mkdir -p "${OUT}"
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
failures=0
vm() { timeout 120 "${DEVVM}" ssh "$@"; }
shot() { "${DEVVM}" screenshot "${OUT}/$1.png" >/dev/null 2>&1; }
check() {
    if [[ "$2" == "$3" ]]; then log "PASS $1: $2"; else log "FAIL $1: got '$2', expected '$3'"; failures=$((failures + 1)); fi
}
# pgrep -x compares the 15 characters of the process name.
ql_program() { vm "pgrep -c -x ${DISTRO_ID}-quicklo || true" | tr -d '\r\n'; }
# Looks open in the Files of this scheme: opened and not yet closed.
ql_open() {
    vm "journalctl --user -u ql-files-${scheme} --no-pager -o cat \
        | awk '/files.quicklook: opened/ { n = 1 } /files.quicklook: closed/ { n = 0 } END { print n + 0 }'" | tr -d '\r\n'
}

vm "rm -rf ~/ql && mkdir ~/ql"
tar -C "${ASSETS}" -c . | vm "tar -C ~/ql -x"
cores_before="$(vm "coredumpctl list --no-pager 2>/dev/null | grep -c . || true" | tr -d '\r\n')"

for scheme in Dark Light; do
    vm "${SESSION} plasma-apply-colorscheme ${DISTRO_NAME}${scheme}" >/dev/null 2>&1
    sleep 3
    vm "pkill -x dolphin || true"
    sleep 2
    vm "${SESSION} systemd-run --user --quiet --collect --unit=ql-files-${scheme} -E QT_LOGGING_RULES=org.${DISTRO_ID}.files.quicklook.info=true -E QT_FORCE_STDERR_LOGGING=1 dolphin /home/\$(id -un)/ql" >/dev/null
    sleep 12
    # a real click on the first item (the subfolder): it takes the focus and the selection
    "${DEVVM}" pointer 939 342
    sleep 1
    "${DEVVM}" click
    sleep 2
    shot "${scheme}-0-files"
    "${DEVVM}" key spc
    sleep 4
    check "${scheme} quicklook opened on the folder" "$(ql_open)" 1
    check "${scheme} no program of its own" "$(ql_program)" 0
    shot "${scheme}-1-folder"
    n=2
    for name in image pdf video song code; do
        "${DEVVM}" key right
        sleep $([[ ${name} == video ]] && echo 6 || echo 3)
        shot "${scheme}-${n}-${name}"
        n=$((n + 1))
    done
    "${DEVVM}" key left
    sleep 3
    shot "${scheme}-7-back-to-song"
    "${DEVVM}" key esc
    sleep 3
    check "${scheme} escape closed it" "$(ql_open)" 0
    shot "${scheme}-8-files-follows"
    "${DEVVM}" key spc
    sleep 3
    check "${scheme} reopened" "$(ql_open)" 1
    "${DEVVM}" key spc
    sleep 3
    check "${scheme} space closed it" "$(ql_open)" 0
done

vm "journalctl --user -b --no-pager -o cat | grep -i -E 'quicklook|quick look' | tail -n 40" > "${OUT}/quicklook-journal.txt" 2>&1
cores_after="$(vm "coredumpctl list --no-pager 2>/dev/null | grep -c . || true" | tr -d '\r\n')"
check "no new core dump" "${cores_after}" "${cores_before}"
vm "coredumpctl list --no-pager 2>/dev/null | tail -3" >"${OUT}/coredumps.txt" || true
log "failures: ${failures}"
exit "${failures}"
