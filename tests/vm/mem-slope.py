#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Memory slope of a soak (tests/vm/soak-mem.sh output): least-squares slope
in MB per minute of the shell and of KWin after a warm-up, and PASS when both
are under a limit.

    mem-slope.py MEM_CSV [WARMUP_MIN=15] [LIMIT_MB_PER_MIN=0.5]
"""
import csv
import sys


def slope(points):
    n = len(points)
    mx = sum(x for x, _ in points) / n
    my = sum(y for _, y in points) / n
    sxx = sum((x - mx) ** 2 for x, _ in points)
    return sum((x - mx) * (y - my) for x, y in points) / sxx if sxx else 0.0


def main():
    path = sys.argv[1]
    warmup = float(sys.argv[2]) if len(sys.argv) > 2 else 15.0
    limit = float(sys.argv[3]) if len(sys.argv) > 3 else 0.5
    rows = [r for r in csv.DictReader(open(path)) if float(r["seconds"]) / 60 >= warmup]
    ok = True
    for column, name in (("shell_kb", "shell"), ("kwin_kb", "KWin")):
        points = [(float(r["seconds"]) / 60, float(r[column]) / 1024) for r in rows if float(r[column]) > 0]
        if len(points) < 10:
            print(f"FAIL {name}: only {len(points)} samples after {warmup:g} min")
            ok = False
            continue
        s = slope(points)
        verdict = "PASS" if s < limit else "FAIL"
        ok = ok and s < limit
        print(f"{verdict} {name}: {s:+.2f} MB/min over {points[0][0]:.0f}-{points[-1][0]:.0f} min "
              f"({len(points)} samples, {points[0][1]:.0f} -> {points[-1][1]:.0f} MB, limit {limit:g})")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
