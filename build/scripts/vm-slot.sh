#!/usr/bin/env bash
# Runs a VM test in one of two shared slots (two 4 GB VMs at most on the
# 16 GB host), whatever worktree it comes from. It exports DEVVM_SLOT so that
# devvm.sh gives the VM its own SSH port, VNC display and unit; the test must
# also use its own DEVVM_VM_DIR. Usage: vm-slot.sh CMD [ARG...]
# A number in out/.vm-slots (or VM_SLOTS) raises the count, up to 4; a slot
# above 2 is taken only while the host has more than 4.5 GiB available, so a
# third VM never starves the builds or the other two.
set -euo pipefail
# Shared by every worktree: the out/ of the main checkout.
dir="$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)")/out"
while :; do
    slots="${VM_SLOTS:-$(cat "${dir}/.vm-slots" 2>/dev/null || echo 2)}"
    [[ "${slots}" =~ ^[1-4]$ ]] || slots=2
    for slot in $(seq 1 "${slots}"); do
        if (( slot > 2 )); then
            avail_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
            (( avail_kb > 4718592 )) || continue
        fi
        exec {fd}>"${dir}/.vm-slot-${slot}.lock"
        if flock -n "${fd}"; then
            export DEVVM_SLOT="${slot}"
            # Slot 1 also holds the old single lock, for scripts that still take it.
            if [[ "${slot}" == 1 ]]; then
                exec {old}>"${dir}/.vm.lock"
                flock "${old}"
            fi
            "$@"
            exit $?
        fi
        exec {fd}>&-
    done
    sleep 20
done
