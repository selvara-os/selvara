#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reads the shell's journal of a test-shell-latency.sh pass (render-loop
timing log and the shell.perf probe) and prints, for every marked input,
the time to the first frame of a surface that was not drawing before it,
the probe's input latency, the main thread's longest stall after it and
the time the main thread waited for the render threads of new surfaces.

Usage: shell-latency.py JOURNAL START NAME=UPTIME..."""

import re
import sys

journal, start, *raw_marks = sys.argv[1:]
start = float(start)
marks = []
for item in raw_marks:
    name, _, value = item.partition("=")
    try:
        marks.append((name, float(value)))
    except ValueError:
        pass

time_re = re.compile(r"^\[\s*([0-9.]+)\]")
win_re = re.compile(r"\[window (0x[0-9a-f]+)\]")
rendered_re = re.compile(r"syncAndRender: frame rendered")
prepared_re = re.compile(r"Frame prepared, polish=(\d+) ms, lock=\d+ ms, blockedForSync=(\d+) ms")
stall_re = re.compile(r"main thread blocked (\d+) ms")
input_re = re.compile(r"input latency (press|key) ([0-9.]+) ms")

frames = []    # (time, window, kind, polish, blocked)
stalls = []    # (time, ms)
inputs = []    # (time, kind, ms)
stacks = []    # (time, [lines])
current_stack = None
with open(journal, errors="replace") as handle:
    for line in handle:
        m = time_re.match(line)
        if not m:
            continue
        when = float(m.group(1))
        if when < start:
            continue
        if "main thread stack:" in line:
            current_stack = (when, [])
            stacks.append(current_stack)
            continue
        if current_stack and "selvara-shell" in line and ("(+0x" in line or "[0x" in line):
            current_stack[1].append(line.split("]: ", 1)[-1].strip())
            continue
        current_stack = None
        w = win_re.search(line)
        if w and rendered_re.search(line):
            frames.append((when, w.group(1), "rendered", 0, 0))
            continue
        p = prepared_re.search(line)
        if w and p:
            frames.append((when, w.group(1), "prepared", int(p.group(1)), int(p.group(2))))
            continue
        s = stall_re.search(line)
        if s:
            stalls.append((when, int(s.group(1))))
            continue
        i = input_re.search(line)
        if i:
            inputs.append((when, i.group(1), float(i.group(2))))

print(f"{'input':<18}{'probe':>8}{'new surface':>13}{'last new':>10}{'sync wait':>11}{'stall':>7}{'polish':>8}  surfaces")
print(f"{'':<18}{'ms':>8}{'1st frame ms':>13}{'ms':>10}{'ms':>11}{'ms':>7}{'ms':>8}")
# The surfaces always on screen (wallpaper, top bar, dock, Island) drew
# before the first input; the popups are hidden until then.
resident = {f[1] for f in frames if marks and f[0] < marks[0][1]}
for index, (name, when) in enumerate(marks):
    if name == "end":
        continue
    bound = marks[index + 1][1] if index + 1 < len(marks) else when + 3
    horizon = min(bound, when + 1.5)
    # The dock's hover and launch feedback draw in the dock itself.
    before = {f[1] for f in frames if when - 1.0 <= f[0] < when}
    if not name.startswith("dock"):
        before |= resident
    first = {}
    sync_wait = 0
    polish = 0
    prepared_seen = set()
    for f_when, window, kind, f_polish, blocked in frames:
        if not when < f_when < horizon:
            continue
        if kind == "prepared":
            polish = max(polish, f_polish)
            # The first frame of a new surface: the main thread waited for
            # its render thread to create the graphics context and sync.
            if window not in before and window not in prepared_seen:
                prepared_seen.add(window)
                sync_wait += blocked
        if kind == "rendered" and window not in before and window not in first:
            first[window] = f_when
    probe = next((ms for t, _, ms in inputs if when < t < horizon), None)
    stall = max((ms for t, ms in stalls if when < t < horizon), default=0)
    times = sorted(first.values())
    first_ms = f"{(times[0] - when) * 1000:.0f}" if times else "-"
    last_ms = f"{(times[-1] - when) * 1000:.0f}" if times else "-"
    probe_ms = f"{probe:.1f}" if probe is not None else "-"
    print(f"{name:<18}{probe_ms:>8}{first_ms:>13}{last_ms:>10}{sync_wait:>11}{stall:>7}{polish:>8}  {len(first)}")

print()
print("stalls over 16 ms reported by the probe (it logs above 20 ms):", len([s for s in stalls if s[1] > 16]))
for when, ms in stalls:
    near = min(marks, key=lambda m: abs(m[1] - when)) if marks else ("?", when)
    print(f"  {when:10.3f}  {ms:4d} ms  (near {near[0]})")
print()
print("main thread stacks from the watchdog:", len(stacks))
for when, lines in stacks:
    near = min(marks, key=lambda m: abs(m[1] - when)) if marks else ("?", when)
    print(f"  at {when:.3f} (near {near[0]}):")
    for entry in lines[:24]:
        print(f"    {entry}")
