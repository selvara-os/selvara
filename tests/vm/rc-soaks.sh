#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The release's two soaks in parallel on out/rc/debs: one on a 2 GB VM and one
# on a 4 GB VM, each about four hours of the gate's soak with suspend cycles
# between the rounds, and the memory of each guest sampled every two minutes.
#
#   RC_SOAK_BASE=<clean base folder> tests/vm/rc-soaks.sh
#
# Results: out/rc/soak-2g/ and out/rc/soak-4g/ (the gate's results.txt and
# logs, mem.csv). Exits non-zero when either soak fails.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/../.."
: "${RC_SOAK_BASE:?RC_SOAK_BASE: a folder with a clean base disk.qcow2 and efivars.fd}"

rounds="${SOAK_ROUNDS:-4}"
minutes="${SOAK_ROUND_MINUTES:-55}"
steps=""
for _ in $(seq 1 "${rounds}"); do steps+="soak suspend "; done

soak() { # size out
    GATE_STEPS="${steps}" GATE_SOAK_MINUTES="${minutes}" GATE_SUSPENDS=3 \
    GATE_OUT="$PWD/out/rc/$2" VM_SIZE="$1" RC_SOAK_BASE="${RC_SOAK_BASE}" \
        build/scripts/rc-pipeline.sh soak > "out/rc/$2.log" 2>&1
}
# The gate's VM folder of a slot appears when its VM starts: the newest one
# created after `since`, other than the ones given.
new_vm() { # since skip...
    local since="$1"; shift
    local d
    for _ in $(seq 1 240); do
        for d in out/gate/vm-s*; do
            [[ -S "${d}/qmp.sock" ]] || continue
            [[ " $* " == *" ${d} "* ]] && continue
            (( $(stat -c %Y "${d}/qmp.sock") >= since )) && { echo "${d}"; return 0; }
        done
        sleep 15
    done
    return 1
}

mkdir -p out/rc/soak-2g out/rc/soak-4g
since=$(date +%s)
soak big soak-4g & big=$!
d4="$(new_vm "${since}")" || { echo "the 4 GB VM did not start" >&2; exit 1; }
tests/vm/soak-mem.sh "$PWD/${d4}" "${d4##*-s}" out/rc/soak-4g/mem.csv "${SOAK_MEM_EVERY:-120}" &
since=$(date +%s)
soak small soak-2g & small=$!
d2="$(new_vm "${since}" "${d4}")" || { echo "the 2 GB VM did not start" >&2; exit 1; }
tests/vm/soak-mem.sh "$PWD/${d2}" "${d2##*-s}" out/rc/soak-2g/mem.csv "${SOAK_MEM_EVERY:-120}" &

status=0
wait "${big}" || status=1
wait "${small}" || status=1
wait || true
echo "4 GB: $(grep -c '^FAIL' out/rc/soak-4g/*/results.txt 2>/dev/null || echo '?') FAIL lines; 2 GB: $(grep -c '^FAIL' out/rc/soak-2g/*/results.txt 2>/dev/null || echo '?') FAIL lines"
exit "${status}"
