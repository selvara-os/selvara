#!/bin/sh
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the guest: memory in kB (resident plus swapped out, so that
# swapping does not hide growth) of the shell, KWin and Settings (matched on
# the command line, since process names are cut to 15 characters), then
# MemAvailable and the swap in use, on one line.
rss() {
    pid="$(pgrep -o -f "$1" 2>/dev/null)"
    if [ -n "${pid}" ]; then awk '/^(VmRSS|VmSwap):/ {t += $2} END {print t + 0}' "/proc/${pid}/status"; else echo 0; fi
}
printf '%s %s %s ' "$(rss '^/usr/bin/selvara-shell')" "$(rss '^/usr/bin/kwin_wayland ')" "$(rss '^/usr/bin/selvara-settings')"
awk '/^MemAvailable:/ {printf "%d ", $2}' /proc/meminfo
awk '/^SwapTotal:/ {t=$2} /^SwapFree:/ {f=$2} END {print t-f}' /proc/meminfo
