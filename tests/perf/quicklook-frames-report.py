#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Summary of one run of tests/perf/quicklook-frames.sh: per phase, how many
frames were drawn, how many of them changed the panel, the time between frames
and the processor time of the main thread per frame (the budget is 5.5 ms),
and, when the Wayland requests were logged, how many of the requests that cost
the compositor work were sent."""
import re
import sys
from collections import OrderedDict

FRAME_MS = 1000 / 60  # the virtual output draws at 60 Hz
BUDGET_CPU_MS = 5.5
LATE_MS = FRAME_MS * 1.5


def pct(values, q):
    if not values:
        return 0.0
    ordered = sorted(values)
    return ordered[min(len(ordered) - 1, int(q * len(ordered)))]


def frames(folder):
    phases = OrderedDict()
    try:
        lines = open(folder + "/frames.tsv").read().splitlines()[1:]
    except OSError:
        return phases
    for line in lines:
        t, phase, wall, cpu, work, values = (line.split("\t") + [""] * 6)[:6]
        phases.setdefault(phase, []).append((float(t), float(wall), float(cpu), float(work), values))
    return phases


# What the compositor has to do again for each of these requests.
COUNTED = OrderedDict([
    ("commit", re.compile(r"wl_surface#\d+\.commit\(\)")),
    ("blur", re.compile(r"org_kde_kwin_blur#\d+\.commit\(\)")),
    ("resize", re.compile(r"zwlr_layer_surface_v1#\d+\.set_size|xdg_toplevel#\d+\.set_min_size|xdg_surface#\d+\.set_window_geometry")),
    ("margin", re.compile(r"zwlr_layer_surface_v1#\d+\.set_margin")),
    ("ack", re.compile(r"zwlr_layer_surface_v1#\d+\.ack_configure")),
    ("opaque", re.compile(r"wl_surface#\d+\.set_opaque_region")),
    ("input", re.compile(r"wl_surface#\d+\.set_input_region")),
    ("egl-size", re.compile(r"wl_egl_window_resize")),
])


def requests(folder):
    counts = OrderedDict()
    try:
        lines = open(folder + "/program.log", errors="replace").read().splitlines()
    except OSError:
        return counts
    phase = "start"
    for line in lines:
        m = re.match(r"qlf: phase (\S+)", line)
        if m:
            phase = m.group(1)
            continue
        if " -> " not in line:
            continue
        for name, pattern in COUNTED.items():
            if pattern.search(line):
                counts.setdefault(phase, OrderedDict()).setdefault(name, 0)
                counts[phase][name] += 1
    return counts


def main():
    folder, mode = sys.argv[1], sys.argv[2]
    data = frames(folder)
    sent = requests(folder)
    print(f"Quick Look frames, {mode}: wall = time since the frame before, cpu = main thread processor time since then")
    print(f"{'phase':<10} {'frames':>6} {'moved':>5} {'wall p50':>9} {'p95':>6} {'max':>7} {'late':>5} {'cpu p50':>8} {'p95':>6} {'max':>7} {'over':>5}")
    for phase, rows in data.items():
        wall = [r[1] for r in rows]
        cpu = [r[2] for r in rows]
        moved = 0
        last = None
        for r in rows:
            if r[4] != last:
                moved += 1
                last = r[4]
        late = sum(1 for w in wall if w > LATE_MS)
        over = sum(1 for c in cpu if c > BUDGET_CPU_MS)
        print(f"{phase:<10} {len(rows):>6} {moved:>5} {pct(wall, .5):>9.1f} {pct(wall, .95):>6.1f} {max(wall):>7.1f} {late:>5} "
              f"{pct(cpu, .5):>8.2f} {pct(cpu, .95):>6.2f} {max(cpu):>7.2f} {over:>5}")
    if sent:
        print("Wayland requests per phase (commits, blur, resize, margin, ack, opaque, input, egl-size):")
        for phase, counts in sent.items():
            print(f"  {phase:<10} " + "  ".join(f"{k}={counts.get(k, 0)}" for k in COUNTED))


main()
