#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# One sleep and wake-up cycle on a VM that is already running, for soaks
# (Nightly 3, Block 1 item 5): the cycle of tests/vm/test-sleep-cycles.sh
# (sleep through the menu or the user's own logind call inside the desktop
# session, lock screen, wake-up by QMP or the clock alarm, the checks after
# it, the password at the lock screen).
#
# Usage: DEVVM_INSTANCE=uefi DEVVM_VM_DIR=<the soak's vm folder> \
#        DEVVM_SLOT=<its slot> tests/vm/sleep-step.sh N OUT_DIR [SECONDS]
#   N        the cycle number (it picks the mix: odd through the menu, every
#            second with media, every third locked by hand, every fourth
#            woken by the alarm)
#   OUT_DIR  folder for results.txt and cycles/N/ (journal, screens)
#   SECONDS  sleep length (default 60)
# The VM must have tests/smoke/guest.py, tests/vm/lock/fake-mpris.py and a
# tone in /tmp/<id>-sleep (the boot of test-sleep-cycles.sh puts them
# there; this script does it when they are missing). Exit 0 when every
# check of the cycle passed.
set -uo pipefail
n="${1:?cycle number}"
SLP_OUT="${2:?results folder}"
sleep_seconds="${3:-60}"
[[ -n "${DEVVM_VM_DIR:-}" && -S "${DEVVM_VM_DIR}/qmp.sock" ]] || { echo "DEVVM_VM_DIR must be the running VM's folder" >&2; exit 2; }
export SLP_OUT SLP_LONG_MINUTES=0
# shellcheck source=test-sleep-cycles.sh
. "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/test-sleep-cycles.sh"
install -d "${OUT}/cycles"
touch "${RESULTS}"
prepare_guest
CYCLES="${n}"
SLEEP_OVERRIDE="${sleep_seconds}"
passed=0
failed=0
recovered=0
run_cycle "${n}" "$(guest_displays)"
(( failed == 0 && passed == 1 ))
