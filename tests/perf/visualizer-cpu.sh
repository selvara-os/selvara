#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The processor time of the desktop shell over a period (default 60 s), for
# the Audio Visualizer widget. Run it inside the session, once per case
# (small or large widget, music playing or paused), and leave the pointer
# still. 100% is one processor core, as in top.
#
# Usage: visualizer-cpu.sh [SECONDS] [LABEL]
#
# It only reads /proc and the list of PipeWire nodes.
set -euo pipefail

seconds=${1:-60}
label=${2:-measurement}

pid_of() {
    pgrep -u "$(id -u)" -o -f "$1" || true
}

# A command line that starts with the executable, so this script never
# matches itself.
shell_pid=$(pid_of '^([^ ]*/)?[a-z0-9]+-shell( |$)')
if [[ -z $shell_pid ]]; then
    echo "visualizer-cpu: the desktop shell is not running" >&2
    exit 1
fi

declare -A pids=([shell]=$shell_pid)
for name in pipewire pipewire-pulse wireplumber kwin_wayland; do
    pid=$(pgrep -u "$(id -u)" -o -x "$name" || true)
    if [[ -n $pid ]]; then
        pids[$name]=$pid
    fi
done

# User plus system time in clock ticks of a stat file: fields 14 and 15,
# counted after the command name, which may hold spaces.
ticks() {
    local stat
    stat=$(cat "$1" 2>/dev/null) || return 0
    stat=${stat##*) }
    awk '{ print $12 + $13 }' <<<"$stat"
}

thread_ticks() {
    local task
    for task in /proc/"$shell_pid"/task/*; do
        printf '%s %s %s\n' "${task##*/}" "$(ticks "$task/stat")" "$(tr ' ' '_' <"$task/comm" 2>/dev/null || echo gone)"
    done
}

streams() {
    if command -v pw-cli >/dev/null; then
        pw-cli ls Node 2>/dev/null | grep -c 'node.name = ".*-visualizer"' || true
    else
        echo unknown
    fi
}

declare -A before
for name in "${!pids[@]}"; do
    before[$name]=$(ticks "/proc/${pids[$name]}/stat")
done
threads_before=$(thread_ticks)

# Once a second: whether the capture stream exists.
with_stream=0
for ((i = 0; i < seconds; i++)); do
    sleep 1
    count=$(streams)
    if [[ $count != unknown && $count -gt 0 ]]; then
        with_stream=$((with_stream + 1))
    fi
done

threads_after=$(thread_ticks)
hz=$(getconf CLK_TCK)

echo "== $label: ${seconds} s"
echo "shell: pid $shell_pid, $(tr '\0' ' ' <"/proc/$shell_pid/cmdline")"
for name in "${!pids[@]}"; do
    after=$(ticks "/proc/${pids[$name]}/stat")
    awk -v n="$name" -v a="${after:-0}" -v b="${before[$name]}" -v hz="$hz" -v s="$seconds" \
        'BEGIN { printf "%-16s %6.2f %% of one core\n", n, (a - b) * 100 / hz / s }'
done
echo "capture stream present in ${with_stream} of ${seconds} one-second samples"
echo "(the sampling runs pw-cli once a second; its own cost is not in the figures above,"
echo " the little it asks of pipewire is)"
echo "-- shell threads above 0.05 %"
awk -v hz="$hz" -v s="$seconds" '
    NR == FNR { before[$1] = $2; next }
    { use = ($2 - before[$1]) * 100 / hz / s; if (use > 0.05) printf "%-20s %6.2f %%\n", $3, use }
' <(echo "$threads_before") <(echo "$threads_after")
