#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs a list of checks (tests/vm/harness/items.sh) on one prepared base, at
# most H_PARALLEL (default 3) at a time, each in a slot from vm-slot.sh.
# Usage: H_BASE=<prepared base> rerun.sh OUT_ROOT LIST_FILE
# A line of LIST_FILE: NAME ITEM [VAR=VALUE...]  (VM_SIZE=big for 4 GB,
# H_NO_UP=1 for an item that drives its own VM). Results in OUT_ROOT/NAME/.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(realpath -m "${1:?OUT_ROOT}")"
list="${2:?LIST_FILE}"
: "${H_BASE:?H_BASE}"
# QMP's UNIX sockets live in the work folder: their path must stay under
# 108 bytes, so the default is short and absolute.
export H_BASE H_WORK="${H_WORK:-$(realpath -m "${here}/../../../out/w")}"
mkdir -p "${root}"
one() {
    local name="$1" item="$2"; shift 2
    local out="${root}/${name}"
    rm -rf "${out:?}"; mkdir -p "${out}"
    echo "[$(date +%T)] start ${name}"
    env "$@" "${here}/../../../build/scripts/vm-slot.sh" "${here}/run.sh" "${item}" "${out}" > "${out}/run.log" 2>&1 || true
    echo "[$(date +%T)] end ${name}: $(tail -n1 "${out}/result.txt" 2>/dev/null)"
}
export -f one
export root here
grep -v -E '^\s*(#|$)' "${list}" | xargs -P "${H_PARALLEL:-3}" -L 1 bash -c 'one "$@"' _
python3 -I "${here}/summary.py" "${root}" >/dev/null
