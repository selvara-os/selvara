#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# One gate soak on out/rc/debs with the guest's memory sampled every minute:
# the quick check of KWin's and the shell's memory before a release.
#
#   RC_SOAK_BASE=<clean base> tests/vm/mem-soak.sh LABEL [MINUTES] [SIZE]
#
# Results: out/verify3/mem-<LABEL>/ (the gate's results, mem.csv).
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/../.."
: "${RC_SOAK_BASE:?RC_SOAK_BASE}"
label="${1:?LABEL}"; minutes="${2:-30}"; size="${3:-small}"
out="$PWD/out/verify3/mem-${label}"
mkdir -p "${out}"
since=$(date +%s)
GATE_STEPS=soak GATE_SOAK_MINUTES="${minutes}" GATE_OUT="${out}" VM_SIZE="${size}" \
    build/scripts/rc-pipeline.sh soak > "${out}/soak.log" 2>&1 & soak=$!
vm=""
for _ in $(seq 1 480); do
    for d in out/gate/vm-s*; do
        [[ -S "${d}/qmp.sock" ]] && (( $(stat -c %Y "${d}/qmp.sock") >= since )) && { vm="${d}"; break 2; }
    done
    kill -0 "${soak}" 2>/dev/null || break
    sleep 15
done
[[ -n "${vm}" ]] || { echo "no VM started" >&2; wait "${soak}"; exit 1; }
tests/vm/soak-mem.sh "$PWD/${vm}" "${vm##*-s}" "${out}/mem.csv" 60 &
status=0; wait "${soak}" || status=$?
wait || true
exit "${status}"
