#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs in a session of a freshly started VM (tests/vm/vm-probe.sh) and prints
# the boot numbers of Nightly 3 Block 2: firmware, loader, kernel and user
# space up to graphical.target (systemd-analyze), the slowest units, and when
# the shell had its first frames on screen ("desktop shown") on the clock of
# the boot, plus the memory in use at that moment.
set -euo pipefail
echo "== systemd-analyze"
systemd-analyze || true
echo "== critical chain"
systemd-analyze critical-chain graphical.target --no-pager || true
echo "== slowest system units"
systemd-analyze blame --no-pager | head -n 15 || true
echo "== slowest user units"
systemd-analyze --user blame --no-pager | head -n 15 || true
echo "== desktop shown (seconds since boot)"
journalctl --user -b -u selvara-shell -o short-monotonic --no-pager | grep -m1 'desktop shown' || echo "no 'desktop shown' line"
echo "== memory"
free -m
