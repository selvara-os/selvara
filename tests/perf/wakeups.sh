#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Wakeups per second of every process while the desktop is idle (Nightly 3,
# Block 2 item 9: "nothing of ours wakes the CPU without reason"), measured
# the way powertop counts a process's wakeups: the context switches of all
# its threads (voluntary + involuntary, /proc/PID/task/*/status) over the
# period, divided by its length. Run inside the system (a VM or a real
# computer), with the desktop idle and nothing touched.
#   wakeups.sh [SECONDS]   (default 60) prints a table, ours marked with *
# Exit status 0; the numbers are the result. "Ours" are the processes whose
# name or command starts with selvara.
set -euo pipefail

seconds="${1:-60}"
[[ "${seconds}" =~ ^[0-9]+$ && "${seconds}" -gt 0 ]] || { echo "usage: $0 [SECONDS]" >&2; exit 2; }

# pid<TAB>switches<TAB>name for every process readable now.
snapshot() {
    local dir pid total name
    for dir in /proc/[0-9]*; do
        pid="${dir#/proc/}"
        total="$(cat "${dir}"/task/*/status 2>/dev/null \
            | awk '/^(voluntary|nonvoluntary)_ctxt_switches:/ { n += $2 } END { print n + 0 }' || true)"
        name="$( (tr '\0' ' ' < "${dir}/cmdline") 2>/dev/null | cut -c1-60 || true)"
        [[ -n "${name}" ]] || name="[$(cat "${dir}/comm" 2>/dev/null || echo '?')]"
        printf '%s\t%s\t%s\n' "${pid}" "${total}" "${name}"
    done
}

before="$(mktemp)"
after="$(mktemp)"
trap 'rm -f "${before}" "${after}"' EXIT
snapshot > "${before}"
sleep "${seconds}"
snapshot > "${after}"

printf 'Wakeups per second over %s s (context switches of all threads), highest first\n' "${seconds}"
awk -F'\t' -v secs="${seconds}" '
    NR == FNR { start[$1] = $2; next }
    ($1 in start) {
        rate = ($2 - start[$1]) / secs
        mark = ($3 ~ /^(\/usr\/bin\/|\/usr\/libexec\/)?selvara/) ? "*" : " "
        if (mark == "*") ours += rate
        total += rate
        printf "%9.1f %s %6s  %s\n", rate, mark, $1, $3
    }
    END { printf "TOTAL %.1f/s, ours (*) %.1f/s\n", total, ours > "/dev/stderr" }
' "${before}" "${after}" | sort -rn | head -n 30
