#!/usr/bin/env bash
# Runs a heavy command (a package build) in a shared slot (one by default,
# HEAVY_SLOTS="1 2" for two), so with two test VMs running the host stays out
# of swap; at
# most two heavy jobs run at once on the 16 GB build host, whatever
# worktree they come from. Usage: heavy-slot.sh CMD [ARG...]
set -euo pipefail
# Shared by every worktree: the out/ of the main checkout.
dir="$(dirname "$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --path-format=absolute --git-common-dir)")/out"
mkdir -p "${dir}"
while :; do
    slots="${HEAVY_SLOTS:-1}"
    # A second build only while memory allows it: fewer than two test VMs
    # running and at least 6 GiB available.
    avail_kb=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    if [[ -z "${HEAVY_SLOTS:-}" ]] && (( $(pgrep -c qemu-system || true) < 2 )) && (( avail_kb > 6 * 1024 * 1024 )); then
        slots="1 2"
    fi
    for slot in ${slots}; do
        exec {fd}>"${dir}/.heavy-slot-${slot}.lock"
        if flock -n "${fd}"; then
            "$@"
            exit $?
        fi
        exec {fd}>&-
    done
    sleep 15
done
