#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Read-only trace of a logout and login (Nightly 4, items 1 and 2: a black
# screen of 30 s after a quick logout and login). It writes to standard
# output, which the transient unit that runs it sends to a file:
#   P  every 200 ms: the login processes (sddm-helper, the session
#      starter, KWin, the greeter), their state and the kernel function they
#      sleep in (wchan); a process in uninterruptible sleep is always shown
#   S  every second: the kernel stack of those processes (root only)
#   V  every 200 ms: the active virtual terminal
#   L  every second: the sessions of logind
#   K  the kernel messages, with time (dmesg --follow)
#   J  the journal of sddm and logind, with time
# It changes nothing: it reads /proc, /sys, dmesg and the journal.
#
# Run it as a transient unit that ends by itself (see out/n4-vt-trace.md):
#   sudo systemd-run --unit=n4-vt-trace --collect --property=RuntimeMaxSec=600 \
#     --property=StandardOutput=append:/var/tmp/n4-vt-trace.log \
#     --property=StandardError=append:/var/tmp/n4-vt-trace.log \
#     /bin/bash THIS_FILE
set -uo pipefail

MATCH='sddm-helper|sddm-greeter|startplasma|plasma-dbus-run|kwin_wayland|plasma_session|ksplashqml|Xwayland'
now() { date +%s.%N; }

echo "H $(now) start: kernel $(uname -r), tainted $(cat /proc/sys/kernel/tainted), cmdline: $(cat /proc/cmdline)"
echo "H $(now) nvidia: $(cat /proc/driver/nvidia/version 2>/dev/null | head -n 1)"
echo "H $(now) vt: $(cat /sys/class/tty/tty0/active 2>/dev/null)"

# The kernel and the journal follow along; the unit's control group ends them.
dmesg --follow --time-format iso 2>&1 | sed -u 's/^/K /' &
journalctl -f -o short-precise -n 0 -u sddm -u systemd-logind --no-pager 2>&1 | sed -u 's/^/J /' &

snapshot_processes() {
    local stamp="$1" pid stat state wchan comm
    # shellcheck disable=SC2009
    for pid in $(pgrep -f "${MATCH}" 2>/dev/null) $(ps -eo pid=,stat= 2>/dev/null | awk '$2 ~ /^D/ {print $1}'); do
        [[ -r "/proc/${pid}/stat" ]] || continue
        read -r stat < "/proc/${pid}/stat" 2>/dev/null || continue
        comm="${stat#*(}"; comm="${comm%%)*}"
        state="${stat##*) }"; state="${state%% *}"
        wchan="$(cat "/proc/${pid}/wchan" 2>/dev/null)"
        echo "P ${stamp} ${pid} ${comm} ${state} ${wchan:--}"
    done
}
snapshot_stacks() {
    local stamp="$1" pid
    for pid in $(pgrep -f "${MATCH}" 2>/dev/null) $(ps -eo pid=,stat= 2>/dev/null | awk '$2 ~ /^D/ {print $1}'); do
        [[ -r "/proc/${pid}/stack" ]] || continue
        echo "S ${stamp} ${pid} $(tr -d '\0' < "/proc/${pid}/comm" 2>/dev/null): $(tr '\n' '|' < "/proc/${pid}/stack" 2>/dev/null)"
    done
}

tick=0
last_vt=""
while true; do
    stamp="$(now)"
    snapshot_processes "${stamp}"
    vt="$(cat /sys/class/tty/tty0/active 2>/dev/null)"
    if [[ "${vt}" != "${last_vt}" ]]; then
        echo "V ${stamp} ${vt}"
        last_vt="${vt}"
    fi
    if (( tick % 5 == 0 )); then
        snapshot_stacks "${stamp}"
        echo "L ${stamp} $(loginctl list-sessions --no-legend 2>/dev/null | tr -s ' ' | tr '\n' ';')"
    fi
    tick=$((tick + 1))
    sleep 0.2
done
