#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Samples the memory of one gate VM while it soaks: RSS of the shell, KWin and
# Settings, MemAvailable and swap in use, every EVERY seconds, until the VM
# goes away.
#
#   tests/vm/soak-mem.sh VM_DIR SLOT OUT_CSV [EVERY]
#
# VM_DIR is the gate's VM folder (GATE_OUT/gate/vm-s<slot>); it may not exist
# yet, the script waits up to 30 minutes for its QMP socket.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/../.."

vm_dir="${1:?VM_DIR}"
slot="${2:?SLOT}"
out_csv="${3:?OUT_CSV}"
every="${4:-120}"
devvm="build/devvm/devvm.sh"
guest() { DEVVM_SLOT="${slot}" DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${vm_dir}" timeout 60 "${devvm}" ssh "$@" 2>/dev/null; }

for _ in $(seq 1 120); do
    [[ -S "${vm_dir}/qmp.sock" ]] && break
    sleep 15
done
[[ -S "${vm_dir}/qmp.sock" ]] || { echo "no VM at ${vm_dir}" >&2; exit 1; }

printf 'epoch,seconds,shell_kb,kwin_kb,settings_kb,available_kb,swap_kb\n' > "${out_csv}"
start=$(date +%s)
while [[ -S "${vm_dir}/qmp.sock" ]]; do
    now=$(date +%s)
    # A guest that is asleep or rebooting does not answer: that sample is
    # skipped, the next one is taken as usual.
    # The script goes with every sample: the soak cleans the guest's /tmp.
    if line="$(guest 'sh -s' < tests/vm/soak-mem-guest.sh)" && [[ -n "${line}" ]]; then
        printf '%s,%s,%s\n' "${now}" "$(( now - start ))" "$(printf '%s' "${line}" | tr ' ' ',')" >> "${out_csv}"
    fi
    sleep "${every}"
done
echo "wrote ${out_csv}" >&2
