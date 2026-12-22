#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs one check of tests/vm/harness/items.sh on an overlay of a prepared
# base, in the slot vm-slot.sh gives:
#   H_BASE=<prepared base> H_WORK=<scratch> [DEVVM_GPU=...] [H_MODE=WxH]
#   [H_SCALE=1.5] [DEVVM_SECOND_DISPLAY=1] \
#     build/scripts/vm-slot.sh tests/vm/harness/run.sh ITEM OUT_DIR
# Writes OUT_DIR/result.txt (PASS / FAIL-product / FAIL-test per check, the
# installed versions), harness.log (every click and whether it landed) and
# the screenshots.
set -uo pipefail
ITEM="${1:?ITEM}"
export H_OUT="${2:?OUT_DIR}"
export H_WORK
H_WORK="$(realpath -m "${H_WORK:?H_WORK}")/${ITEM:0:12}-${DEVVM_SLOT:-0}"
# QEMU's monitor sockets go in H_WORK/vm: a UNIX socket path has at most 107 bytes.
(( ${#H_WORK} + 24 <= 107 )) || { echo "run.sh: H_WORK ${H_WORK} is too long for QEMU's sockets" >&2; exit 2; }
mkdir -p "${H_OUT}" "${H_WORK}"
: > "${H_OUT}/result.txt"
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=items.sh
. "${H_HERE}/items.sh"
declare -F "item_${ITEM}" >/dev/null || die "no item ${ITEM}"
echo "ITEM ${ITEM} $(date '+%F %T') slot ${DEVVM_SLOT:-?} gpu ${DEVVM_GPU} mode ${DEVVM_RESOLUTION} scale ${H_SCALE:-1} second-display ${DEVVM_SECOND_DISPLAY:-0}" >> "${H_OUT}/result.txt"
# Items that drive their own VM (an older test script) skip h_up.
if [[ "${H_NO_UP:-0}" != 1 ]]; then
    h_up
else
    trap h_down EXIT
    h_versions_note() {
        echo "package folder: $(cat "${H_BASE}/debs-folder.txt")" >> "${H_OUT}/result.txt"
        grep -E "^${H_OWN}-(base|shell|design)	" "${H_BASE}/manifest.txt" | sed 's/^/base installed: /' >> "${H_OUT}/result.txt"
    }
    h_versions_note
fi
"item_${ITEM}"
H_COMPLETED=1
